import Foundation

/// Locations of external tools. Apps started from the Finder have no shell `PATH`.
public struct Tools: Sendable {
    public var xcodeSelect = "/usr/bin/xcode-select"
    public var xcrun = "/usr/bin/xcrun"
    public var git = "/usr/bin/git"
    public var lsof = "/usr/sbin/lsof"
    public var podman: String?
    public var docker: String?

    public init(podman: String? = nil, docker: String? = nil) {
        self.podman = podman
        self.docker = docker
    }

    public static func locate(home: String) -> Tools {
        func find(_ name: String, in folders: [String]) -> String? {
            folders.map { "\($0)/\(name)" }.first { FileManager.default.isExecutableFile(atPath: $0) }
        }
        let common = ["/opt/homebrew/bin", "/usr/local/bin"]
        let podman = find("podman", in: ["/opt/podman/bin"] + common)
        var docker = find(
            "docker",
            in: common + [
                "\(home)/.orbstack/bin", "\(home)/.docker/bin", "\(home)/.rd/bin",
                "/Applications/Docker.app/Contents/Resources/bin",
            ])
        // Podman can install itself under the name of Docker; its data would be listed twice.
        if let path = docker, Files.resolved(path)?.lowercased().contains("podman") == true { docker = nil }
        return Tools(podman: podman, docker: docker)
    }

    func path(of engine: ContainerEngine) -> String? {
        engine == .podman ? podman : docker
    }
}

/// Everything about the Mac that a scan depends on. Tests replace it with a synthetic one.
public struct ScanEnvironment: Sendable {
    public var home: String
    public var userID: uid_t
    /// `/private/tmp`, shared by all users.
    public var sharedTemporaryFolder: String
    /// The temporary folder of the user below `/private/var/folders`.
    public var userTemporaryFolder: String?
    public var derivedDataFolder: String
    public var archivesFolder: String
    public var volumesFolder: String
    public var tools: Tools
    public var runner: any CommandRunning
    public var now: @Sendable () -> Date

    public init(
        home: String, userID: uid_t = getuid(), sharedTemporaryFolder: String, userTemporaryFolder: String?,
        derivedDataFolder: String? = nil, archivesFolder: String? = nil, volumesFolder: String = "/Volumes",
        tools: Tools, runner: any CommandRunning, now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.home = home
        self.userID = userID
        self.sharedTemporaryFolder = sharedTemporaryFolder
        self.userTemporaryFolder = userTemporaryFolder
        self.derivedDataFolder = derivedDataFolder ?? "\(home)/Library/Developer/Xcode/DerivedData"
        self.archivesFolder = archivesFolder ?? "\(home)/Library/Developer/Xcode/Archives"
        self.volumesFolder = volumesFolder
        self.tools = tools
        self.runner = runner
        self.now = now
    }

    public static func live() -> ScanEnvironment {
        let home = Files.resolved(NSHomeDirectory()) ?? NSHomeDirectory()
        func xcodeLocation(_ key: String) -> String? {
            // Relative values mean "next to the project"; the search in project folders covers these.
            guard let value = CFPreferencesCopyAppValue(key as CFString, "com.apple.dt.Xcode" as CFString) as? String,
                  value.hasPrefix("/")
            else { return nil }
            return value
        }
        return ScanEnvironment(
            home: home,
            sharedTemporaryFolder: "/private/tmp",
            userTemporaryFolder: Files.resolved(NSTemporaryDirectory()),
            derivedDataFolder: xcodeLocation("IDECustomDerivedDataLocation"),
            archivesFolder: xcodeLocation("IDECustomDistributionArchivesLocation"),
            tools: .locate(home: home),
            runner: LiveCommandRunner())
    }

    public var historyFile: String { "\(home)/Library/Application Support/Kehrwoche/history.log" }

    /// `xcrun` and `git` open an installation dialog if no developer tools are installed.
    func hasDeveloperTools() async -> Bool {
        let result = try? await runner.run(tools.xcodeSelect, ["-p"], timeout: 10)
        return result?.succeeded ?? false
    }
}
