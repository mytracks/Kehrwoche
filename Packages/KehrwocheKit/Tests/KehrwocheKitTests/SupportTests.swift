import Foundation
import Testing
@testable import KehrwocheKit

struct CommandRunnerTests {
    let runner = LiveCommandRunner()

    @Test func returnsOutputErrorAndStatus() async throws {
        let result = try await runner.run("/bin/sh", ["-c", "echo out; echo err >&2; exit 3"], timeout: 10)
        #expect(result.text == "out\n")
        #expect(result.errorText == "err")
        #expect(result.status == 3)
    }

    @Test func handlesOutputLargerThanAPipe() async throws {
        let result = try await runner.run("/usr/bin/head", ["-c", "5000000", "/dev/zero"], timeout: 20)
        #expect(result.output.count == 5_000_000)
    }

    @Test func stopsAfterTheTimeLimit() async throws {
        let start = Date()
        await #expect(throws: CommandError.timedOut) {
            try await runner.run("/bin/sleep", ["30"], timeout: 0.3)
        }
        #expect(Date().timeIntervalSince(start) < 10)
    }

    @Test func canBeCancelled() async throws {
        let task = Task { try await runner.run("/bin/sleep", ["30"], timeout: 60) }
        try await Task.sleep(for: .milliseconds(200))
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func reportsMissingTools() async {
        await #expect(throws: CommandError.self) { try await runner.run("/nonexistent/tool", [], timeout: 5) }
    }
}

struct DirectorySizerTests {
    @Test func countsOccupiedSpaceAndHardLinksOnce() async throws {
        let home = try TestHome()
        let folder = try home.folder("data")
        let original = try home.file("data/a", bytes: 1_000_000)
        let single = try await DirectorySizer.measure([folder]).bytes
        #expect(single >= 1_000_000 && single < 1_100_000)
        try FileManager.default.linkItem(atPath: original, toPath: folder + "/b")
        #expect(try await DirectorySizer.measure([folder]).bytes == single)
    }

    @Test func sparseFilesCountOnlyWhatTheyOccupy() async throws {
        let home = try TestHome()
        let path = try home.file("sparse", bytes: 10)
        let handle = try FileHandle(forWritingTo: URL(filePath: path))
        try handle.truncate(atOffset: 1_000_000_000)
        try handle.close()
        #expect(try await DirectorySizer.measure([path]).bytes < 50_000_000)
    }

    @Test func doesNotFollowLinks() async throws {
        let home = try TestHome()
        try home.file("outside/big", bytes: 2_000_000)
        let folder = try home.folder("data")
        try FileManager.default.createSymbolicLink(
            atPath: folder + "/link", withDestinationPath: home.home + "/outside")
        #expect(try await DirectorySizer.measure([folder]).bytes < 100_000)
    }

    @Test func reportsNewestModification() async throws {
        let home = try TestHome()
        try home.file("data/new", daysAgo: 5)
        try home.file("data/old", daysAgo: 50)
        let date = try #require(try await DirectorySizer.measure([home.home + "/data"]).newestModification)
        #expect(abs(date.timeIntervalSince(TestHome.now) + 5 * 86_400) < 5)
    }

    @Test func stopsWhenCancelled() throws {
        let home = try TestHome()
        try home.file("data/a")
        #expect(DirectorySizer.measure(home.home, isCancelled: { true }) == nil)
    }
}

struct OpenFilesTests {
    let files = OpenFiles.parse("""
        p100
        cXcode
        fcwd
        n/Users/me/Projects/App
        f5
        n/private/tmp/session/log.txt
        p200
        cmdworker_shared
        n/Users/me/indexed/file
        p300
        cKehrwoche
        n/Users/me/own/file
        """, ownProcess: 300)

    @Test func findsFilesInsideFolders() {
        #expect(files.process(using: "/private/tmp/session") == "Xcode")
        #expect(files.process(using: "/Users/me/Projects/App") == "Xcode")
        #expect(files.process(using: "/private/tmp/sess") == nil)
        #expect(files.process(using: "/private/tmp/session/other") == nil)
    }

    @Test func ignoresIndexingAndTheAppItself() {
        #expect(files.process(using: "/Users/me/indexed") == nil)
        #expect(files.process(using: "/Users/me/own") == nil)
    }
}

struct VolumesTests {
    private func volume(_ path: String, _ device: String, _ fileSystem: String = "apfs", free: Int64 = 36) -> MountedVolume {
        MountedVolume(
            path: path, name: path, device: device, fileSystem: fileSystem, capacity: 460, available: free,
            isInternal: true)
    }

    @Test func groupsVolumesOfOneContainer() {
        let disks = Volumes.group([
            volume("/Volumes/Dev", "/dev/disk3s7"), volume("/", "/dev/disk3s9s1"),
            volume("/Volumes/Photos", "/dev/disk14s1", free: 100),
        ])
        #expect(disks.map(\.names) == [["/", "/Volumes/Dev"], ["/Volumes/Photos"]])
        #expect(disks[0].available == 36 && disks[0].capacity == 460)
    }

    @Test func partitionsOfOtherFileSystemsStaySeparate() {
        let disks = Volumes.group([
            volume("/Volumes/A", "/dev/disk4s1", "hfs"), volume("/Volumes/B", "/dev/disk4s2", "hfs"),
        ])
        #expect(disks.count == 2)
    }
}
