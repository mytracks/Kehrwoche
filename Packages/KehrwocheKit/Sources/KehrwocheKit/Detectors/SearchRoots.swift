import Foundation

/// Decides which project folders to search.
public enum SearchRoots {
    private static let commonNames = [
        "Developer", "Development", "Projects", "dev", "Code", "code", "src", "repos", "git", "workspace", "Sites",
    ]

    public static func automatic(_ environment: ScanEnvironment) -> [String] {
        let home = environment.home
        var candidates = commonNames.map { home.appending(component: $0) }
        if let derivedData = Files.resolved(environment.derivedDataFolder) {
            candidates += Files.subfolders(of: derivedData).compactMap { name in
                let info = derivedData.appending(component: name).appending(component: "info.plist")
                guard let project = Files.propertyList(info)?["WorkspacePath"] as? String else { return nil }
                return root(forProject: project, environment: environment)
            }
        }
        return withoutNested(candidates.compactMap { path in
            Files.resolved(path).flatMap { Files.isDirectory($0) ? $0 : nil }
        })
    }

    /// The folder next to which other projects are expected: the parent of the repository or project folder.
    static func root(forProject project: String, environment: ScanEnvironment) -> String? {
        guard !Files.isMissing(project) else { return nil }
        let home = environment.home
        let unsuitable = project.isInside(home)
            ? ["\(home)/Library", "\(home)/Downloads", "\(home)/.Trash"]
            : [environment.sharedTemporaryFolder, "/tmp", "/var", "/private/var", "/Applications", "/System", "/Library"]
        guard !unsuitable.contains(where: { project.isInside($0) }) else { return nil }

        let isBundle = project.hasSuffix(".xcodeproj") || project.hasSuffix(".xcworkspace")
        let folder = Git.repository(containing: project) ?? (isBundle ? project.parentPath : project)
        // A worktree of Claude Code lies inside the repository it belongs to.
        if let range = folder.range(of: "/.claude/worktrees/") {
            return root(forProject: String(folder[..<range.lowerBound]), environment: environment)
        }
        let parent = folder.parentPath
        let isTooBroad = parent == "/" || parent == home || home.isInside(parent)
            || parent.parentPath == environment.volumesFolder
        return isTooBroad ? folder : parent
    }

    static func withoutNested(_ paths: [String]) -> [String] {
        var identities: Set<FileIdentity> = []
        let unique = paths.sorted { $0.count < $1.count }.filter { path in
            // `dev` and `Dev` are the same folder on most volumes.
            FileStatus(path: path).map { identities.insert($0.identity).inserted } ?? false
        }
        return unique.filter { path in !unique.contains { path.isInside($0) } }.sorted()
    }

    static func effective(_ context: ScanContext) -> [String] {
        guard let configured = context.settings.searchRoots else { return automatic(context.environment) }
        return withoutNested(configured.compactMap(Files.resolved))
    }
}
