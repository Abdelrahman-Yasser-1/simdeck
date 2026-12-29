import Foundation
@testable import SimDeckCore

/// Replays scripted command output, so device commands are testable without a simulator.
final class FakeCommandRunner: CommandRunner, @unchecked Sendable {
    private struct Stub {
        let matches: @Sendable ([String]) -> Bool
        let result: CommandResult
    }

    private let lock = NSLock()
    private var stubs: [Stub] = []
    private var recorded: [Command] = []
    private var launchedCommands: [FakeRunningCommand] = []

    /// Every command run or launched, in order.
    var calls: [Command] { lock.withLock { recorded } }
    /// Just the argument lists, which is what most tests check.
    var argumentLists: [[String]] { calls.map(\.arguments) }
    var launched: [FakeRunningCommand] { lock.withLock { launchedCommands } }

    /// Answers a command whose arguments are exactly `arguments`.
    func stub(_ arguments: [String], _ result: CommandResult) {
        stub(where: { $0 == arguments }, result)
    }

    func stub(where matches: @escaping @Sendable ([String]) -> Bool, _ result: CommandResult) {
        lock.withLock { stubs.append(Stub(matches: matches, result: result)) }
    }

    func run(_ command: Command) async throws -> CommandResult {
        result(for: command)
    }

    func launch(_ command: Command) throws -> any RunningCommand {
        let running = FakeRunningCommand(command: command, result: result(for: command))
        lock.withLock { launchedCommands.append(running) }
        return running
    }

    private func result(for command: Command) -> CommandResult {
        lock.withLock {
            recorded.append(command)
            // Later stubs win, so a test can override a default.
            if let stub = stubs.last(where: { $0.matches(command.arguments) }) { return stub.result }
            return CommandResult(exitCode: 127, stdout: "", stderr: "no stub for \(command.arguments)")
        }
    }
}

final class FakeRunningCommand: RunningCommand, @unchecked Sendable {
    let command: Command
    private let result: CommandResult
    private let lock = NSLock()
    private var interruptedFlag = false

    init(command: Command, result: CommandResult) {
        self.command = command
        self.result = result
    }

    var wasInterrupted: Bool { lock.withLock { interruptedFlag } }

    func interrupt() { lock.withLock { interruptedFlag = true } }

    func wait() async -> CommandResult { result }
}

extension URL {
    static let fakeXcrun = URL(fileURLWithPath: "/usr/bin/xcrun")
    static let fakeAdb = URL(fileURLWithPath: "/sdk/platform-tools/adb")
}
