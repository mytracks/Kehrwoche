import Foundation
import Synchronization
import Testing
@testable import KehrwocheKit

private struct StubDetector: Detector {
    var output: DetectorOutput
    func detect(_ context: ScanContext) async -> DetectorOutput { output }
}

private func collect(_ stream: AsyncStream<ScanEvent>) async -> (findings: [Finding], issues: [ScanIssue]) {
    var findings: [String: Finding] = [:]
    var issues: [ScanIssue] = []
    for await event in stream {
        switch event {
        case .finding(let finding): findings[finding.id] = finding
        case .withdrawn(let id): findings[id] = nil
        case .issue(let issue): issues.append(issue)
        case .progress, .finished: break
        }
    }
    return (findings.values.sorted { $0.id < $1.id }, issues)
}

private func fileFinding(
    _ path: String, root: String, risk: Risk = .safe, blocker: Blocker? = nil, kind: FindingKind = .buildFolder
) throws -> Finding {
    try #require(Finding(kind: kind, title: path.lastComponent, path: path, root: root, risk: risk, reasons: [], blocker: blocker))
}

struct ScanEngineTests {
    private func scan(
        _ home: TestHome, _ findings: [[Finding]], runner: FakeRunner = FakeRunner(), settings: ScanSettings? = nil
    ) async -> (findings: [Finding], issues: [ScanIssue]) {
        var standard = ScanSettings()
        standard.minimumSize = 0
        let detectors = findings.map { StubDetector(output: DetectorOutput(findings: $0)) }
        return await collect(ScanEngine(environment: home.environment(runner), detectors: detectors)
            .scan(settings: settings ?? standard))
    }

    @Test func dropsFindingsInsideRemovableOnes() async throws {
        let home = try TestHome()
        let inner = try home.file("a/open/build/x").parentPath
        let blockedInner = try home.file("a/blocked/build/x").parentPath
        let findings = try [
            [fileFinding(inner, root: home.home), fileFinding(blockedInner, root: home.home)],
            [fileFinding(home.home + "/a/open", root: home.home),
             fileFinding(home.home + "/a/blocked", root: home.home, blocker: .uncommittedChanges)],
        ]
        for order in [findings, findings.reversed()] {
            let result = await scan(home, order)
            #expect(Set(result.findings.map(\.location)) == [
                home.home + "/a/open", home.home + "/a/blocked", blockedInner,
            ])
        }
    }

    @Test func measuresAndDates() async throws {
        let home = try TestHome()
        try home.file("a/x", bytes: 500_000, daysAgo: 7)
        let finding = try fileFinding(home.home + "/a", root: home.home)
        let result = try #require(await scan(home, [[finding]]).findings.first)
        #expect(result.size.bytes >= 500_000)
        #expect(abs(try #require(result.lastUsed).timeIntervalSince(TestHome.now) + 7 * 86_400) < 5)
    }

    @Test func leavesOutSmallAndExcludedFindings() async throws {
        let home = try TestHome()
        try home.file("small/x", bytes: 1000)
        try home.file("big/sub/x", bytes: 300_000)
        try home.file("other/x", bytes: 300_000)
        var settings = ScanSettings()
        settings.minimumSize = 100_000
        settings.exclusions = [Exclusion(try fileFinding(home.home + "/big", root: home.home))]
        let findings = try ["small", "big/sub", "other"].map { try fileFinding("\(home.home)/\($0)", root: home.home) }
        #expect(await scan(home, [findings], settings: settings).findings.map(\.title) == ["other"])
    }

    @Test func blocksFindingsInUse() async throws {
        let home = try TestHome()
        let file = try home.file("a/x")
        let runner = FakeRunner { tool, _ in tool == "lsof" ? .text("p1\ncXcode\nn\(file)\n") : nil }
        let result = await scan(home, [[try fileFinding(home.home + "/a", root: home.home)]], runner: runner)
        #expect(result.findings.first?.blocker == .inUse(process: "Xcode"))
    }

    @Test func reportsUnknownOpenFiles() async throws {
        let home = try TestHome()
        let runner = FakeRunner { tool, _ in tool == "lsof" ? .failure("broken") : nil }
        #expect(await scan(home, [[]], runner: runner).issues == [ScanIssue(.openFiles, .failed("broken"))])
    }

    @Test func scanningChangesNothing() async throws {
        let home = try TestHome()
        try home.file("Developer/pkg/Package.swift")
        try home.file("Developer/pkg/.build/a")
        try home.file(".Trash/a")
        let before = try FileManager.default.subpathsOfDirectory(atPath: home.base).sorted()
        let runner = FakeRunner { tool, arguments in
            SimulatorDetectorTests.answers(tool, arguments) ?? PodmanTests.answers()(tool, arguments)
        }
        var settings = ScanSettings()
        settings.minimumSize = 0
        let environment = home.environment(runner, tools: PodmanTests.tools)
        let result = await collect(ScanEngine(environment: environment).scan(settings: settings))
        #expect(!result.findings.isEmpty)
        #expect(try FileManager.default.subpathsOfDirectory(atPath: home.base).sorted() == before)
        let words = ["delete", "rm", "rmi", "prune", "start", "remove", "erase", "fstrim"]
        #expect(!runner.calls.contains { call in call.split(separator: " ").contains { words.contains(String($0)) } })
    }
}

