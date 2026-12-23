import AppKit
import KehrwocheKit
import Observation

@MainActor @Observable
final class AppModel {
    enum ScanState: Equatable {
        case idle
        case running(completed: Int, total: Int)
        case finished
        case cancelled
    }

    enum CleanupState {
        case confirming
        case running(current: Finding?, completed: Int, total: Int, isStopping: Bool)
        case finished(CleanupReport)
    }

    private(set) var scanState = ScanState.idle
    private(set) var findings: [Finding.ID: Finding] = [:]
    private(set) var issues: [ScanIssue] = []
    private(set) var disks: [Disk] = []
    private(set) var hasFullDiskAccess = true
    private(set) var selection: Set<Finding.ID> = []
    private(set) var cleanup: CleanupState?

    var settings: ScanSettings {
        didSet { Self.save(settings, key: "settings", in: defaults) }
    }
    var removalMode: RemovalMode {
        didSet { defaults.set(removalMode.rawValue, forKey: "removalMode") }
    }

    let environment: ScanEnvironment
    private let defaults: UserDefaults
    private var scanTask: Task<Void, Never>?
    private var stopSignal = StopSignal()
    /// Findings whose selection was decided, by the suggestion or by the user.
    private var decided: Set<Finding.ID> = []

    init() {
        #if DEBUG
        let fixture = ProcessInfo.processInfo.environment["KEHRWOCHE_FIXTURE"]
        environment = fixture.map { FixtureEnvironment.make(folder: $0) } ?? .live()
        defaults = fixture == nil ? .standard : FixtureEnvironment.emptyDefaults()
        #else
        environment = .live()
        defaults = .standard
        #endif
        settings = Self.load(ScanSettings.self, key: "settings", from: defaults) ?? ScanSettings()
        removalMode = defaults.string(forKey: "removalMode").flatMap(RemovalMode.init) ?? .delete
        refreshDisks()
    }

