import Foundation
import Testing
@testable import KehrwocheKit

struct XcodeDetectorTests {
    private let hash = "abcdefghijklmnopqrstuvwxyzab"
    private let derivedData = "Library/Developer/Xcode/DerivedData"

    private func detect(_ home: TestHome) async -> [Finding] {
        await XcodeDetector().detect(home.context()).findings
    }

    @Test func derivedDataOfExistingMissingAndUnmountedProjects() async throws {
        let home = try TestHome()
        let project = try home.folder("Projects/Here/Here.xcodeproj")
        for (name, path) in [
            ("Here", project), ("Gone", home.home + "/Projects/Gone/Gone.xcodeproj"),
            ("Away", home.base + "/Volumes/External/Away.xcodeproj"),
        ] {
            try home.plist("\(derivedData)/\(name)-\(hash)/info.plist", [
                "WorkspacePath": path, "LastAccessedDate": TestHome.now,
            ])
        }
        let findings = await detect(home)
        #expect(findings.titled("Here")?.reasons == [.regenerated])
        #expect(findings.titled("Gone")?.reasons == [.projectMissing(path: home.home + "/Projects/Gone/Gone.xcodeproj")])
        #expect(findings.titled("Away")?.reasons.first
            == .volumeNotMounted(path: home.base + "/Volumes/External/Away.xcodeproj"))
        #expect(findings.allSatisfy { $0.risk == .safe && $0.kind == .derivedData })
    }

    @Test func sharedCachesButNotUnknownFolders() async throws {
        let home = try TestHome()
        try home.file("\(derivedData)/CompilationCache.noindex/a")
        try home.file("\(derivedData)/My important folder/a")
        let findings = await detect(home)
        #expect(findings.map(\.title) == ["CompilationCache.noindex"])
        #expect(findings.first?.kind == .xcodeSharedCache)
    }

    @Test func olderDeviceSupportOfTheSameModelIsSuperseded() async throws {
        let home = try TestHome()
        for name in ["iPhone17,1 26.1 (23B85)", "iPhone17,1 27.2 (24B156)", "iPad14,10 26.1 (23B85)", "17.0 (21A328)"] {
            try home.file("Library/Developer/Xcode/iOS DeviceSupport/\(name)/Symbols/a")
        }
        let findings = await detect(home)
        #expect(findings.titled("iPhone17,1 26.1 (23B85)")?.risk == .safe)
        #expect(findings.titled("iPhone17,1 26.1 (23B85)")?.reasons.first == .superseded(by: "27.2"))
        #expect(findings.titled("iPhone17,1 27.2 (24B156)")?.risk == .review)
        #expect(findings.titled("iPad14,10 26.1 (23B85)")?.risk == .review)
        #expect(findings.titled("17.0 (21A328)")?.risk == .review)
    }

    @Test func archivesNeedCaution() async throws {
        let home = try TestHome()
        try home.plist("Library/Developer/Xcode/Archives/2024-01-01/App.xcarchive/Info.plist", [
            "Name": "App", "CreationDate": TestHome.now,
            "ApplicationProperties": ["CFBundleShortVersionString": "1.2", "CFBundleVersion": "34"],
        ])
        let archive = try #require(await detect(home).titled("App 1.2 (34)"))
        #expect(archive.risk == .caution && archive.isAlwaysTrashed)
    }

    @Test func connectedDevicesAreNeverListed() async throws {
        let home = try TestHome()
        try home.file("Library/Developer/CoreDevice/DeviceFS/device-1/AppDataContainers/app/file")
        var findings: [Finding] = []
        for detector in Detectors.all { findings += await detector.detect(home.context()).findings }
        #expect(!findings.contains { $0.location.contains("CoreDevice") })
    }
}

struct SimulatorDetectorTests {
    static let devices = """
        {"devices":{"com.apple.CoreSimulator.SimRuntime.iOS-27-0":[
        {"dataPath":"/h/Devices/A/data","udid":"A","isAvailable":true,"state":"Booted","name":"Phone","lastUsedAt":"2026-12-20T13:15:26Z"},
        {"dataPath":"/h/Devices/B/data","udid":"B","isAvailable":true,"state":"Shutdown","name":"Pad"}],
        "com.apple.CoreSimulator.SimRuntime.iOS-18-0":[
        {"dataPath":"/h/Devices/C/data","udid":"C","isAvailable":false,"state":"Shutdown","name":"Old"}]}}
        """
    static let runtimes = """
        {"R1":{"identifier":"R1","runtimeIdentifier":"com.apple.CoreSimulator.SimRuntime.iOS-27-0","version":"27.0","build":"24A434","deletable":true,"sizeBytes":8067000161},
        "R2":{"identifier":"R2","runtimeIdentifier":"com.apple.CoreSimulator.SimRuntime.watchOS-27-0","version":"27.0","build":"24R362","deletable":true,"sizeBytes":3},
        "R3":{"identifier":"R3","runtimeIdentifier":"com.apple.CoreSimulator.SimRuntime.tvOS-27-0","deletable":false,"sizeBytes":3}}
        """

