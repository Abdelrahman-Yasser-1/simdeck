import Foundation

/// Runs real processes with `Foundation.Process`.
public struct ProcessCommandRunner: CommandRunner {
    public init() {}

    public func run(_ command: Command) async throws -> CommandResult {
        let running = try ProcessRunningCommand(command)
        return await running.wait()
    }

    public func launch(_ command: Command) throws -> any RunningCommand {
        try ProcessRunningCommand(command)
    }
}

final class ProcessRunningCommand: RunningCommand, @unchecked Sendable {
    private let process = Process()
    private let lock = NSLock()
    private let readers = DispatchGroup()
    private var stdoutData = Data()
    private var stderrData = Data()
    private var result: CommandResult?
    private var waiters: [CheckedContinuation<CommandResult, Never>] = []

    init(_ command: Command) throws {
        process.executableURL = command.executable
        process.arguments = command.arguments
        let inputPipe = command.input.map { _ in Pipe() }
        if let inputPipe {
            process.standardInput = inputPipe
        } else {
            process.standardInput = FileHandle.nullDevice
        }
        let out = Pipe()
        let err = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.terminationHandler = { [weak self] finished in
            self?.finish(exitCode: finished.terminationStatus)
        }
        // Read both pipes on their own threads so a chatty tool never blocks on a full pipe.
        pump(out.fileHandleForReading, isStdout: true)
        pump(err.fileHandleForReading, isStdout: false)
        do {
            try process.run()
        } catch {
            try? out.fileHandleForWriting.close()
            try? err.fileHandleForWriting.close()
            throw CommandError.launchFailed(command: command.description, reason: error.localizedDescription)
        }
        // Close our copies of the write ends so readers see end-of-file when the child exits.
        try? out.fileHandleForWriting.close()
        try? err.fileHandleForWriting.close()
        if let inputPipe, let input = command.input {
            try? inputPipe.fileHandleForReading.close()
            DispatchQueue.global(qos: .userInitiated).async {
                try? inputPipe.fileHandleForWriting.write(contentsOf: input)
                try? inputPipe.fileHandleForWriting.close()
            }
        }
    }

    private func pump(_ handle: FileHandle, isStdout: Bool) {
        readers.enter()
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            while true {
                let chunk = handle.availableData
                if chunk.isEmpty { break }
                lock.withLock {
                    if isStdout { stdoutData.append(chunk) } else { stderrData.append(chunk) }
                }
            }
            readers.leave()
        }
    }

    private func finish(exitCode: Int32) {
        // A background helper (such as the adb server) can keep the pipes open,
        // so don't wait forever for end-of-file once the process itself has exited.
        _ = readers.wait(timeout: .now() + 2)
        let waiting: [CheckedContinuation<CommandResult, Never>]
        let finalResult: CommandResult
        lock.lock()
        finalResult = CommandResult(exitCode: exitCode, stdout: stdoutData, stderr: stderrData)
        result = finalResult
        waiting = waiters
        waiters = []
        lock.unlock()
        waiting.forEach { $0.resume(returning: finalResult) }
    }

    func interrupt() {
        if process.isRunning { process.interrupt() }
    }

    func wait() async -> CommandResult {
        await withCheckedContinuation { continuation in
            lock.lock()
            if let result {
                lock.unlock()
                continuation.resume(returning: result)
            } else {
                waiters.append(continuation)
                lock.unlock()
            }
        }
    }
}