    private static func load<T: Decodable>(_ type: T.Type, key: String, from defaults: UserDefaults) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    private static func save(_ value: some Encodable, key: String, in defaults: UserDefaults) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }

    var isScanning: Bool { if case .running = scanState { true } else { false } }
    var isBusy: Bool { isScanning || cleanup != nil }

    func refreshDisks() {
        disks = Volumes.disks()
        hasFullDiskAccess = FullDiskAccess.isGranted()
    }

    // MARK: Scan

    func startScan() {
        guard !isBusy else { return }
        refreshDisks()
        findings = [:]
        issues = []
        selection = []
        decided = []
        scanState = .running(completed: 0, total: 1)
        let events = ScanEngine(environment: environment).scan(settings: settings)
        scanTask = Task {
            // A scan sends thousands of events. Applying each one on its own would redraw the window every time.
            var waiting: [ScanEvent] = []
            var lastUpdate = ContinuousClock.now
            for await event in Self.withTicks(events) {
                if let event { waiting.append(event) }
                guard lastUpdate.duration(to: .now) >= Self.updateInterval else { continue }
                waiting.forEach(handle)
                waiting = []
                lastUpdate = .now
            }
            waiting.forEach(handle)
            if isScanning { finishCancelledScan() }
        }
    }

    private static let updateInterval = Duration.milliseconds(250)

    /// The events with a `nil` in every interval, so that the last events before a pause are shown as well.
    private static func withTicks(_ events: AsyncStream<ScanEvent>) -> AsyncStream<ScanEvent?> {
        AsyncStream { continuation in
            let ticks = Task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: updateInterval)
                    continuation.yield(nil)
                }
            }
            let forwarding = Task.detached {
                for await event in events { continuation.yield(event) }
                continuation.finish()
            }
            continuation.onTermination = { _ in
                ticks.cancel()
                forwarding.cancel()
            }
        }
    }

    func cancelScan() {
        scanTask?.cancel()
    }

    private func finishCancelledScan() {
        findings = findings.filter { $0.value.size != .pending }
        scanState = .cancelled
    }

    private func handle(_ event: ScanEvent) {
        switch event {
        case .finding(let finding):
            findings[finding.id] = finding
            suggest(finding)
        case .withdrawn(let id):
            findings[id] = nil
            selection.remove(id)
        case .issue(let issue):
            issues.append(issue)
        case .progress(let completed, let total):
            scanState = .running(completed: completed, total: total)
        case .finished:
            scanState = .finished
        }
    }

    // MARK: Findings

    func findings(in category: FindingCategory) -> [Finding] {
        findings.values.filter { $0.category == category }
            .sorted { ($0.size.bytes, $1.title) > ($1.size.bytes, $0.title) }
    }

    func total(in category: FindingCategory) -> SizeTotal {
        SizeTotal(findings.values.lazy.filter { $0.category == category })
    }

    var categories: [FindingCategory] {
        let present = Set(findings.values.map(\.category))
        return FindingCategory.allCases.filter(present.contains)
    }

    var selectedFindings: [Finding] {
        selection.compactMap { findings[$0] }.filter(\.isSelectable)
            .sorted { ($0.risk.rawValue, $0.size.bytes) > ($1.risk.rawValue, $1.size.bytes) }
    }

    /// Without the list of open files nothing is known to be unused.
    private var canSuggest: Bool { !issues.contains { $0.source == .openFiles } }

    func isSuggested(_ finding: Finding) -> Bool {
        canSuggest && finding.isPreselected(settings: settings, now: environment.now())
    }

    private func suggest(_ finding: Finding) {
        guard finding.isSelectable, decided.insert(finding.id).inserted, isSuggested(finding) else { return }
        selection.insert(finding.id)
    }

    // MARK: Selection

    func isSelected(_ finding: Finding) -> Bool { selection.contains(finding.id) }

    func setSelected(_ isSelected: Bool, for findings: [Finding]) {
        let ids = findings.filter(\.isSelectable).map(\.id)
        decided.formUnion(ids)
        if isSelected { selection.formUnion(ids) } else { selection.subtract(ids) }
    }

    func selectSuggestions() {
        selection = Set(findings.values.filter(isSuggested).map(\.id))
    }

    func exclude(_ finding: Finding) {
        settings.exclusions.append(Exclusion(finding))
        findings[finding.id] = nil
        selection.remove(finding.id)
    }

    func reveal(_ finding: Finding) {
        guard let path = finding.path else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: path)])
    }

    // MARK: Cleanup

    func confirmCleanup() {
        guard !isBusy, !selectedFindings.isEmpty else { return }
        cleanup = .confirming
    }

    func startCleanup() {
        guard case .confirming = cleanup else { return }
        let selected = selectedFindings
        stopSignal = StopSignal()
        cleanup = .running(current: nil, completed: 0, total: selected.count, isStopping: false)
        let events = cleanupEngine
            .remove(selected, mode: removalMode, settings: settings, stop: stopSignal)
        Task {
            var completed = 0
            for await event in events {
                switch event {
                case .started(let finding):
                    cleanup = .running(
                        current: finding, completed: completed, total: selected.count, isStopping: isStopping)
                case .finished(let item):
                    completed += 1
                    if item.outcome.isSuccess || item.outcome == .skipped(.alreadyGone) {
                        findings[item.id] = nil
                        selection.remove(item.id)
                    }
                case .completed(let report):
                    cleanup = .finished(report)
                    refreshDisks()
                }
            }
        }
    }

    private var cleanupEngine: CleanupEngine {
        #if DEBUG
        if ProcessInfo.processInfo.environment["KEHRWOCHE_FIXTURE"] != nil {
            return FixtureEnvironment.cleanupEngine(environment)
        }
        #endif
        return CleanupEngine(environment: environment)
    }

    private var isStopping: Bool {
        if case .running(_, _, _, let isStopping) = cleanup { isStopping } else { false }
    }

    func stopCleanup() {
        stopSignal.stop()
        if case .running(let current, let completed, let total, _) = cleanup {
            cleanup = .running(current: current, completed: completed, total: total, isStopping: true)
        }
    }

    func closeCleanup() {
        if case .running = cleanup { return }
        cleanup = nil
    }

    // MARK: Actions

    var hasHistory: Bool { FileManager.default.fileExists(atPath: environment.historyFile) }

    func openHistory() {
        NSWorkspace.shared.open(URL(filePath: environment.historyFile))
    }

    func openPrivacySettings() {
        let address = "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AllFiles"
        if let url = URL(string: address) { NSWorkspace.shared.open(url) }
    }

    var searchRoots: [String] { settings.searchRoots ?? SearchRoots.automatic(environment) }
}
