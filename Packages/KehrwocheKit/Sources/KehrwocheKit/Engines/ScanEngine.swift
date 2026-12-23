import Foundation

public struct ScanEngine: Sendable {
    private let environment: ScanEnvironment
    private let detectors: [any Detector]
    /// Measuring is limited by the SSD, not by the processor.
    private let measurementLimit = 6

    public init(environment: ScanEnvironment) {
        self.init(environment: environment, detectors: Detectors.all)
    }

    init(environment: ScanEnvironment, detectors: [any Detector]) {
        self.environment = environment
        self.detectors = detectors
    }

    /// Ending the iteration cancels the scan.
    public func scan(settings: ScanSettings) -> AsyncStream<ScanEvent> {
        AsyncStream { continuation in
            let task = Task {
                await run(settings: settings) { continuation.yield($0) }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private enum Step: Sendable {
        case detected(DetectorOutput)
        case measured(Finding, Measurement?)
    }

    private func run(settings: ScanSettings, publish: @escaping @Sendable (ScanEvent) -> Void) async {
        let context = ScanContext(environment: environment, settings: settings)
        let openFiles: OpenFiles?
        do {
            openFiles = try await OpenFiles.current(environment)
        } catch {
            openFiles = nil
            publish(.issue(ScanIssue(.openFiles, .failed(describe(error)))))
        }

        var accepted: [Finding] = []
        var acceptedIDs: Set<Finding.ID> = []
        var waiting: [Finding] = []
        var measuring = 0
        var completed = 0
        var total = detectors.count

        await withTaskGroup(of: Step.self) { group in
            for detector in detectors {
                group.addTask { .detected(await detector.detect(context)) }
            }
            while let step = await group.next() {
                if Task.isCancelled {
                    group.cancelAll()
                    return
                }
                completed += 1
                switch step {
                case .detected(let output):
                    output.issues.forEach { publish(.issue($0)) }
                    let change = Self.merge(output.findings, into: accepted, exclusions: settings.exclusions)
                    accepted = change.accepted
                    acceptedIDs = Set(accepted.map(\.id))
                    change.withdrawn.forEach { publish(.withdrawn($0)) }
                    waiting.removeAll { change.withdrawn.contains($0.id) }
                    for var finding in change.added {
                        if finding.blocker == nil, let process = openFiles?.process(using: finding) {
                            finding.blocker = .inUse(process: process)
                        }
                        if finding.size == .pending {
                            waiting.append(finding)
                            total += 1
                            publish(.finding(finding))
                        } else {
                            Self.publish(finding, settings: settings, publish)
                        }
                    }
                case .measured(var finding, let measurement):
                    measuring -= 1
                    guard let measurement, acceptedIDs.contains(finding.id) else { break }
                    finding.size = .exact(measurement.bytes)
                    if finding.usesContentDate, let newest = measurement.newestModification {
                        // Files from archives can carry dates in the future.
                        finding.lastUsed = min(max(finding.lastUsed ?? newest, newest), environment.now())
                    }
                    Self.publish(finding, settings: settings, publish)
                }
                while measuring < measurementLimit, !waiting.isEmpty {
                    let finding = waiting.removeLast()
                    measuring += 1
                    group.addTask { .measured(finding, try? await DirectorySizer.measure(finding.measuredPaths)) }
                }
                publish(.progress(completed: completed, total: total))
            }
        }
        if !Task.isCancelled { publish(.finished) }
    }

    private static func publish(
        _ finding: Finding, settings: ScanSettings, _ publish: (ScanEvent) -> Void
    ) {
        let isTooSmall = finding.size.bytes < finding.minimumSize ?? settings.minimumSize
        publish(isTooSmall ? .withdrawn(finding.id) : .finding(finding))
    }

    /// Adds findings and drops everything that lies inside another finding that can be removed.
    static func merge(
        _ new: [Finding], into existing: [Finding], exclusions: [Exclusion]
    ) -> (accepted: [Finding], added: [Finding], withdrawn: [Finding.ID]) {
        var seen = Set(existing.map(\.id))
        let candidates = new.filter { finding in
            !exclusions.contains { $0.covers(finding) } && seen.insert(finding.id).inserted
        }
        let all = existing + candidates
        // A blocked finding does not cover its contents: these may still be removable on their own.
        let covering = Set(all.filter { $0.blocker == nil }.compactMap(\.path))
        func isCovered(_ finding: Finding) -> Bool {
            guard var path = finding.path?.parentPath else { return false }
            while path != "/" && !path.isEmpty {
                if covering.contains(path) { return true }
                path = path.parentPath
            }
            return false
        }
        return (
            all.filter { !isCovered($0) }, candidates.filter { !isCovered($0) },
            existing.filter(isCovered).map(\.id)
        )
    }
}

extension OpenFiles {
    func process(using finding: Finding) -> String? {
        // The Trash is one finding with many files; single files in use are skipped when it is emptied.
        guard finding.kind != .trash else { return nil }
        return finding.measuredPaths.lazy.compactMap { process(using: $0) }.first
    }
}
