import Foundation

/// Finds temporary session files and old versions. Conversations in `~/.claude/projects` are never looked at.
struct ClaudeCodeDetector: Detector {
    func detect(_ context: ScanContext) async -> DetectorOutput {
        DetectorOutput(findings: sessions(context) + versions(context))
    }

    private func sessions(_ context: ScanContext) -> [Finding] {
        let environment = context.environment
        let root = environment.sharedTemporaryFolder.appending(component: "claude-\(environment.userID)")
        guard let status = FileStatus(path: root), status.isDirectory, status.owner == environment.userID else {
            return []
        }
        let names = ClaudeSessionNames(home: context.home)
        return Files.subfolders(of: root).flatMap { group in
            let folder = root.appending(component: group)
            return Files.subfolders(of: folder).compactMap { session in
                let path = folder.appending(component: session)
                let contents = Self.contents(of: path)
                return Finding(
                    kind: .claudeSession, title: names[session] ?? session, path: path, root: root, risk: .safe,
                    reasons: (contents.isEmpty ? [] : [.contents(contents)]) + [.sessionTemporaryFiles])
            }
        }
    }

    /// Names that help to recognize what a session worked on.
    static func contents(of session: String) -> [String] {
        let scratchpad = session.appending(component: "scratchpad")
        let folder = Files.isDirectory(scratchpad) ? scratchpad : session
        let names = Files.names(in: folder).filter { !$0.hasPrefix(".") }
        return Array(names.prefix(4)) + (names.count > 4 ? ["…"] : [])
    }

    private func versions(_ context: ScanContext) -> [Finding] {
        // The command line tool may be linked to an older version than the newest one.
        let active = Files.resolved("\(context.home)/.local/bin/claude")
        return [
            "\(context.library)/Application Support/Claude/claude-code",
            "\(context.library)/Application Support/Claude/claude-code-vm",
            "\(context.home)/.local/share/claude/versions",
        ].flatMap { folder -> [Finding] in
            guard let root = Files.resolved(folder) else { return [] }
            let versions = Files.names(in: root)
                .filter { $0.wholeMatch(of: /[0-9]+(\.[0-9]+)+/) != nil }
                .sorted { $0.compare($1, options: .numeric) == .orderedAscending }
            guard let newest = versions.last else { return [] }
            return versions.dropLast().compactMap { version in
                let path = root.appending(component: version)
                if let active, active == path || active.isInside(path) { return nil }
                return Finding(
                    kind: .claudeVersion, title: "Claude Code \(version)", path: path, root: root, risk: .safe,
                    reasons: [.superseded(by: newest)])
            }
        }
    }
}

enum ClaudeWorktrees {
    struct Worktree: Equatable {
        var path = ""
        var branch: String?
        var isLocked = false
        var isBare = false
    }

    static func parse(_ text: String) -> [Worktree] {
        text.components(separatedBy: "\n\n").compactMap { block in
            var worktree = Worktree()
            for line in block.split(separator: "\n") {
                let parts = line.split(separator: " ", maxSplits: 1)
                let value = parts.count > 1 ? String(parts[1]) : ""
                switch parts.first {
                case "worktree": worktree.path = value
                case "branch": worktree.branch = value.replacing("refs/heads/", with: "", maxReplacements: 1)
                case "locked": worktree.isLocked = true
                case "bare": worktree.isBare = true
                default: break
                }
            }
            return worktree.path.isEmpty ? nil : worktree
        }
    }

    static func findings(repository: String, git: Git) async -> DetectorOutput {
        let folder = repository.appending(component: ".claude/worktrees")
        do {
            let list = parse(try await git.output(["worktree", "list", "--porcelain"], in: repository))
            var findings: [Finding] = []
            for worktree in list where worktree.path.isInside(folder) && Files.isDirectory(worktree.path) {
                let blocker = try await blocker(for: worktree, git: git)
                findings.append(Finding(
                    id: "path:\(worktree.path)", kind: .claudeWorktree,
                    title: "\(repository.lastComponent): \(worktree.path.lastComponent)", location: worktree.path,
                    risk: .review,
                    reasons: blocker == nil
                        ? [.noUnfinishedWork, worktree.branch.map { .branchIsKept($0) } ?? .commitIsKept] : [],
                    blocker: blocker,
                    removal: .tool(.removeWorktree(repository: repository, path: worktree.path))))
            }
            return DetectorOutput(findings: findings)
        } catch {
            return DetectorOutput(issues: [ScanIssue(.claudeCode, .failed("\(repository): \(describe(error))"))])
        }
    }

    private static func blocker(for worktree: Worktree, git: Git) async throws -> Blocker? {
        if worktree.isLocked { return .locked }
        let changes = try await git.output(["status", "--porcelain", "--untracked-files=normal"], in: worktree.path)
        if !changes.isEmpty { return .uncommittedChanges }
        guard worktree.branch == nil else { return nil }
        let references = try await git.output(
            ["for-each-ref", "--count=1", "--contains", "HEAD", "refs/heads", "refs/tags", "refs/remotes"],
            in: worktree.path)
        return references.isEmpty ? .commitWithoutBranch : nil
    }
}
