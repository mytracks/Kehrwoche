import Foundation

/// Which processes of the user have files open, looked up by folder.
struct OpenFiles: Sendable {
    /// Every open file and all folders above it, with the name of one process.
    private let processes: [String: String]

    /// Processes that touch files only briefly to index them.
    private static let ignoredProcesses: Set<String> = ["mdworker", "mdworker_shared", "mds", "mds_stores"]

    init(processes: [String: String] = [:]) {
        self.processes = processes
    }

    static func current(_ environment: ScanEnvironment) async throws -> OpenFiles {
        let result = try await environment.runner.run(
            environment.tools.lsof, ["-nP", "+c", "0", "-u", String(environment.userID), "-Fpcn"], timeout: 30)
        // lsof reports 1 if single files could not be examined; the output is still complete enough.
        guard !result.output.isEmpty else {
            throw CommandFailure(status: result.status, message: result.errorText)
        }
        return parse(result.text, ownProcess: ProcessInfo.processInfo.processIdentifier)
    }

    static func parse(_ text: String, ownProcess: Int32) -> OpenFiles {
        var processes: [String: String] = [:]
        var name = ""
        var isIgnored = false
        for line in text.split(separator: "\n") {
            let value = line.dropFirst()
            switch line.first {
            case "p": isIgnored = Int32(value) == ownProcess
            case "c":
                name = String(value)
                if ignoredProcesses.contains(name) { isIgnored = true }
            case "n" where !isIgnored && value.first == "/":
                var path = String(value)
                while path != "/", processes[path] == nil {
                    processes[path] = name
                    path = path.parentPath
                }
            default: break
            }
        }
        return OpenFiles(processes: processes)
    }

    /// The name of a process that uses the file or something inside the folder.
    func process(using path: String) -> String? { processes[path] }
}
