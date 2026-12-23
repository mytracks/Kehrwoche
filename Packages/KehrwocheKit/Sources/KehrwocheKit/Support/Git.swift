import Foundation

/// Read-only questions to Git.
struct Git: Sendable {
    /// A repository can configure a program as file system monitor, which Git would execute.
    static let safeArguments = ["-c", "core.fsmonitor=false"]

    let environment: ScanEnvironment

    /// Every caller must treat an error as "do not touch".
    func run(_ arguments: [String], in folder: String) async throws -> CommandResult {
        try await environment.runner.run(
            environment.tools.git, Self.safeArguments + ["-C", folder] + arguments, timeout: 60)
    }

    func output(_ arguments: [String], in folder: String) async throws -> String {
        let result = try await run(arguments, in: folder)
        guard result.succeeded else { throw CommandFailure(status: result.status, message: result.errorText) }
        return result.text
    }

    /// The folder that contains `.git`, looking upwards from `path`.
    static func repository(containing path: String) -> String? {
        var folder = path
        while folder != "/" && !folder.isEmpty {
            if Files.exists(folder.appending(component: ".git")) { return folder }
            folder = folder.parentPath
        }
        return nil
    }
}

extension Sequence where Element: Sendable {
    /// Transforms the elements concurrently with a limit and keeps their order.
    func concurrentMap<T: Sendable>(
        limit: Int = 8, _ transform: @escaping @Sendable (Element) async -> T
    ) async -> [T] {
        await withTaskGroup(of: (Int, T).self) { group in
            var results: [Int: T] = [:]
            for (index, element) in enumerated() {
                if index >= limit, let (finished, value) = await group.next() { results[finished] = value }
                group.addTask { (index, await transform(element)) }
            }
            for await (finished, value) in group { results[finished] = value }
            return results.sorted { $0.key < $1.key }.map(\.value)
        }
    }
}