    static let answers: FakeRunner.Answer = { tool, arguments in
        guard tool == "xcrun" else { return nil }
        if arguments == ["simctl", "list", "devices", "-j"] { return .text(devices) }
        if arguments == ["simctl", "runtime", "list", "-j"] { return .text(runtimes) }
        return nil
    }

    @Test func ratesSimulatorsAndRuntimes() async throws {
        let home = try TestHome()
        let findings = await SimulatorDetector().detect(home.context(FakeRunner(Self.answers))).findings
        #expect(findings.titled("Phone")?.blocker == .running)
        #expect(findings.titled("Pad")?.risk == .review && findings.titled("Pad")?.blocker == nil)
        #expect(findings.titled("Old")?.risk == .safe)
        #expect(findings.titled("Old")?.reasons == [.systemVersion("iOS 18.0"), .runtimeMissing])
        #expect(findings.titled("iOS 27.0 (24A434)")?.blocker == .running)
        #expect(findings.titled("watchOS 27.0 (24R362)")?.blocker == nil)
        #expect(!findings.contains { $0.id == "runtime:R3" })
    }

    @Test func doesNotCallXcrunWithoutDeveloperTools() async throws {
        let home = try TestHome()
        let runner = FakeRunner { tool, _ in tool == "xcode-select" ? .failure("") : nil }
        let output = await SimulatorDetector().detect(home.context(runner))
        #expect(output.findings.isEmpty && output.issues.isEmpty)
        #expect(runner.calls == ["xcode-select -p"])
    }

    @Test func leftoverTestSimulators() async throws {
        let home = try TestHome()
        try home.file("Library/Developer/XCTestDevices/UDID/data")
        let output = await SimulatorDetector().detect(home.context(FakeRunner(Self.answers)))
        #expect(output.findings.titled("XCTestDevices")?.risk == .safe)
    }
}

struct ProjectDetectorTests {
    private func detect(_ home: TestHome) async -> [Finding] {
        await ProjectDetector().detect(home.context(roots: [home.home + "/P"])).findings
    }

    @Test func recognizesByEvidence() async throws {
        let home = try TestHome()
        try home.file("P/pkg/Package.swift")
        try home.file("P/pkg/.build/debug/a")
        try home.file("P/web/package.json")
        try home.file("P/web/node_modules/x/node_modules/y/index.js")
        try home.file("P/app/DerivedData-Mac/ModuleCache.noindex/a")
        try home.file("P/other/build/notes.txt")
        try home.file("P/loose/.build/a")
        try home.file("P/loose/node_modules/a")
        let findings = await detect(home)
        #expect(Set(findings.map(\.title)) == ["pkg/.build", "web/node_modules", "app/DerivedData-Mac"])
        #expect(findings.allSatisfy { $0.risk == .safe })
    }

    @Test func gitDecidesAboutBuildFolders() async throws {
        let home = try TestHome()
        for name in ["tracked", "ignored", "unknown", "xcode"] {
            try home.file("P/\(name)/source.txt")
            try home.file("P/\(name)/build/file.txt")
            try home.git("init", "-q", in: home.home + "/P/\(name)")
        }
        try home.file("P/xcode/build/Build/Products/a")
        try home.git("add", "-f", "build/file.txt", in: home.home + "/P/tracked")
        try "build/\n".write(toFile: home.home + "/P/ignored/.gitignore", atomically: true, encoding: .utf8)
        try "build/\n".write(toFile: home.home + "/P/tracked/.gitignore", atomically: true, encoding: .utf8)

        let findings = await detect(home)
        #expect(Set(findings.map(\.title)) == ["ignored/build", "xcode/build"])
        #expect(findings.titled("ignored/build")?.risk == .review)
        #expect(findings.titled("ignored/build")?.reasons.contains(.recognizedOnlyByGitIgnore) == true)
        #expect(findings.titled("xcode/build")?.risk == .safe)
    }

    @Test func failingGitMeansHandsOff() async throws {
        let home = try TestHome()
        try home.file("P/pkg/Package.swift")
        try home.file("P/pkg/.build/debug/a")
        try home.folder("P/pkg/.git")
        #expect(await detect(home).isEmpty)
    }

