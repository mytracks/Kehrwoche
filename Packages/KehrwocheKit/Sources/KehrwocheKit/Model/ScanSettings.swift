import Foundation

public struct Exclusion: Codable, Hashable, Sendable, Identifiable {
    /// The identifier of the excluded finding.
    public let id: String
    public let title: String
    public let path: String?

    public init(_ finding: Finding) {
        id = finding.id
        title = finding.title
        path = finding.path
    }

    func covers(_ finding: Finding) -> Bool {
        if finding.id == id { return true }
        guard let path, let other = finding.path else { return false }
        return other.isInside(path)
    }
}

public struct ScanSettings: Codable, Hashable, Sendable {
    /// Days without use after which safe findings are preselected.
    public var staleDays = 14
    /// The same for temporary files and session folders.
    public var temporaryDays = 3
    public var minimumSize: Int64 = 10_000_000
    /// Project folders to search; `nil` means automatic.
    public var searchRoots: [String]?
    public var exclusions: [Exclusion] = []

    public init() {}
}
