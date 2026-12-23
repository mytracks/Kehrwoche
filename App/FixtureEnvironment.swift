#if DEBUG
import Foundation
import KehrwocheKit

/// Lets a debug build work on a synthetic home created by `scripts/make-fixture.sh`.
enum FixtureEnvironment {
    static func make(folder: String) -> ScanEnvironment {
        let base = URL(filePath: folder).resolvingSymlinksInPath().path(percentEncoded: false)
        let root = base.hasPrefix("/tmp/") || base.hasPrefix("/var/") ? "/private" + base : base
        let clean = root.hasSuffix("/") ? String(root.dropLast()) : root
        return ScanEnvironment(
            home: "\(clean)/home", sharedTemporaryFolder: "\(clean)/tmp", userTemporaryFolder: "\(clean)/usertmp",
            volumesFolder: "\(clean)/Volumes", tools: Tools(podman: "/fixture/podman"),
            runner: FixtureRunner(folder: "\(clean)/commands"))
    }

    /// Uses the Trash of the synthetic home instead of the real one.
    static func cleanupEngine(_ environment: ScanEnvironment) -> CleanupEngine {
        let trash = "\(environment.home)/.Trash"
        return CleanupEngine(environment: environment) { path in
            let name = URL(filePath: path).lastPathComponent
            try FileManager.default.moveItem(atPath: path, toPath: "\(trash)/\(name)")
        }
    }

    static func emptyDefaults() -> UserDefaults {
        let name = "info.stichling.kehrwoche.fixture"
        let defaults = UserDefaults(suiteName: name) ?? .standard
        defaults.removePersistentDomain(forName: name)
        return defaults
    }
}

/// Runs `git` and `lsof` for real. Everything else is answered from files or only logged.
private struct FixtureRunner: CommandRunning {
    let folder: String

    func run(_ executable: String, _ arguments: [String], timeout: TimeInterval) async throws -> CommandResult {
        let tool = URL(filePath: executable).lastPathComponent
        if ["git", "lsof", "xcode-select"].contains(tool) {
            return try await LiveCommandRunner().run(executable, arguments, timeout: timeout)
        }
        let name = ([tool] + arguments).joined(separator: "_").replacing("/", with: ".")
        if let data = FileManager.default.contents(atPath: "\(folder)/\(name)") {
            return CommandResult(status: 0, output: data)
        }
        try await Task.sleep(for: .milliseconds(700))
        let log = URL(filePath: "\(folder)/log.txt")
        let previous = (try? Data(contentsOf: log)) ?? Data()
        try? (previous + Data("\(name)\n".utf8)).write(to: log)
        return CommandResult(status: 0, output: Data())
    }
}
#endif