    @Test func releaseProductsNeedReview() async throws {
        let home = try TestHome()
        try home.file("P/app/build/Build/Products/a")
        try home.file("P/app/build/release/App.xcarchive/Info.plist")
        let finding = try #require(await detect(home).titled("app/build"))
        #expect(finding.risk == .review && finding.reasons.contains(.containsReleaseProducts))
    }

    @Test func worktrees() async throws {
        let home = try TestHome()
        let repository = home.home + "/P/app"
        try home.file("P/app/a.txt")
        try "build/\n".write(toFile: repository + "/.gitignore", atomically: true, encoding: .utf8)
        try home.git("init", "-q", in: repository)
        try home.git("add", "-A", in: repository)
        try home.git("commit", "-qm", "one", in: repository)
        func add(_ name: String, _ options: String...) throws -> String {
            let path = "\(repository)/.claude/worktrees/\(name)"
            let process = ["worktree", "add", "-q"] + options + [path]
            switch process.count {
            case 5: try home.git(process[0], process[1], process[2], process[3], process[4], in: repository)
            default: try home.git(process[0], process[1], process[2], process[3], process[4], process[5], in: repository)
            }
            return path
        }
        _ = try add("clean", "-b", "claude/clean")
        let dirty = try add("dirty", "-b", "claude/dirty")
        try home.file(dirty + "/new.txt")
        try home.file(dirty + "/build/Build/Products/a")
        _ = try add("detached", "--detach")
        let orphan = try add("orphan", "--detach")
        try home.file(orphan + "/a.txt", bytes: 99)
        try home.git("commit", "-qam", "two", in: orphan)
        let locked = try add("locked", "-b", "claude/locked")
        try home.git("worktree", "lock", locked, in: repository)

        let findings = await detect(home)
        #expect(findings.titled("app: clean")?.blocker == nil)
        #expect(findings.titled("app: clean")?.reasons == [.noUnfinishedWork, .branchIsKept("claude/clean")])
        #expect(findings.titled("app: clean")?.risk == .review)
        #expect(findings.titled("app: dirty")?.blocker == .uncommittedChanges)
        #expect(findings.titled("app: detached")?.blocker == nil)
        #expect(findings.titled("app: orphan")?.blocker == .commitWithoutBranch)
        #expect(findings.titled("app: locked")?.blocker == .locked)
        #expect(findings.titled("app/.claude/worktrees/dirty/build")?.risk == .safe)
    }

    @Test func automaticRootsComeFromXcodeProjects() throws {
        let home = try TestHome()
        let project = try home.folder("Work/All/App/Sub/App.xcodeproj")
        try home.folder("Work/All/App/.git")
        let single = try home.folder("Single/Single.xcodeproj")
        for (index, path) in [project, single, home.home + "/Downloads/X/X.xcodeproj"].enumerated() {
            try home.plist("Library/Developer/Xcode/DerivedData/P\(index)/info.plist", ["WorkspacePath": path])
        }
        // The home folder itself is never searched as a whole.
        #expect(SearchRoots.automatic(home.environment()) == [home.home + "/Single", home.home + "/Work/All"])
    }
}

struct ClaudeCodeDetectorTests {
    @Test func sessionsAndOldVersionsButNoConversations() async throws {
        let home = try TestHome()
        try home.file("\(home.base)/tmp/claude-\(getuid())/s/123/file")
        try home.file("\(home.base)/tmp/claude-\(getuid())/s/456/scratchpad/ios-build/file")
        try home.file(".claude/projects/p/history.jsonl", bytes: 100_000)
        for version in ["2.1.9", "2.1.10", "2.1.11"] {
            try home.file("Library/Application Support/Claude/claude-code/\(version)/claude")
            try home.file(".local/share/claude/versions/\(version)")
        }
        try home.folder(".local/bin")
        try FileManager.default.createSymbolicLink(
            atPath: home.home + "/.local/bin/claude",
            withDestinationPath: home.home + "/.local/share/claude/versions/2.1.9")
        let findings = await ClaudeCodeDetector().detect(home.context()).findings
        #expect(findings.titled("123")?.kind == .claudeSession)
        #expect(findings.titled("456")?.reasons.first == .contents(["ios-build"]))
        #expect(findings.filter { $0.kind == .claudeVersion }.map(\.location.lastComponent) == ["2.1.9", "2.1.10", "2.1.10"])
        #expect(!findings.contains { $0.location.contains(".claude/projects") })
    }
}

