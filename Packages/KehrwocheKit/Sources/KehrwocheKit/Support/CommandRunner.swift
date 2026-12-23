import Foundation
import Synchronization

public struct CommandResult: Sendable {
    public let status: Int32
    public let output: Data
    public let errorText: String

    public init(status: Int32, output: Data, errorText: String = "") {
        self.status = status
        self.output = output
        self.errorText = errorText
    }

    var text: String { String(decoding: output, as: UTF8.self) }
    var succeeded: Bool { status == 0 }
}

public enum CommandError: Error, Equatable {
    case notStarted(String)
    case timedOut
}

public protocol CommandRunning: Sendable {
    func run(_ executable: String, _ arguments: [String], timeout: TimeInterval) async throws -> CommandResult
}

extension CommandRunning {
    /// Runs a command and returns its output, or throws `CommandFailure` for any exit status but 0.
    func output(_ executable: String, _ arguments: [String], timeout: TimeInterval = 60) async throws -> Data {
        let result = try await run(executable, arguments, timeout: timeout)
        guard result.succeeded else { throw CommandFailure(status: result.status, message: result.errorText) }
        return result.output
    }
}

struct CommandFailure: Error {
    let status: Int32
    let message: String
}

func describe(_ error: any Error) -> String {
    switch error {
    case let failure as CommandFailure:
        failure.message.isEmpty ? "exit status \(failure.status)" : failure.message
    case CommandError.timedOut: "timeout"
    case CommandError.notStarted(let message): message
    default: error.localizedDescription
    }
}

/// Starts processes with an argument array and a small fixed environment, never through a shell.
public struct LiveCommandRunner: CommandRunning {
    private let environment: [String: String]

    public init() {
        let current = ProcessInfo.processInfo.environment
        var environment = [
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin:/opt/podman/bin",
            "LC_ALL": "en_US.UTF-8",
            "GIT_OPTIONAL_LOCKS": "0",
            "GIT_TERMINAL_PROMPT": "0",
        ]
        for key in ["HOME", "USER", "LOGNAME", "TMPDIR", "DEVELOPER_DIR"] {
            environment[key] = current[key]
        }
        self.environment = environment
    }

    public func run(
        _ executable: String, _ arguments: [String], timeout: TimeInterval
    ) async throws -> CommandResult {
        let execution = Execution()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                execution.start(
                    executable, arguments, environment: environment, timeout: timeout, continuation: continuation)
            }
        } onCancel: {
            execution.abort(with: CancellationError())
        }
    }
}

private final class Execution: Sendable {
    private struct State {
        var process: Process?
        var continuation: CheckedContinuation<CommandResult, any Error>?
        var output: Data?
        var error: Data?
        var status: Int32?
        var isAborted = false
    }

    private let state = Mutex(State())

    func start(
        _ executable: String, _ arguments: [String], environment: [String: String], timeout: TimeInterval,
        continuation: CheckedContinuation<CommandResult, any Error>
    ) {
        let process = Process()
        process.executableURL = URL(filePath: executable)
        process.arguments = arguments
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = errorPipe
        process.terminationHandler = { [self] process in
            let status = process.terminationStatus
            update { $0.status = status }
        }

        let failure: (any Error)? = state.withLock { state in
            if state.isAborted { return CancellationError() }
            do {
                try process.run()
            } catch {
                return CommandError.notStarted(error.localizedDescription)
            }
            state.process = process
            state.continuation = continuation
            return nil
        }
        if let failure {
            continuation.resume(throwing: failure)
            return
        }

        read(outputPipe.fileHandleForReading) { $0.output = $1 }
        read(errorPipe.fileHandleForReading) { $0.error = $1 }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { [weak self] in
            self?.abort(with: CommandError.timedOut)
        }
    }

    /// Both pipes are drained in parallel, so that a command with much output does not block.
    private func read(_ handle: FileHandle, store: @escaping @Sendable (inout State, Data) -> Void) {
        DispatchQueue.global().async { [self] in
            let data = (try? handle.readToEnd()) ?? Data()
            update { store(&$0, data) }
        }
    }

    private func update(_ change: (inout State) -> Void) {
        let finished = state.withLock { state -> (CheckedContinuation<CommandResult, any Error>, CommandResult)? in
            change(&state)
            guard let status = state.status, let output = state.output, let error = state.error,
                  let continuation = state.continuation
            else { return nil }
            state.continuation = nil
            state.process = nil
            let text = String(decoding: error, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            return (continuation, CommandResult(status: status, output: output, errorText: text))
        }
        if let finished { finished.0.resume(returning: finished.1) }
    }

    func abort(with error: any Error) {
        let continuation = state.withLock { state in
            state.isAborted = true
            defer { state.continuation = nil }
            if state.continuation != nil, let process = state.process, process.isRunning {
                process.terminate()
            }
            return state.continuation
        }
        continuation?.resume(throwing: error)
    }
}
