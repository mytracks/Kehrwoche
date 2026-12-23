import Foundation
import Synchronization

public enum RemovalMode: String, Codable, Sendable, CaseIterable {
    case delete, trash
}

public enum CleanupOutcome: Hashable, Sendable {
    case deleted
    case movedToTrash
    case skipped(SkipReason)
    case failed(String)
    /// The user stopped the cleanup before.
    case notProcessed

    public var isSuccess: Bool { self == .deleted || self == .movedToTrash }
}

public struct CleanupItem: Identifiable, Hashable, Sendable {
    public let finding: Finding
    public let outcome: CleanupOutcome
    public var id: Finding.ID { finding.id }
}

public struct CleanupReport: Hashable, Sendable {
    public var items: [CleanupItem] = []
    /// Measured change of the available space on the affected volumes.
    public var freedSpace: Int64 = 0

    public init() {}
}

public enum CleanupEvent: Sendable {
    case started(Finding)
    case finished(CleanupItem)
    case completed(CleanupReport)
}

/// Lets the user stop a cleanup between two findings.
public final class StopSignal: Sendable {
    private let flag = Atomic(false)
    public init() {}
    public func stop() { flag.store(true, ordering: .relaxed) }
    var isStopped: Bool { flag.load(ordering: .relaxed) }
}

public struct CleanupEngine: Sendable {
    private let environment: ScanEnvironment
    private let moveToTrash: @Sendable (String) throws -> Void

    public init(environment: ScanEnvironment) {
        self.init(environment: environment) {
            try FileManager.default.trashItem(at: URL(filePath: $0), resultingItemURL: nil)
        }
    }

    /// Tests and the fixture mode of the app replace the Trash, so that the real one stays untouched.
    public init(environment: ScanEnvironment, moveToTrash: @escaping @Sendable (String) throws -> Void) {
        self.environment = environment
        self.moveToTrash = moveToTrash
    }

    public func remove(
        _ findings: [Finding], mode: RemovalMode, settings: ScanSettings, stop: StopSignal
    ) -> AsyncStream<CleanupEvent> {
        AsyncStream { continuation in
            // Not tied to the life of the consumer: a removal ends only between two findings.
            Task {
                await run(findings, mode: mode, settings: settings, stop: stop) { continuation.yield($0) }
                continuation.finish()
            }
        }
    }

    private func run(
        _ findings: [Finding], mode: RemovalMode, settings: ScanSettings, stop: StopSignal,
        publish: (CleanupEvent) -> Void
    ) async {
        let context = ScanContext(environment: environment, settings: settings)
        let pathGuard = PathGuard(environment: environment, projectFolders: SearchRoots.effective(context))
        let volumes = [environment.home] + findings.compactMap(\.path).map(\.parentPath)
        let freeBefore = Volumes.freeSpace(for: volumes)
        let history = History(file: environment.historyFile)
        var openFiles = OpenFilesCache(environment: environment)
        var report = CleanupReport()

        for finding in findings.sorted(by: { Self.order($0) < Self.order($1) }) {
            let outcome: CleanupOutcome
            if stop.isStopped {
                outcome = .notProcessed
            } else {
                publish(.started(finding))
                outcome = await remove(finding, mode: mode, pathGuard: pathGuard, openFiles: &openFiles)
            }
            let item = CleanupItem(finding: finding, outcome: outcome)
            history.append(item, date: environment.now())
            report.items.append(item)
            publish(.finished(item))
        }
        report.freedSpace = max(0, Volumes.freeSpace(for: volumes) - freeBefore)
        publish(.completed(report))
    }

    private static func order(_ finding: Finding) -> Int {
        if case .tool(let action) = finding.removal { action.order } else { 1 }
    }

    private func remove(
        _ finding: Finding, mode: RemovalMode, pathGuard: PathGuard, openFiles: inout OpenFilesCache
    ) async -> CleanupOutcome {
        guard finding.blocker == nil else { return .skipped(.inUse(process: "")) }
        switch finding.removal {
        case .files(let targets):
            let usesTrash = finding.isAlwaysTrashed || (mode == .trash && !finding.isAlwaysPermanent)
            var problem: CleanupOutcome?
            var removed = 0
            for target in targets {
                if let reason = pathGuard.check(target) {
                    problem = .skipped(reason)
                    continue
                }
                guard let current = await openFiles.current() else { return .skipped(.openFilesUnknown) }
                if let process = current.process(using: target.path) {
                    problem = .skipped(.inUse(process: process))
                    continue
                }
                do {
                    try await removeFile(target.path, toTrash: usesTrash)
                    removed += 1
                } catch {
                    problem = .failed(error.localizedDescription)
                }
            }
            // With several files, a partial removal is a failure and not a skip.
            if removed > 0, case .skipped = problem { return .failed("\(removed) / \(targets.count)") }
            return problem ?? (usesTrash ? .movedToTrash : .deleted)
        case .tool(let action):
            return await perform(action, finding: finding, openFiles: &openFiles)
        }
    }

