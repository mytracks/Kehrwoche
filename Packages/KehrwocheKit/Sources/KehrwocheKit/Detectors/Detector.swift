import Foundation

struct ScanContext: Sendable {
    let environment: ScanEnvironment
    let settings: ScanSettings

    var home: String { environment.home }
    var library: String { "\(environment.home)/Library" }
}

struct DetectorOutput: Sendable {
    var findings: [Finding] = []
    var issues: [ScanIssue] = []
}

/// Finds candidates of one source. Detectors only read, and leave sizes to the engine.
protocol Detector: Sendable {
    func detect(_ context: ScanContext) async -> DetectorOutput
}

enum Detectors {
    static let all: [any Detector] = [
        XcodeDetector(), SimulatorDetector(), ProjectDetector(), ClaudeCodeDetector(),
        PodmanDetector(), DockerDetector(), PackageCacheDetector(), SystemDetector(), TrashDetector(),
    ]
}
