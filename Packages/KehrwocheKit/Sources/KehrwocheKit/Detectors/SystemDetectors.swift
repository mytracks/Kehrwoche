import Foundation

struct PackageCacheDetector: Detector {
    private struct Cache {
        let name: String
        let path: String
        var mayHoldLocalWork = false
    }

    private static let caches = [
        Cache(name: "Homebrew", path: "Library/Caches/Homebrew"),
        Cache(name: "Swift Package Manager", path: "Library/Caches/org.swift.swiftpm"),
        Cache(name: "CocoaPods", path: "Library/Caches/CocoaPods"),
        Cache(name: "Carthage", path: "Library/Caches/org.carthage.CarthageKit"),
        Cache(name: "npm", path: ".npm/_cacache"),
        Cache(name: "npx", path: ".npm/_npx"),
        Cache(name: "Yarn", path: "Library/Caches/Yarn"),
        Cache(name: "pnpm", path: "Library/Caches/pnpm"),
        Cache(name: "Bun", path: ".bun/install/cache"),
        Cache(name: "Deno", path: "Library/Caches/deno"),
        Cache(name: "node-gyp", path: "Library/Caches/node-gyp"),
        Cache(name: "Playwright", path: "Library/Caches/ms-playwright"),
        Cache(name: "Puppeteer", path: ".cache/puppeteer"),
        Cache(name: "pip", path: "Library/Caches/pip"),
        Cache(name: "uv", path: ".cache/uv"),
        Cache(name: "Poetry", path: "Library/Caches/pypoetry"),
        Cache(name: "Go Build", path: "Library/Caches/go-build"),
        Cache(name: "Cargo", path: ".cargo/registry"),
        Cache(name: "Gradle", path: ".gradle/caches"),
        Cache(name: "Bazelisk", path: "Library/Caches/bazelisk"),
        Cache(name: "Maven", path: ".m2/repository", mayHoldLocalWork: true),
        Cache(name: "Hugging Face", path: ".cache/huggingface", mayHoldLocalWork: true),
    ]

    /// Names below `~/Library/Caches` that are listed here and not as app caches.
    static let namesInCaches = Set(caches.map(\.path).filter { $0.hasPrefix("Library/Caches/") }.map(\.lastComponent))

    func detect(_ context: ScanContext) async -> DetectorOutput {
        DetectorOutput(findings: Self.caches.compactMap { cache in
            let path = context.home.appending(component: cache.path)
            guard Files.isDirectory(path) else { return nil }
            return Finding(
                kind: .packageCache, title: cache.name, path: path, root: context.home,
                risk: cache.mayHoldLocalWork ? .review : .safe,
                reasons: cache.mayHoldLocalWork ? [.downloadedAgain, .mayHoldLocalWork] : [.downloadedAgain])
        })
    }
}

struct SystemDetector: Detector {
    /// Caches of macOS that do not carry the prefix `com.apple.`.
    private static let systemCaches: Set<String> = [
        "Animoji", "CloudKit", "FamilyCircle", "GameKit", "GeoServices", "Metadata", "PassKit", "SentryCrash",
        "SiriTTS", "askpermissiond", "familycircled", "knowledge-agent",
    ]

    func detect(_ context: ScanContext) async -> DetectorOutput {
        DetectorOutput(findings: appCaches(context) + logs(context) + (await temporaryFiles(context)))
    }

    private func appCaches(_ context: ScanContext) -> [Finding] {
        guard let root = Files.resolved("\(context.library)/Caches") else { return [] }
        return Files.subfolders(of: root)
            .filter {
                !$0.hasPrefix("com.apple.") && !Self.systemCaches.contains($0)
                    && !PackageCacheDetector.namesInCaches.contains($0)
            }
            .compactMap {
                Finding(
                    kind: .appCache, title: $0, path: root.appending(component: $0), root: root, risk: .review,
                    reasons: [.appCreatesCacheAgain],
                    minimumSize: max(context.settings.minimumSize, 50_000_000))
            }
    }

    private func logs(_ context: ScanContext) -> [Finding] {
        guard let root = Files.resolved("\(context.library)/Logs") else { return [] }
        return Files.names(in: root).compactMap {
            Finding(
                kind: .logs, title: $0, path: root.appending(component: $0), root: root, risk: .safe,
                reasons: [.notChangedRecently])
        }
    }

    private func temporaryFiles(_ context: ScanContext) async -> [Finding] {
        let environment = context.environment
        var findings: [Finding] = []
        for folder in [environment.sharedTemporaryFolder, environment.userTemporaryFolder].compactMap(\.self) {
            for name in Files.names(in: folder) {
                let path = folder.appending(component: name)
                guard FileStatus(path: path)?.owner == environment.userID, !name.hasPrefix("com.apple."),
                      // Session files of Claude Code have their own category.
                      name != "claude-\(environment.userID)"
                else { continue }
                // Tests and builds leave tens of thousands of tiny folders here. They are sorted out right away,
                // because as findings they would slow down the whole analysis.
                guard let measurement = try? await DirectorySizer.measure([path]) else { return findings }
                guard measurement.bytes >= context.settings.minimumSize else { continue }
                if let finding = Finding(
                    kind: .temporaryFiles, title: name, path: path, root: folder, risk: .safe,
                    reasons: [.notChangedRecently]) {
                    findings.append(finding)
                }
            }
        }
        return findings
    }
}

struct TrashDetector: Detector {
    func detect(_ context: ScanContext) async -> DetectorOutput {
        let environment = context.environment
        var output = DetectorOutput()
        let homeTrash = "\(context.home)/.Trash"
        if (try? FileManager.default.contentsOfDirectory(atPath: homeTrash)) == nil, Files.exists(homeTrash) {
            // Other volumes are protected in the same way and would only cause more questions by macOS.
            output.issues.append(ScanIssue(.trash, .accessDenied))
            return output
        }
        let homeVolume = try? URL(filePath: context.home).resourceValues(forKeys: [.volumeNameKey]).volumeName
        var trashes = [(homeVolume ?? "/", homeTrash)]
        for volume in Files.subfolders(of: environment.volumesFolder) {
            let path = "\(environment.volumesFolder)/\(volume)/.Trashes/\(environment.userID)"
            if Files.isDirectory(path) { trashes.append((volume, path)) }
        }
        output.findings = trashes.compactMap { volume, folder in
            let targets = Files.names(in: folder).filter { $0 != ".DS_Store" }.compactMap {
                FileTarget(path: folder.appending(component: $0), root: folder, allowsSymbolicLink: true)
            }
            guard !targets.isEmpty else { return nil }
            return Finding(
                id: "path:\(folder)", kind: .trash, title: volume, location: folder, risk: .review,
                reasons: [.itemCount(targets.count), .deletedPermanently], removal: .files(targets))
        }
        return output
    }
}