    private func removeFile(_ path: String, toTrash: Bool) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result {
                    if toTrash {
                        try moveToTrash(path)
                    } else {
                        try FileManager.default.removeItem(atPath: path)
                    }
                })
            }
        }
    }

    // MARK: Tools

    private func perform(
        _ action: ToolAction, finding: Finding, openFiles: inout OpenFilesCache
    ) async -> CleanupOutcome {
        if let path = finding.path {
            guard let current = await openFiles.current() else { return .skipped(.openFilesUnknown) }
            if let process = current.process(using: path) { return .skipped(.inUse(process: process)) }
        }
        guard let invocation = action.invocation(tools: environment.tools) else { return .failed("tool not found") }
        do {
            switch action {
            case .deleteSimulator, .deleteRuntime:
                // simctl would shut down a running simulator without asking.
                if try await isRunning(action, runtime: finding) { return .skipped(.inUse(process: "Simulator")) }
            case .removeImages(let engine, let references):
                return try await removeImages(references, engine: engine)
            case .removeWorktree(_, let path):
                // Git refuses as well, but its message recommends to force the removal.
                let status = ["status", "--porcelain", "--untracked-files=normal"]
                if try await !Git(environment: environment).output(status, in: path).isEmpty {
                    return .skipped(.uncommittedChanges)
                }
            default: break
            }
            _ = try await environment.runner.output(invocation.executable, invocation.arguments, timeout: 900)
            return .deleted
        } catch {
            return .failed(describe(error))
        }
    }

    private func isRunning(_ action: ToolAction, runtime finding: Finding) async throws -> Bool {
        let runner = environment.runner
        let xcrun = environment.tools.xcrun
        let list = try JSONDecoder().decode(
            SimulatorDetector.DeviceList.self,
            from: try await runner.output(xcrun, ["simctl", "list", "devices", "-j"]))
        switch action {
        case .deleteSimulator(let udid):
            return list.devices.values.joined().contains { $0.udid == udid && !$0.isShutDown }
        case .deleteRuntime(let identifier):
            let runtimes = try JSONDecoder().decode(
                [String: SimulatorDetector.Runtime].self,
                from: try await runner.output(xcrun, ["simctl", "runtime", "list", "-j"]))
            guard let runtime = runtimes[identifier]?.runtimeIdentifier else { return false }
            return list.devices[runtime]?.contains { !$0.isShutDown } ?? false
        default: return false
        }
    }

    /// Images can depend on each other, so the removal is repeated as long as it makes progress.
    private func removeImages(_ references: [String], engine: ContainerEngine) async throws -> CleanupOutcome {
        guard let tool = environment.tools.path(of: engine) else { return .failed("tool not found") }
        func plain(_ id: String) -> String { id.replacing("sha256:", with: "") }
        var remaining = Set(references)
        var message = ""
        while !remaining.isEmpty {
            let result = try await environment.runner.run(tool, ["rmi"] + remaining.sorted(), timeout: 900)
            if result.succeeded { return .deleted }
            message = result.errorText
            // Names do not appear in the list of identifiers; for these the exit status decides.
            guard references.allSatisfy({ plain($0).allSatisfy(\.isHexDigit) }) else { break }
            let list = try await environment.runner.output(tool, ["images", "--all", "--quiet", "--no-trunc"])
            let existing = Set(String(decoding: list, as: UTF8.self).split(separator: "\n").map { plain(String($0)) })
            let left = remaining.filter { existing.contains(plain($0)) }
            if left.isEmpty { return .deleted }
            if left.count == remaining.count { break }
            remaining = left
        }
        return .failed(message)
    }
}

/// Asks for open files again if the last answer is older than two seconds.
private struct OpenFilesCache {
    let environment: ScanEnvironment
    private var files: OpenFiles?
    private var date = Date.distantPast

    init(environment: ScanEnvironment) { self.environment = environment }

    mutating func current() async -> OpenFiles? {
        if Date().timeIntervalSince(date) > 2 {
            files = try? await OpenFiles.current(environment)
            date = Date()
        }
        return files
    }
}

struct History: Sendable {
    let file: String

    /// One line per finding: time, result, bytes, kind, location, separated by tabs.
    func append(_ item: CleanupItem, date: Date) {
        let result = switch item.outcome {
        case .deleted: "deleted"
        case .movedToTrash: "trashed"
        case .skipped(let reason): "skipped: \(reason)"
        case .failed(let message): "failed: \(message)"
        case .notProcessed: "not processed"
        }
        let location = item.finding.path ?? "\(item.finding.location): \(item.finding.title)"
        let fields = [
            date.formatted(.iso8601), result, String(item.finding.size.bytes), item.finding.kind.rawValue, location,
        ]
        let line = fields.map { $0.replacing("\t", with: " ").replacing("\n", with: " ") }.joined(separator: "\t") + "\n"
        let url = URL(filePath: file)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(line.utf8))
        } else {
            try? Data(line.utf8).write(to: url)
        }
    }
}
