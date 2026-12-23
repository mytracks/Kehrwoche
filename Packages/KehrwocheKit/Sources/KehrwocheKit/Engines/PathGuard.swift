import Foundation

public enum SkipReason: Hashable, Sendable {
    case alreadyGone
    case replaced
    case symbolicLink
    case mountPoint
    case foreignOwner
    case outsideSearchedFolder
    case protectedLocation
    case inUse(process: String)
    case openFilesUnknown
    case uncommittedChanges
}

/// Decides whether a file or folder may be removed. Every removal of files has to pass this check.
struct PathGuard: Sendable {
    let userID: uid_t
    /// Locations that must never be removed, nor any folder above them.
    private let protected: Set<String>
    /// Folders with contents that must not be removed either.
    private let sealed: [String]

    private static let homeFolders = [
        "Applications", "Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures", "Public", "Library",
        "Library/Application Support", "Library/Caches", "Library/Containers", "Library/Developer",
        "Library/Developer/CoreSimulator", "Library/Developer/CoreSimulator/Devices", "Library/Developer/Xcode",
        "Library/Developer/Xcode/UserData", "Library/Group Containers", "Library/Keychains", "Library/Logs",
        "Library/Mobile Documents", "Library/Preferences", ".Trash", ".cache", ".claude", ".claude/projects",
        ".config", ".ssh", ".gnupg", ".local", ".local/share", ".local/share/containers",
    ]

    init(environment: ScanEnvironment, projectFolders: [String]) {
        userID = environment.userID
        let home = environment.home
        let locations = [home, environment.sharedTemporaryFolder, environment.volumesFolder, "/Users", "/Applications",
                         environment.derivedDataFolder, environment.archivesFolder]
            + Self.homeFolders.map { home.appending(component: $0) } + projectFolders
            + [environment.userTemporaryFolder].compactMap(\.self)
        var protected: Set<String> = ["/"]
        for location in locations {
            var path = Files.resolved(location) ?? location
            while path != "/" && !path.isEmpty {
                protected.insert(path)
                path = path.parentPath
            }
        }
        self.protected = protected
        // App data of paired iPhones and iPads: a removal here would happen on the device.
        sealed = ["Library/Developer/CoreDevice", ".claude/projects", ".ssh", ".gnupg", "Library/Keychains"]
            .map { home.appending(component: $0) }
    }

    /// Returns why the target must not be removed, or `nil` if it may.
    func check(_ target: FileTarget) -> SkipReason? {
        let path = target.path
        guard path.hasPrefix("/"), !path.split(separator: "/").contains(where: { $0 == ".." || $0 == "." }) else {
            return .outsideSearchedFolder
        }
        guard let status = FileStatus(path: path) else { return .alreadyGone }
        if protected.contains(path) || sealed.contains(where: { path == $0 || path.isInside($0) }) {
            return .protectedLocation
        }
        guard path.isInside(target.root) else { return .outsideSearchedFolder }
        // A link in one of the folders above would lead somewhere else than displayed.
        guard Files.resolved(path.parentPath) == path.parentPath else { return .outsideSearchedFolder }
        if status.isSymbolicLink && !target.isSymbolicLink { return .symbolicLink }
        guard status.identity == target.identity else { return .replaced }
        guard status.owner == userID else { return .foreignOwner }
        guard FileStatus(path: path.parentPath)?.identity.device == status.identity.device else { return .mountPoint }
        return nil
    }
}
