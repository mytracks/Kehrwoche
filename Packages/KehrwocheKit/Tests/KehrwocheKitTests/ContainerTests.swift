import Foundation
import Testing
@testable import KehrwocheKit

struct PodmanTests {
    static let tools = Tools(podman: "/opt/podman/bin/podman")
    static func answers(uri: String = "ssh://core@127.0.0.1:49578/x", running: Bool = true) -> FakeRunner.Answer {
        { tool, arguments in
            guard tool == "podman" else { return nil }
            switch arguments.prefix(3).joined(separator: " ") {
            case "system connection list": return .text(#"[{"Name":"m","URI":"\#(uri)","Default":true}]"#)
            case "machine list --format": return .text(#"[{"Name":"m","Running":\#(running)}]"#)
            case "images --format json": return .text("""
                [{"Id":"aa","Names":["localhost/dev:latest"],"Size":4180,"Created":1797965247,"Containers":0},
                 {"Id":"bb","Names":["docker.io/swift:6","docker.io/swift:latest"],"Size":4175,"Containers":0},
                 {"Id":"cc","Names":["docker.io/used:1"],"Size":100,"Containers":1},
                 {"Id":"dd","Size":5310,"Containers":0},{"Id":"ee","Names":null,"Size":5310,"Containers":0}]
                """)
            case "system df --format":
                return .text(#"[{"Type":"Images","RawReclaimable":6000},{"Type":"Containers","RawReclaimable":0}]"#)
            case "ps --all --size": return .text("""
                [{"Id":"c1","Names":["stopped"],"Image":"docker.io/used:1","State":"exited","Size":{"rwSize":12}},
                 {"Id":"c2","Names":["web"],"Image":"x","State":"running"}]
                """)
            case "volume ls --filter": return .text(#"[{"Name":"data"}]"#)
            case "system df --verbose": return .text("""
                Images space usage:

                REPOSITORY  TAG  SIZE

                Local Volumes space usage:

                VOLUME NAME               LINKS       SIZE
                data                      0           7.29GB
                """)
            default: return nil
            }
        }
    }

    @Test func listsUnusedData() async throws {
        let home = try TestHome()
        let output = await PodmanDetector().detect(home.context(FakeRunner(Self.answers()), tools: Self.tools))
        #expect(output.issues.isEmpty)
        let findings = output.findings
        #expect(findings.titled("localhost/dev:latest")?.reasons.contains(.builtLocally) == true)
        #expect(findings.first { $0.kind == .untaggedImages }?.risk == .safe)
        #expect(findings.first { $0.kind == .untaggedImages }?.reasons.first == .imageCount(2))
        #expect(!findings.contains { $0.title.contains("used:1") && $0.kind == .image })
        #expect(findings.filter { $0.kind == .container }.map(\.title) == ["stopped"])
        #expect(findings.titled("data")?.risk == .caution)
        #expect(findings.titled("data")?.size == .exact(7_290_000_000))
        #expect(SizeTotal(findings.filter { $0.kind == .image || $0.kind == .untaggedImages }).bytes == 6000)
        // An image with two names cannot be removed by its identifier.
        #expect(findings.first { $0.id == "podman:image:bb" }?.removal
            == .tool(.removeImages(.podman, references: ["docker.io/swift:6", "docker.io/swift:latest"])))
    }

    @Test func leavesRemoteAndStoppedEnginesAlone() async throws {
        let home = try TestHome()
        let remote = FakeRunner(Self.answers(uri: "ssh://core@server.example.com/x"))
        #expect(await PodmanDetector().detect(home.context(remote, tools: Self.tools)).issues
            == [ScanIssue(.podman, .remoteEngine)])
        #expect(remote.calls.count == 1)
        let stopped = FakeRunner(Self.answers(running: false))
        let output = await PodmanDetector().detect(home.context(stopped, tools: Self.tools))
        #expect(output.issues == [ScanIssue(.podman, .notRunning)] && output.findings.isEmpty)
        #expect(!stopped.calls.contains { $0.contains("start") })
    }

    @Test func offersUnusedSpaceOfTheMachineDisk() async throws {
        let home = try TestHome()
        let disk = try home.file(".local/share/containers/podman/machine/libkrun/m-arm64.raw", bytes: 1_200_000_000)
        defer { try? FileManager.default.removeItem(atPath: disk) }
        let runner = FakeRunner { tool, arguments in
            if arguments.contains("lsblk") { return .text("2199023255040\n") }
            if arguments.contains("df") && arguments.contains("ssh") { return .text("      Used\n100000000\n") }
            return Self.answers()(tool, arguments)
        }
        let findings = await PodmanDetector().detect(home.context(runner, tools: Self.tools)).findings
        let finding = try #require(findings.first { $0.kind == .machineDisk })
        #expect(finding.size.bytes >= 1_100_000_000 && finding.size.isUpperBound)
    }

    @Test func missingEngineIsNoIssue() async throws {
        let home = try TestHome()
        #expect(await PodmanDetector().detect(home.context()).issues.isEmpty)
        #expect(await DockerDetector().detect(home.context()).issues.isEmpty)
    }
}

struct DockerTests {
    static let tools = Tools(docker: "/usr/local/bin/docker")

    private static func runner(host: String = "unix:///Users/me/.docker/run/docker.sock", isRunning: Bool = true) -> FakeRunner {
        FakeRunner { tool, arguments in
            guard tool == "docker" else { return nil }
            switch arguments.prefix(3).joined(separator: " ") {
            case "context inspect --format": return .text(host + "\n")
            case "info --format {{.ServerVersion}}": return isRunning ? .text("28.0") : .failure("Cannot connect")
            case "system df --verbose": return .text("""
                {"Images":[
                {"ID":"sha256:a1","Repository":"swift","Tag":"6","Digest":"sha256:f","Size":"4.18GB","CreatedAt":"2026-12-22 18:47:27 +0100 CET","Containers":"0"},
                {"ID":"sha256:b2","Repository":"<none>","Tag":"<none>","Digest":"<none>","Size":"1GB","Containers":"0"},
                {"ID":"sha256:c3","Repository":"db","Tag":"1","Size":"1GB","Containers":"1"},
                {"ID":"sha256:d4","Repository":"odd","Tag":"1","Size":"1GB","Containers":"N/A"}],
                "Containers":[{"ID":"c1","Names":"old","Image":"db:1","State":"exited","Size":"12kB (virtual 1GB)"},
                {"ID":"c2","Names":"up","Image":"db:1","State":"running","Size":"0B"}],
                "Volumes":[{"Name":"free","Links":"0","Size":"2GB"},{"Name":"used","Links":"1","Size":"2GB"}],"BuildCache":[]}
                """)
            case "system df --format": return .text("""
                {"Type":"Images","Reclaimable":"4.5GB (80%)"}
                {"Type":"Build Cache","Reclaimable":"3GB"}
                """)
            default: return nil
            }
        }
    }

    @Test func listsUnusedData() async throws {
        let home = try TestHome()
        let output = await DockerDetector().detect(home.context(Self.runner(), tools: Self.tools))
        #expect(output.issues.isEmpty)
        #expect(Set(output.findings.map(\.id)) == [
            "docker:image:sha256:a1", "docker:untagged", "docker:container:c1", "docker:volume:free", "docker:buildcache",
        ])
        #expect(output.findings.first { $0.kind == .container }?.size == .exact(12_000))
        #expect(output.findings.first { $0.kind == .image }?.lastUsed != nil)
    }

    @Test func leavesRemoteAndStoppedEnginesAlone() async throws {
        let home = try TestHome()
        #expect(await DockerDetector().detect(home.context(Self.runner(host: "ssh://server"), tools: Self.tools)).issues
            == [ScanIssue(.docker, .remoteEngine)])
        #expect(await DockerDetector().detect(home.context(Self.runner(isRunning: false), tools: Self.tools)).issues
            == [ScanIssue(.docker, .notRunning)])
    }
}