struct PathGuardTests {
    private func check(_ home: TestHome, _ target: FileTarget?, projects: [String] = []) throws -> SkipReason? {
        PathGuard(environment: home.environment(), projectFolders: projects).check(try #require(target))
    }

    @Test func allowsAnUnchangedFolder() throws {
        let home = try TestHome()
        let path = try home.file("P/app/build/x").parentPath
        #expect(try check(home, FileTarget(path: path, root: home.home + "/P")) == nil)
    }

    @Test func refusesReplacedFoldersAndLinks() throws {
        let home = try TestHome()
        let path = try home.file("P/app/build/x").parentPath
        let target = FileTarget(path: path, root: home.home + "/P")
        try FileManager.default.moveItem(atPath: path, toPath: path + "-old")
        #expect(try check(home, target) == .alreadyGone)
        try home.file("P/app/build/other")
        #expect(try check(home, target) == .replaced)
        try FileManager.default.removeItem(atPath: path)
        try FileManager.default.createSymbolicLink(atPath: path, withDestinationPath: path + "-old")
        #expect(try check(home, target) == .symbolicLink)
        #expect(FileTarget(path: path, root: home.home + "/P") == nil)
    }

    @Test func refusesALinkedParent() throws {
        let home = try TestHome()
        let path = try home.file("P/app/build/x").parentPath
        let target = FileTarget(path: path, root: home.home + "/P")
        try FileManager.default.moveItem(atPath: home.home + "/P/app", toPath: home.home + "/elsewhere")
        try FileManager.default.createSymbolicLink(
            atPath: home.home + "/P/app", withDestinationPath: home.home + "/elsewhere")
        #expect(try check(home, target) == .outsideSearchedFolder)
    }

    @Test func refusesPathsOutsideTheSearchedFolder() throws {
        let home = try TestHome()
        let path = try home.file("Q/build/x").parentPath
        #expect(try check(home, FileTarget(path: path, root: home.home + "/P")) == .outsideSearchedFolder)
        #expect(try check(home, FileTarget(path: path, root: path)) == .outsideSearchedFolder)
        let tricky = home.home + "/P/../Q/build"
        try home.folder("P")
        #expect(try check(home, FileTarget(path: tricky, root: home.home + "/P")) == .outsideSearchedFolder)
    }

    @Test func refusesProtectedLocations() throws {
        let home = try TestHome()
        let folders = ["Documents", "Library/Caches", ".claude/projects/p", "Library/Developer/CoreDevice/DeviceFS/d", ".ssh"]
        for folder in folders {
            let path = try home.folder(folder)
            #expect(try check(home, FileTarget(path: path, root: home.home)) == .protectedLocation, "\(folder)")
        }
        #expect(try check(home, FileTarget(path: home.home, root: "/")) == .protectedLocation)
        #expect(try check(home, FileTarget(path: "/Users", root: "/")) == .protectedLocation)
        let projects = try home.folder("Work/Projects")
        #expect(try check(home, FileTarget(path: projects, root: home.home), projects: [projects]) == .protectedLocation)
        #expect(try check(home, FileTarget(path: home.home + "/Work", root: home.home), projects: [projects])
            == .protectedLocation)
    }

