import Foundation

public enum Removal: Hashable, Sendable {
    case files([FileTarget])
    case tool(ToolAction)
}

/// A file or folder as it was found, so that a replacement can be noticed before the removal.
public struct FileTarget: Hashable, Sendable {
    public let path: String
    /// The folder the detector searched. The target must lie strictly inside.
    public let root: String
    let identity: FileIdentity
    let isSymbolicLink: Bool

    init?(path: String, root: String, allowsSymbolicLink: Bool = false) {
        guard let status = FileStatus(path: path) else { return nil }
        if status.isSymbolicLink && !allowsSymbolicLink { return nil }
        self.path = path
        self.root = root
        identity = status.identity
        isSymbolicLink = status.isSymbolicLink
    }
}

public enum ContainerEngine: String, Codable, Sendable, CaseIterable {
    case podman, docker
    public var displayName: String { self == .podman ? "Podman" : "Docker" }
}

/// Everything the app can ask another tool to remove. Closed on purpose: detectors cannot inject commands.
public enum ToolAction: Hashable, Sendable {
    case deleteSimulator(udid: String)
    case deleteRuntime(identifier: String)
    case deleteSimulatorSet(path: String)
    case removeWorktree(repository: String, path: String)
    case removeImages(ContainerEngine, references: [String])
    case removeContainer(ContainerEngine, id: String)
    case removeVolume(ContainerEngine, name: String)
    case pruneBuildCache(ContainerEngine)
    case trimMachineDisk(machine: String)

    /// Containers keep images and volumes in use; trimming only helps after everything else is gone.
    var order: Int {
        switch self {
        case .removeContainer: 0
        case .removeImages, .removeVolume, .pruneBuildCache: 1
        case .deleteSimulator, .deleteSimulatorSet: 1
        case .deleteRuntime: 2
        case .removeWorktree: 1
        case .trimMachineDisk: 9
        }
    }

    func invocation(tools: Tools) -> Invocation? {
        switch self {
        case .deleteSimulator(let udid):
            Invocation(tools.xcrun, ["simctl", "delete", udid])
        case .deleteRuntime(let identifier):
            Invocation(tools.xcrun, ["simctl", "runtime", "delete", identifier])
        case .deleteSimulatorSet(let path):
            Invocation(tools.xcrun, ["simctl", "--set", path, "delete", "all"])
        case .removeWorktree(let repository, let path):
            Invocation(tools.git, Git.safeArguments + ["-C", repository, "worktree", "remove", path])
        case .removeImages(let engine, let references):
            tools.path(of: engine).map { Invocation($0, ["rmi"] + references) }
        case .removeContainer(let engine, let id):
            tools.path(of: engine).map { Invocation($0, ["rm", id]) }
        case .removeVolume(let engine, let name):
            tools.path(of: engine).map { Invocation($0, ["volume", "rm", name]) }
        case .pruneBuildCache(let engine):
            tools.path(of: engine).map { Invocation($0, ["builder", "prune", "--force"]) }
        case .trimMachineDisk(let machine):
            tools.path(of: .podman).map { Invocation($0, ["machine", "ssh", machine, "sudo", "fstrim", "-a"]) }
        }
    }
}

struct Invocation: Hashable, Sendable {
    let executable: String
    let arguments: [String]

    init(_ executable: String, _ arguments: [String]) {
        self.executable = executable
        self.arguments = arguments
    }
}
