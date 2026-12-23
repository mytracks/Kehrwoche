import Foundation

/// Finds build products, dependencies and worktrees of Claude Code inside project folders.
struct ProjectDetector: Detector {
    struct Candidate: Sendable {
        let path: String
        let root: String
        let kind: FindingKind
        /// Whether contents or surroundings prove what the folder is. Otherwise Git must ignore it.
        let isRecognized: Bool
        var risk: Risk = .safe
        let reasons: [Reason]
    }

    func detect(_ context: ScanContext) async -> DetectorOutput {
        guard await context.environment.hasDeveloperTools() else {
            return DetectorOutput(issues: [ScanIssue(.projects, .failed("git: xcode-select"))])
        }
        let git = Git(environment: context.environment)
        var candidates: [Candidate] = []
        var worktreeOwners: [String] = []
        for root in SearchRoots.effective(context) {
            if Task.isCancelled { break }
            let found = Self.search(root, home: context.home)
            candidates += found.candidates
            worktreeOwners += found.worktreeOwners
        }
        let builds = await candidates.concurrentMap { await Self.finding(for: $0, git: git) }
        let worktrees = await worktreeOwners.concurrentMap { await ClaudeWorktrees.findings(repository: $0, git: git) }
        return DetectorOutput(
            findings: worktrees.flatMap(\.findings) + builds.compactMap(\.self), issues: worktrees.flatMap(\.issues))
    }

    // MARK: Search

    private static let skippedExtensions: Set<String> = [
        "xcodeproj", "xcworkspace", "xcassets", "xcarchive", "app", "framework", "xcframework", "photoslibrary",
        "playground", "bundle",
    ]

    static func search(_ root: String, home: String) -> (candidates: [Candidate], worktreeOwners: [String]) {
        var candidates: [Candidate] = []
        var worktreeOwners: [String] = []
        _ = FileTree.walk(root) { entry in
            if Task.isCancelled { return .stop }
            guard entry.isDirectory else { return .proceed }
            guard entry.depth > 0 else { return .proceed }
            guard entry.depth <= 12 else { return .skip }
            let path = entry.path
            let name = path.lastComponent
            if let candidate = candidate(path: path, name: name, root: root) {
                candidates.append(candidate)
                return .skip
            }
            if name == ".claude" {
                if Files.isDirectory(path.appending(component: "worktrees")) { worktreeOwners.append(path.parentPath) }
                return .proceed
            }
            if path.parentPath.lastComponent == ".claude" { return name == "worktrees" ? .proceed : .skip }
            if name.hasPrefix(".") || skippedExtensions.contains((name as NSString).pathExtension) { return .skip }
            if path == "\(home)/Library" { return .skip }
            return .proceed
        }
        return (candidates, worktreeOwners)
    }

    static func candidate(path: String, name: String, root: String) -> Candidate? {
        func hasSibling(_ names: String...) -> Bool {
            names.contains { Files.exists(path.parentPath.appending(component: $0)) }
        }
        func make(_ kind: FindingKind, recognized: Bool = true, risk: Risk = .safe, _ reasons: Reason...) -> Candidate {
            Candidate(path: path, root: root, kind: kind, isRecognized: recognized, risk: risk, reasons: reasons)
        }
        switch name {
        case ".build" where hasSibling("Package.swift"):
            return make(.swiftBuildFolder, .regenerated)
        case "node_modules" where hasSibling("package.json"):
            return make(.nodeModules, .dependenciesInstalledAgain)
        case ".next", ".turbo", ".parcel-cache", ".svelte-kit", ".nuxt", ".angular":
            return hasSibling("package.json") ? make(.webBuildCache, .regenerated) : nil
        case "Pods" where hasSibling("Podfile"):
            return make(.cocoaPods, .dependenciesInstalledAgain)
        case "target" where hasSibling("Cargo.toml"):
            return make(.rustTarget, .regenerated)
        case "target" where hasSibling("pom.xml"):
            return make(.buildFolder, .regenerated)
        case ".gradle" where hasSibling("build.gradle", "build.gradle.kts", "settings.gradle", "settings.gradle.kts"):
            return make(.gradleFolder, .regenerated)
        case ".venv", "venv":
            guard Files.exists(path.appending(component: "pyvenv.cfg")) else { return nil }
            return make(.pythonEnvironment, risk: .review, .dependenciesInstalledAgain)
        case "build":
            let recognized = isXcodeOutput(path) || Files.exists(path.appending(component: "CMakeCache.txt"))
                || hasSibling("build.gradle", "build.gradle.kts")
            return make(.buildFolder, recognized: recognized, .regenerated)
        default:
            let plain = name.lowercased().filter { $0.isLetter }
            guard plain.hasPrefix("deriveddata") else { return nil }
            return make(.projectDerivedData, recognized: isXcodeOutput(path), .regenerated)
        }
    }

    static func isXcodeOutput(_ path: String) -> Bool {
        let marks = [
            "ModuleCache.noindex", "CompilationCache.noindex", "Index.noindex", "SDKStatCaches.noindex", "XCBuildData",
            "Build/Intermediates.noindex", "Build/Products", "Intermediates.noindex",
        ]
        return marks.contains { Files.isDirectory(path.appending(component: $0)) }
    }

    // MARK: Decision

    static func finding(for candidate: Candidate, git: Git) async -> Finding? {
        var risk = candidate.risk
        var reasons = candidate.reasons
        let parent = candidate.path.parentPath
        let name = candidate.path.lastComponent

        if Git.repository(containing: parent) != nil {
            // Any doubt about versioned files means that the folder is not offered.
            guard let tracked = try? await git.output(["ls-files", "-z", "--", name], in: parent), tracked.isEmpty,
                  let ignored = try? await git.run(["check-ignore", "-q", "--", name], in: parent)
            else { return nil }
            switch ignored.status {
            case 0: break
            case 1 where candidate.isRecognized: break
            default: return nil
            }
            if !candidate.isRecognized {
                risk = max(risk, .review)
                reasons.append(.recognizedOnlyByGitIgnore)
            }
        } else if !candidate.isRecognized {
            return nil
        }

        let mayHoldProducts: Set<FindingKind> = [.buildFolder, .projectDerivedData, .swiftBuildFolder]
        if mayHoldProducts.contains(candidate.kind), containsReleaseProducts(candidate.path) {
            risk = max(risk, .review)
            reasons.append(.containsReleaseProducts)
        }
        return Finding(
            kind: candidate.kind, title: String(candidate.path.dropFirst(candidate.root.count + 1)),
            path: candidate.path, root: candidate.root, risk: risk, reasons: reasons)
    }

    static func containsReleaseProducts(_ path: String) -> Bool {
        let products: Set<String> = ["xcarchive", "dmg", "pkg", "ipa"]
        let thirdParty: Set<String> = ["SourcePackages", "checkouts", "artifacts", "repositories"]
        var found = false
        _ = FileTree.walk(path) { entry in
            let name = entry.name
            if entry.depth > 0, products.contains((name as NSString).pathExtension) {
                found = true
                return .stop
            }
            let isIrrelevant = name.hasSuffix(".noindex") || thirdParty.contains(name)
            return entry.isDirectory && (entry.depth >= 4 || (entry.depth > 0 && isIrrelevant)) ? .skip : .proceed
        }
        return found
    }
}