    @Test func refusesForeignOwnersAndMountPoints() throws {
        let home = try TestHome()
        #expect(try check(home, FileTarget(path: "/usr/bin", root: "/usr")) == .foreignOwner)
        #expect(try check(home, FileTarget(path: "/dev", root: "/")) != nil)
    }
}

struct CleanupEngineTests {
    private func clean(
        _ home: TestHome, _ findings: [Finding], mode: RemovalMode = .delete, runner: FakeRunner = FakeRunner(),
        tools: Tools = Tools(), stop: StopSignal = StopSignal(), onEvent: (CleanupEvent) -> Void = { _ in }
    ) async -> (report: CleanupReport, trashed: [String]) {
        let log = TrashLog()
        let engine = CleanupEngine(environment: home.environment(runner, tools: tools)) { path in
            log.add(path)
            try FileManager.default.removeItem(atPath: path)
        }
        var report = CleanupReport()
        for await event in engine.remove(findings, mode: mode, settings: ScanSettings(), stop: stop) {
            onEvent(event)
            if case .completed(let value) = event { report = value }
        }
        return (report, log.paths)
    }

    private final class TrashLog: Sendable {
        private let state = Mutex<[String]>([])
        func add(_ path: String) { state.withLock { $0.append(path) } }
        var paths: [String] { state.withLock { $0 } }
    }

    @Test func deletesOnlyWhatWasSelected() async throws {
        let home = try TestHome()
        let selected = try home.file("P/a/build/x").parentPath
        let other = try home.file("P/b/build/x").parentPath
        let result = await clean(home, [try fileFinding(selected, root: home.home + "/P")])
        #expect(result.report.items.map(\.outcome) == [.deleted])
        #expect(!home.exists(selected) && home.exists(other) && home.exists(home.home + "/P/a"))
        #expect(result.trashed.isEmpty)
    }

