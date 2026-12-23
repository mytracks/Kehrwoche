import Foundation

public enum FindingCategory: String, CaseIterable, Codable, Sendable, Identifiable {
    case xcode, simulators, projects, claudeCode, containers, packageManagers, system
    public var id: String { rawValue }
}

public enum FindingKind: String, Codable, Sendable, CaseIterable {
    case derivedData, xcodeSharedCache, previews, documentationCache, deviceSupport, archive
    case simulator, simulatorRuntime, simulatorTestSet, simulatorCache
    case buildFolder, projectDerivedData, swiftBuildFolder, nodeModules, webBuildCache, cocoaPods, rustTarget,
         gradleFolder, pythonEnvironment
    case claudeSession, claudeWorktree, claudeVersion
    case untaggedImages, image, container, containerBuildCache, containerVolume, machineDisk
    case packageCache
    case appCache, logs, temporaryFiles, trash

    public var category: FindingCategory {
        switch self {
        case .derivedData, .xcodeSharedCache, .previews, .documentationCache, .deviceSupport, .archive:
            .xcode
        case .simulator, .simulatorRuntime, .simulatorTestSet, .simulatorCache:
            .simulators
        case .buildFolder, .projectDerivedData, .swiftBuildFolder, .nodeModules, .webBuildCache, .cocoaPods,
             .rustTarget, .gradleFolder, .pythonEnvironment:
            .projects
        case .claudeSession, .claudeWorktree, .claudeVersion:
            .claudeCode
        case .untaggedImages, .image, .container, .containerBuildCache, .containerVolume, .machineDisk:
            .containers
        case .packageCache:
            .packageManagers
        case .appCache, .logs, .temporaryFiles, .trash:
            .system
        }
    }

    /// Kinds that are short-lived by nature and use the shorter period for preselection.
    var isTemporary: Bool {
        self == .claudeSession || self == .temporaryFiles
    }
}

public enum Risk: Int, Codable, Sendable, CaseIterable, Comparable {
    /// Regenerated automatically or without use.
    case safe
    /// Can be restored with effort, or may still be wanted.
    case review
    /// May hold data that cannot be restored.
    case caution

    public static func < (lhs: Risk, rhs: Risk) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// Why a finding is suggested and what its removal means. The app turns these values into sentences.
public enum Reason: Hashable, Sendable {
    case regenerated
    case downloadedAgain
    case dependenciesInstalledAgain
    case projectMissing(path: String)
    case volumeNotMounted(path: String)
    case superseded(by: String)
    case copiedFromDeviceAgain
    case containsDebugSymbols
    case systemVersion(String)
    case runtimeMissing
    case containsSimulatorData
    case simulatorsBecomeUnavailable(count: Int)
    case leftoverTestSimulators
    case containsReleaseProducts
    case recognizedOnlyByGitIgnore
    case mayHoldLocalWork
    case sessionTemporaryFiles
    case contents([String])
    case noUnfinishedWork
    case branchIsKept(String)
    case commitIsKept
    case unusedByContainers
    case imageCount(Int)
    case builtLocally
    case containerStopped(image: String)
    case volumeHoldsData
    case unusedSpaceInDiskImage(allocated: Int64, used: Int64)
    case appCreatesCacheAgain
    case notChangedRecently
    case itemCount(Int)
    case deletedPermanently
}

/// Why a finding is shown but cannot be selected.
public enum Blocker: Hashable, Sendable {
    case inUse(process: String)
    case running
    case locked
    case uncommittedChanges
    case commitWithoutBranch
}

/// Findings that share storage. The total of a pool never exceeds its cap.
public struct SizePool: Hashable, Sendable {
    public let id: String
    public let cap: Int64

    public init(id: String, cap: Int64) {
        self.id = id
        self.cap = cap
    }
}

public enum SizeEstimate: Hashable, Sendable {
    case pending
    case exact(Int64)
    case upTo(Int64, pool: SizePool?)

