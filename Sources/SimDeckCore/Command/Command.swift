import Foundation

/// One command line to run: an executable and its arguments.
/// Arguments are passed straight to the process, never through a shell.
public struct Command: Sendable, Equatable, CustomStringConvertible {
    public var executable: URL
    public var arguments: [String]
    /// Bytes written to the process's standard input, such as text for `simctl pbcopy`.
    public var input: Data?

    public init(executable: URL, arguments: [String], input: Data? = nil) {
        self.executable = executable
        self.arguments = arguments
        self.input = input
    }

    public var description: String {
        ([executable.lastPathComponent] + arguments).joined(separator: " ")
    }
}

/// What a finished command produced.
public struct CommandResult: Sendable, Equatable {
    public var exitCode: Int32
    public var stdout: Data
    public var stderr: Data

    public init(exitCode: Int32 = 0, stdout: Data = Data(), stderr: Data = Data()) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }

    public init(exitCode: Int32 = 0, stdout: String, stderr: String = "") {
        self.init(exitCode: exitCode, stdout: Data(stdout.utf8), stderr: Data(stderr.utf8))
    }

    public var succeeded: Bool { exitCode == 0 }
    public var stdoutText: String { String(decoding: stdout, as: UTF8.self) }
    public var stderrText: String { String(decoding: stderr, as: UTF8.self) }
}

/// A command that keeps running until it is stopped, such as a screen recording.
public protocol RunningCommand: AnyObject, Sendable {
    /// Sends SIGINT, the same as pressing Ctrl+C, so tools can finish writing files.
    func interrupt()
    /// Waits for the process to exit and returns everything it printed.
    func wait() async -> CommandResult
}

/// Runs command line tools. The app uses `ProcessCommandRunner`; tests use a fake.
public protocol CommandRunner: Sendable {
    func run(_ command: Command) async throws -> CommandResult
    func launch(_ command: Command) throws -> any RunningCommand
}

extension CommandRunner {
    /// Runs the command and throws `CommandError.failed` when it exits with a non-zero code.
    @discardableResult
    public func runChecked(_ command: Command) async throws -> CommandResult {
        let result = try await run(command)
        guard result.succeeded else {
            throw CommandError.failed(
                command: command.description,
                exitCode: result.exitCode,
                message: CommandError.bestMessage(stderr: result.stderrText, stdout: result.stdoutText)
            )
        }
        return result
    }
}