    @Test func respectsTheWayOfRemoval() async throws {
        let home = try TestHome()
        let build = try home.file("P/a/build/x").parentPath
        let archive = try home.file("P/b/App.xcarchive/x").parentPath
        let trash = try home.file(".Trash/x")
        let archived = try fileFinding(archive, root: home.home + "/P", risk: .caution, kind: .archive)
        #expect(await clean(home, [archived]).trashed == [archive])

        let trashFinding = Finding(
            id: "t", kind: .trash, title: "t", location: home.home + "/.Trash", risk: .review, reasons: [],
            removal: .files([try #require(FileTarget(path: trash, root: home.home + "/.Trash"))]))
        let result = await clean(home, [trashFinding, try fileFinding(build, root: home.home + "/P")], mode: .trash)
        #expect(result.trashed == [build])
        #expect(!home.exists(trash) && home.exists(home.home + "/.Trash"))
    }

    @Test func skipsFilesInUseAndContinues() async throws {
        let home = try TestHome()
        let used = try home.file("P/a/build/x")
        let free = try home.file("P/b/build/x").parentPath
        let runner = FakeRunner { tool, _ in tool == "lsof" ? .text("p1\ncXcode\nn\(used)\n") : nil }
        let result = await clean(home, [
            try fileFinding(used.parentPath, root: home.home + "/P"), try fileFinding(free, root: home.home + "/P"),
        ], runner: runner)
        #expect(result.report.items.map(\.outcome) == [.skipped(.inUse(process: "Xcode")), .deleted])
        #expect(home.exists(used) && !home.exists(free))
    }

    @Test func refusesWithoutKnowledgeOfOpenFiles() async throws {
        let home = try TestHome()
        let path = try home.file("P/a/build/x").parentPath
        let runner = FakeRunner { tool, _ in tool == "lsof" ? .failure("") : nil }
        let result = await clean(home, [try fileFinding(path, root: home.home + "/P")], runner: runner)
        #expect(result.report.items.first?.outcome == .skipped(.openFilesUnknown))
        #expect(home.exists(path))
    }

    @Test func stopsBetweenFindings() async throws {
        let home = try TestHome()
        let stop = StopSignal()
        let first = try home.file("P/a/build/x").parentPath
        let second = try home.file("P/b/build/x").parentPath
        stop.stop()
        let result = await clean(
            home, [try fileFinding(first, root: home.home + "/P"), try fileFinding(second, root: home.home + "/P")],
            stop: stop)
        #expect(result.report.items.map(\.outcome) == [.notProcessed, .notProcessed])
        #expect(home.exists(first) && home.exists(second))
    }

    @Test func gitRefusesAChangedWorktree() async throws {
        let home = try TestHome()
        let repository = home.home + "/P/app"
        try home.file("P/app/a.txt")
        try home.git("init", "-q", in: repository)
        try home.git("add", "-A", in: repository)
        try home.git("commit", "-qm", "one", in: repository)
        let path = repository + "/.claude/worktrees/w"
        try home.git("worktree", "add", "-q", "-b", "w", path, in: repository)
        let finding = makeFinding(
            kind: .claudeWorktree, risk: .review, location: path,
            removal: .tool(.removeWorktree(repository: repository, path: path)))

        let added = try home.file(path + "/new.txt")
        guard case .failed = await clean(home, [finding]).report.items.first?.outcome else {
            Issue.record("Git must refuse")
            return
        }
        #expect(home.exists(added))

        try FileManager.default.removeItem(atPath: added)
        #expect(await clean(home, [finding]).report.items.first?.outcome == .deleted)
        #expect(!home.exists(path))
        try home.git("rev-parse", "--verify", "refs/heads/w", in: repository)
    }

    @Test func doesNotDeleteARunningSimulator() async throws {
        let home = try TestHome()
        let runner = FakeRunner { tool, arguments in
            SimulatorDetectorTests.answers(tool, arguments) ?? (tool == "xcrun" ? .text("") : nil)
        }
        let running = makeFinding("a", kind: .simulator, removal: .tool(.deleteSimulator(udid: "A")))
        let stopped = makeFinding("b", kind: .simulator, removal: .tool(.deleteSimulator(udid: "B")))
        let runtime = makeFinding("r", kind: .simulatorRuntime, removal: .tool(.deleteRuntime(identifier: "R1")))
        let items = await clean(home, [running, stopped, runtime], runner: runner).report.items
        #expect(items.map(\.outcome.isSuccess) == [false, true, false])
        #expect(runner.calls.filter { $0.contains("delete") } == ["xcrun simctl delete B"])
    }

    @Test func removesDependentImagesAndTrimsLast() async throws {
        let home = try TestHome()
        let state = ImageStore(["aa", "bb"])
        let runner = FakeRunner { tool, arguments in
            guard tool == "podman" else { return nil }
            if arguments.first == "rmi" { return state.removeOne() }
            if arguments.first == "images" { return .text(state.list) }
            return .text("")
        }
        let trim = makeFinding("t", kind: .machineDisk, removal: .tool(.trimMachineDisk(machine: "m")))
        let images = makeFinding(
            "i", kind: .untaggedImages, removal: .tool(.removeImages(.podman, references: ["aa", "bb"])))
        let result = await clean(home, [trim, images], runner: runner, tools: PodmanTests.tools)
        #expect(result.report.items.map(\.id) == ["i", "t"])
        #expect(result.report.items.allSatisfy { $0.outcome == .deleted })
        #expect(!runner.calls.contains { $0.contains("--force") || $0.contains(" -f") })
        #expect(runner.calls.last == "podman machine ssh m sudo fstrim -a")
    }

    private final class ImageStore: Sendable {
        private let ids: Mutex<[String]>
        init(_ ids: [String]) { self.ids = Mutex(ids) }
        var list: String { ids.withLock { $0.map { "sha256:\($0)" }.joined(separator: "\n") } }
        func removeOne() -> CommandResult {
            ids.withLock { ids in
                ids.removeLast()
                return ids.isEmpty ? .text("") : .failure("image is used by another image")
            }
        }
    }

    @Test func writesHistory() async throws {
        let home = try TestHome()
        let path = try home.file("P/a/build/x").parentPath
        _ = await clean(home, [try fileFinding(path, root: home.home + "/P"), makeFinding(kind: .image)])
        let text = try String(contentsOfFile: home.environment().historyFile, encoding: .utf8)
        #expect(text.split(separator: "\n").count == 2)
        #expect(text.contains("deleted") && text.contains(path))
    }
}
