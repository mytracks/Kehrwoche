import Foundation
import Synchronization
@testable import KehrwocheKit

/// A synthetic home in a temporary folder. Nothing outside of it is touched.
final class TestHome: Sendable {
    let base: String
    let home: String
    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    init() throws {
        let folder = NSTemporaryDirectory() + "kehrwoche-tests-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: folder + "/home", withIntermediateDirectories: true)
        base = Files.resolved(folder)!
        home = base + "/home"
        for name in ["tmp", "usertmp", "Volumes", "home/Library/Caches", "home/Library/Developer/Xcode/DerivedData"] {
            try FileManager.default.createDirectory(atPath: "\(base)/\(name)", withIntermediateDirectories: true)
        }
    }

    deinit { try? FileManager.default.removeItem(atPath: base) }

    @discardableResult
    func file(_ path: String, bytes: Int = 10, daysAgo: Double = 100) throws -> String {
        let full = path.hasPrefix("/") ? path : "\(home)/\(path)"
        try FileManager.default.createDirectory(atPath: full.parentPath, withIntermediateDirectories: true)
        try Data(repeating: 1, count: bytes).write(to: URL(filePath: full))
        let date = Self.now.addingTimeInterval(-daysAgo * 86_400)
        // Folders above keep a date as well, since the newest one in the tree counts.
        var current = full
        while current != base {
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: current)
            current = current.parentPath
        }
        return full
    }

    @discardableResult
    func folder(_ path: String) throws -> String {
        let full = "\(home)/\(path)"
        try FileManager.default.createDirectory(atPath: full, withIntermediateDirectories: true)
        return full
    }

    func plist(_ path: String, _ content: [String: Any]) throws {
        let full = try file(path)
        try PropertyListSerialization.data(fromPropertyList: content, format: .xml, options: 0)
            .write(to: URL(filePath: full))
    }

    func environment(_ runner: FakeRunner = FakeRunner(), tools: Tools = Tools()) -> ScanEnvironment {
        ScanEnvironment(
            home: home, sharedTemporaryFolder: "\(base)/tmp", userTemporaryFolder: "\(base)/usertmp",
            volumesFolder: "\(base)/Volumes", tools: tools, runner: runner, now: { Self.now })
    }

    func context(_ runner: FakeRunner = FakeRunner(), tools: Tools = Tools(), roots: [String]? = nil) -> ScanContext {
        var settings = ScanSettings()
        settings.minimumSize = 0
        settings.searchRoots = roots
        return ScanContext(environment: environment(runner, tools: tools), settings: settings)
    }

    func git(_ arguments: String..., in folder: String) throws {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/git")
        process.arguments = ["-C", folder, "-c", "user.name=Test", "-c", "user.email=test@example.com",
                             "-c", "commit.gpgsign=false", "-c", "init.defaultBranch=main"] + arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        if process.terminationStatus != 0 { throw CommandFailure(status: process.terminationStatus, message: "git \(arguments)") }
    }

    func exists(_ path: String) -> Bool { Files.exists(path) }
}

/// Answers with recorded output, records every call, and passes only `git` on to the real tool.
final class FakeRunner: CommandRunning {
    typealias Answer = @Sendable (_ tool: String, _ arguments: [String]) -> CommandResult?
    private let answer: Answer
    private let recorded = Mutex<[String]>([])
    var calls: [String] { recorded.withLock { $0 } }

    static let noOpenFiles = CommandResult(status: 0, output: Data("p1\nclaunchd\nn/dev/null\n".utf8))

    init(_ answer: @escaping Answer = { _, _ in nil }) { self.answer = answer }

    func run(_ executable: String, _ arguments: [String], timeout: TimeInterval) async throws -> CommandResult {
        let tool = executable.lastComponent
        recorded.withLock { $0.append(([tool] + arguments).joined(separator: " ")) }
        if let result = answer(tool, arguments) { return result }
        switch tool {
        case "git": return try await LiveCommandRunner().run(executable, arguments, timeout: timeout)
        case "xcode-select": return .text("/Applications/Xcode.app")
        case "lsof": return Self.noOpenFiles
        default: return CommandResult(status: 1, output: Data(), errorText: "no answer for \(tool) \(arguments)")
        }
    }
}

extension CommandResult {
    static func text(_ text: String) -> CommandResult { CommandResult(status: 0, output: Data(text.utf8)) }
    static func failure(_ message: String) -> CommandResult {
        CommandResult(status: 1, output: Data(), errorText: message)
    }
}

extension [Finding] {
    func titled(_ title: String) -> Finding? { first { $0.title == title } }
}

func makeFinding(
    _ id: String = "x", kind: FindingKind = .derivedData, risk: Risk = .safe, blocker: Blocker? = nil,
    daysAgo: Double? = 100, size: SizeEstimate = .exact(100), location: String = "engine",
    removal: Removal = .tool(.deleteSimulator(udid: "x"))
) -> Finding {
    Finding(
        id: id, kind: kind, title: id, location: location, risk: risk, reasons: [], blocker: blocker,
        lastUsed: daysAgo.map { TestHome.now.addingTimeInterval(-$0 * 86_400) }, size: size, removal: removal)
}