    public var bytes: Int64 {
        switch self {
        case .pending: 0
        case .exact(let bytes): bytes
        case .upTo(let bytes, let pool): min(bytes, pool?.cap ?? bytes)
        }
    }

    public var isUpperBound: Bool {
        if case .upTo = self { true } else { false }
    }
}

public struct Finding: Identifiable, Hashable, Sendable {
    public let id: String
    public let kind: FindingKind
    /// A proper name such as a project, a simulator or an image; never a sentence.
    public let title: String
    /// Location for display: a path or the name of the engine.
    public let location: String
    public var risk: Risk
    public var reasons: [Reason]
    public var blocker: Blocker?
    public var lastUsed: Date?
    public var size: SizeEstimate
    public let removal: Removal
    /// Whether the newest modification date inside the folder counts as last use.
    let usesContentDate: Bool
    let minimumSize: Int64?

    public init(
        id: String, kind: FindingKind, title: String, location: String, risk: Risk, reasons: [Reason],
        blocker: Blocker? = nil, lastUsed: Date? = nil, size: SizeEstimate = .pending, removal: Removal,
        usesContentDate: Bool = true, minimumSize: Int64? = nil
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.location = location
        self.risk = risk
        self.reasons = reasons
        self.blocker = blocker
        self.lastUsed = lastUsed
        self.size = size
        self.removal = removal
        self.usesContentDate = usesContentDate
        self.minimumSize = minimumSize
    }

    /// A finding that consists of one file or folder.
    init?(
        kind: FindingKind, title: String, path: String, root: String, risk: Risk, reasons: [Reason],
        blocker: Blocker? = nil, lastUsed: Date? = nil, usesContentDate: Bool = true, minimumSize: Int64? = nil
    ) {
        guard let target = FileTarget(path: path, root: root) else { return nil }
        self.init(
            id: "path:\(target.path)", kind: kind, title: title, location: target.path, risk: risk,
            reasons: reasons, blocker: blocker, lastUsed: lastUsed, removal: .files([target]),
            usesContentDate: usesContentDate, minimumSize: minimumSize)
    }

    public var category: FindingCategory { kind.category }
    public var isSelectable: Bool { blocker == nil && size != .pending }

    /// The file or folder of this finding, if it has one.
    public var path: String? { location.hasPrefix("/") ? location : nil }

    /// Folders to measure and to check for open files.
    var measuredPaths: [String] {
        switch removal {
        case .files(let targets): targets.map(\.path)
        case .tool: path.map { [$0] } ?? []
        }
    }

    /// Whether the chosen way of removal has no influence, because only deletion is possible.
    public var isAlwaysPermanent: Bool {
        if kind == .trash { return true }
        if case .tool = removal { return true }
        return false
    }

    /// Files that may hold irreplaceable data go to the Trash, whatever the user chose.
    public var isAlwaysTrashed: Bool { risk == .caution && !isAlwaysPermanent }

    public func isPreselected(settings: ScanSettings, now: Date) -> Bool {
        guard risk == .safe, isSelectable else { return false }
        guard let lastUsed else { return true }
        let days = kind.isTemporary ? settings.temporaryDays : settings.staleDays
        return now.timeIntervalSince(lastUsed) >= Double(days) * 86_400
    }
}

public struct SizeTotal: Hashable, Sendable {
    public var bytes: Int64 = 0
    public var isUpperBound = false

    public init(bytes: Int64 = 0, isUpperBound: Bool = false) {
        self.bytes = bytes
        self.isUpperBound = isUpperBound
    }

    public init(_ findings: some Sequence<Finding>) {
        var pools: [SizePool: Int64] = [:]
        for finding in findings {
            switch finding.size {
            case .pending: break
            case .exact(let size): bytes += size
            case .upTo(let size, let pool):
                isUpperBound = true
                if let pool { pools[pool, default: 0] += size } else { bytes += size }
            }
        }
        for (pool, sum) in pools { bytes += min(sum, pool.cap) }
    }
}
