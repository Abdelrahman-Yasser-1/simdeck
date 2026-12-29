import Foundation
import SimDeckCore

/// One thing `simdeckctl` can do, parsed and ready to run.
public protocol CLIAction: Sendable {
    func run(_ context: CLIContext) async throws -> CLIOutput
}

/// An option a command takes, with its help line.
public struct CLIOptionHelp: Sendable, Equatable {
    public var name: String
    public var usage: String
    public var text: String

    public init(_ name: String, usage: String? = nil, _ text: String) {
        self.name = name
        self.usage = usage ?? name
        self.text = text
    }
}

/// The words after the command name, with helpers that turn mistakes into usage errors.
public struct CLICommandInput: Sendable {
    public var command: String
    /// Positional words after the command name.
    public var arguments: [String]
    public var parsed: CLIParsedArguments
    public var usage: [String]

    /// A usage error that ends with the command's usage lines.
    public func usageError(_ message: String) -> CLIError {
        let lines = usage.map { "  simdeckctl \($0)" }.joined(separator: "\n")
        return CLIError.usage(message + "\nUsage:\n" + lines)
    }

    public func requireCount(_ range: ClosedRange<Int>, of words: [String]? = nil) throws {
        let count = (words ?? arguments).count
        guard range.contains(count) else {
            if count < range.lowerBound {
                throw usageError("\(command) is missing an argument.")
            }
            throw usageError("\(command) got too many arguments: \((words ?? arguments).dropFirst(range.upperBound).joined(separator: " ")).")
        }
    }

    public func value(_ option: String) -> String? {
        parsed.values[option]?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public func flag(_ option: String) -> Bool {
        parsed.flags.contains(option)
    }

    /// The `--app` value, or a usage error naming what to pass.
    public func requireApp() throws -> String {
        guard let app = value("--app"), !app.isEmpty else {
            throw usageError("\(command) needs --app <bundle ID or package name>.")
        }
        return app
    }

    /// Runs a core check (which throws `CommandError`) and reports its message as a usage error.
    public func check<T>(_ body: () throws -> T) throws -> T {
        do {
            return try body()
        } catch let error as CommandError {
            throw usageError(error.localizedDescription)
        }
    }
}

/// One row of the command table: its name, help and how to parse it.
///
/// Adding a command is one `CLICommandSpec` in `CLICommands.all` plus one `CLIAction`.
public struct CLICommandSpec: Sendable {
    public var name: String
    /// Usage lines without the leading `simdeckctl `.
    public var usage: [String]
    public var summary: String
    public var details: [String]
    public var options: [CLIOptionHelp]
    public var parse: @Sendable (CLICommandInput) throws -> any CLIAction

    public init(
        name: String,
        usage: [String],
        summary: String,
        details: [String] = [],
        options: [CLIOptionHelp] = [],
        parse: @escaping @Sendable (CLICommandInput) throws -> any CLIAction
    ) {
        self.name = name
        self.usage = usage
        self.summary = summary
        self.details = details
        self.options = options
        self.parse = parse
    }

    /// The command's own options. Global options are always allowed.
    public var allowedOptions: Set<String> { Set(options.map(\.name)) }
}

/// A command line parsed into options and an action.
public struct CLIInvocation: Sendable {
    public var options: CLIGlobalOptions
    /// The command's name, or nil for `--version` and bare help.
    public var command: String?
    public var action: any CLIAction
}