struct ClaudeSessionNamesTests {
    private func title(of folder: String, in home: TestHome) async throws -> String? {
        let path = try home.file("\(home.base)/tmp/claude-\(getuid())/\(folder)/scratchpad/file").parentPath.parentPath
        return await ClaudeCodeDetector().detect(home.context()).findings.first { $0.path == path }?.title
    }

    private func json(_ path: String, _ text: String, in home: TestHome) throws {
        try Data(text.utf8).write(to: URL(filePath: home.file(path)))
    }

    @Test func folderNumber() {
        #expect(ClaudeSessionNames.folderNumber(of: "00000000-0000-4000-8000-000000000001") == "646178507792")
    }

    @Test func namesOfDesktopSessions() async throws {
        let home = try TestHome()
        try json("Library/Application Support/Claude/claude-code-sessions/a/b/local_1.json",
                 #"{"title": "Weather app", "cliSessionId": "new", "priorCliSessionIds": ["old"]}"#, in: home)
        for id in ["new", "old"] {
            #expect(try await title(of: "s/\(ClaudeSessionNames.folderNumber(of: id))", in: home) == "Weather app")
            #expect(try await title(of: "-Users-me-Weather/\(id)", in: home) == "Weather app")
        }
    }

    @Test func namesOfRunningSessions() async throws {
        let home = try TestHome()
        try json(".claude/sessions/1.json", #"{"sessionId": "cli", "name": "Terminal"}"#, in: home)
        #expect(try await title(of: "s/\(ClaudeSessionNames.folderNumber(of: "cli"))", in: home) == "Terminal")
    }

    @Test func folderNameWithoutKnownName() async throws {
        let home = try TestHome()
        let folder = "Library/Application Support/Claude/claude-code-sessions/a/b"
        try json("\(folder)/local_1.json", "damaged", in: home)
        try json("\(folder)/local_2.json", #"{"title": "  ", "cliSessionId": "blank"}"#, in: home)
        try json("\(folder)/local_3.json", #"{"title": 5, "cliSessionId": "number", "priorCliSessionIds": "x"}"#, in: home)
        // Only the conversation knows this session, and it must not be read.
        try json(".claude/projects/p/hidden.jsonl", #"{"sessionId": "hidden", "title": "Secret"}"#, in: home)
        for id in ["blank", "number", "hidden"] {
            let number = ClaudeSessionNames.folderNumber(of: id)
            #expect(try await title(of: "s/\(number)", in: home) == number)
        }
    }
}

struct SystemDetectorTests {
    @Test func cachesLogsAndTemporaryFiles() async throws {
        let home = try TestHome()
        try home.file("Library/Caches/com.apple.Safari/a")
        try home.file("Library/Caches/com.example.App/a")
        try home.file("Library/Caches/Homebrew/a")
        try home.file(".m2/repository/a")
        try home.file("Library/Logs/App/a")
        try home.file("\(home.base)/tmp/old/a")
        try home.file("\(home.base)/tmp/claude-\(getuid())/s/1/a")
        let findings = await SystemDetector().detect(home.context()).findings
        #expect(Set(findings.map(\.title)) == ["com.example.App", "App", "old"])
        #expect(findings.titled("com.example.App")?.risk == .review)
        let packages = await PackageCacheDetector().detect(home.context()).findings
        #expect(packages.titled("Homebrew")?.risk == .safe)
        #expect(packages.titled("Maven")?.risk == .review)
    }

    @Test func smallTemporaryFilesDoNotBecomeFindings() async throws {
        let home = try TestHome()
        for number in 0..<200 { try home.file("\(home.base)/usertmp/small-\(number)/a") }
        try home.file("\(home.base)/usertmp/large/a", bytes: 2_000_000)
        var settings = ScanSettings()
        settings.minimumSize = 1_000_000
        let context = ScanContext(environment: home.environment(), settings: settings)
        #expect(await SystemDetector().detect(context).findings.map(\.title) == ["large"])
    }

    @Test func trash() async throws {
        let home = try TestHome()
        try home.file(".Trash/a/b")
        try home.file(".Trash/c")
        let output = await TrashDetector().detect(home.context())
        #expect(output.findings.first?.reasons.first == .itemCount(2))
        #expect(output.findings.first?.isAlwaysPermanent == true)
    }

    @Test func unreadableTrashIsReported() async throws {
        let home = try TestHome()
        let trash = try home.folder(".Trash")
        chmod(trash, 0)
        defer { chmod(trash, 0o700) }
        #expect(await TrashDetector().detect(home.context()).issues == [ScanIssue(.trash, .accessDenied)])
    }
}
