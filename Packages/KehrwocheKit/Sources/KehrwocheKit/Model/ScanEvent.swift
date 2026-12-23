import Foundation

public enum ScanSource: String, Sendable, CaseIterable, Codable {
    case openFiles, xcode, simulators, projects, claudeCode, podman, docker, packageManagers, system, trash
}

public struct ScanIssue: Hashable, Sendable, Identifiable {
    public enum Problem: Hashable, Sendable {
        case notRunning
        case remoteEngine
        case accessDenied
        case failed(String)
    }

    public let source: ScanSource
    public let problem: Problem
    public var id: String { "\(source.rawValue)-\(problem)" }

    public init(_ source: ScanSource, _ problem: Problem) {
        self.source = source
        self.problem = problem
    }
}

public enum ScanEvent: Sendable {
    /// A finding is new or has changed.
    case finding(Finding)
    /// A finding was dropped: too small, or inside another finding.
    case withdrawn(Finding.ID)
    case issue(ScanIssue)
    case progress(completed: Int, total: Int)
    case finished
}
