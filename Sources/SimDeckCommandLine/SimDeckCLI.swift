import Foundation
import SimDeckCore

/// `simdeckctl`: SimDeck's actions from Terminal, for scripts and coding agents.
public struct SimDeckCLI: Sendable {
    public static let version = "0.1.0"

    public var environment: CLIEnvironment

    public init(environment: CLIEnvironment) {
        self.environment = environment
    }

    public static func live() -> SimDeckCLI {
        SimDeckCLI(environment: .live())
    }

    /// Parses and runs a command line (without the program name) and says what to print.
    public func run(_ arguments: [String]) async -> CLIResult {
        let invocation: CLIInvocation
        do {
            invocation = try Self.parse(arguments)
        } catch {
            return Self.result(for: error)
        }
        let context = CLIContext(options: invocation.options, environment: environment)
        do {
            let output = try await invocation.action.run(context)
            let notes = output.notes.map { $0 + "\n" }.joined()
            return CLIResult(
                exitCode: CLIExitCode.success,
                stdout: output.stdout(json: invocation.options.json),
                stderr: notes)
        } catch {
            return Self.result(for: error)
        }
    }

    /// Turns a command line into options and an action, or throws `CLIError.usage`.
    public static func parse(_ arguments: [String]) throws -> CLIInvocation {
        let parsed = try CLIArgumentParser.parse(arguments)
        let options = CLIGlobalOptions(parsed)
        let wantsHelp = parsed.flags.contains("--help") || parsed.flags.contains("-h")

        guard let name = parsed.positionals.first else {
            if parsed.flags.contains("--version") {
                return CLIInvocation(options: options, command: nil, action: CLIVersionAction())
            }
            if wantsHelp {
                return CLIInvocation(options: options, command: nil, action: CLIHelpAction(topic: nil))
            }
            throw CLIError.usage("No command given.\n\n" + CLIHelp.general())
        }

        if name == "help" {
            let rest = Array(parsed.positionals.dropFirst())
            guard rest.count <= 1 else {
                throw CLIError.usage("help takes at most one command name.")
            }
            let topic = rest.first
            if let topic, CLICommands.spec(named: topic) == nil {
                throw CLIError.usage("There's no command called \"\(topic)\". Run \"simdeckctl help\" to see them.")
            }
            return CLIInvocation(options: options, command: "help", action: CLIHelpAction(topic: topic))
        }

        guard let spec = CLICommands.spec(named: name) else {
            throw CLIError.usage("There's no command called \"\(name)\". Run \"simdeckctl help\" to see them.")
        }
        if wantsHelp {
            return CLIInvocation(options: options, command: name, action: CLIHelpAction(topic: name))
        }
        let global = Set(CLIArgumentParser.globalOptions.keys)
        let notAllowed = parsed.optionNames.subtracting(global).subtracting(spec.allowedOptions)
        if let option = notAllowed.sorted().first {
            throw CLIError.usage("\(name) doesn't take \(option). Run \"simdeckctl help \(name)\" to see its options.")
        }
        let input = CLICommandInput(
            command: name,
            arguments: Array(parsed.positionals.dropFirst()),
            parsed: parsed,
            usage: spec.usage)
        let action = try spec.parse(input)
        return CLIInvocation(options: options, command: name, action: action)
    }

    /// The exit code and message for an error: 2 for usage, 1 for everything else.
    public static func result(for error: any Error) -> CLIResult {
        let code: Int32
        let message: String
        switch error {
        case let error as CLIError:
            code = error.exitCode
            message = error.localizedDescription
        case let error as CommandError:
            code = CLIExitCode.failure
            message = error.localizedDescription
        default:
            code = CLIExitCode.failure
            message = error.localizedDescription
        }
        return CLIResult(exitCode: code, stderr: "simdeckctl: \(message)\n")
    }
}

/// `--version`.
public struct CLIVersionAction: CLIAction, Equatable {
    public init() {}
    public func run(_ context: CLIContext) async throws -> CLIOutput {
        CLIOutput(text: "simdeckctl \(SimDeckCLI.version)", json: .object(["version": .string(SimDeckCLI.version)]))
    }
}

/// `help [command]`.
public struct CLIHelpAction: CLIAction, Equatable {
    public var topic: String?
    public init(topic: String?) { self.topic = topic }

    public func run(_ context: CLIContext) async throws -> CLIOutput {
        if let topic {
            guard let spec = CLICommands.spec(named: topic) else {
                throw CLIError.usage("There's no command called \"\(topic)\".")
            }
            return CLIOutput(text: CLIHelp.command(spec))
        }
        return CLIOutput(text: CLIHelp.general())
    }
}

/// Help text, built from the command table so it never drifts from what's parsed.
public enum CLIHelp {
    static let globalOptions: [CLIOptionHelp] = [
        CLIOptionHelp("--device", usage: "--device <udid|serial|name>",
                      "The device to use. Not needed when only one is booted. Names match whatever the case."),
        CLIOptionHelp("--xcrun", usage: "--xcrun <path>", "Use this xcrun instead of /usr/bin/xcrun."),
        CLIOptionHelp("--adb", usage: "--adb <path>",
                      "Use this adb instead of the one in ANDROID_HOME, ~/Library/Android/sdk or Homebrew."),
        CLIOptionHelp("--json", "Print the result as JSON."),
        CLIOptionHelp("--help", usage: "-h, --help", "Show help for a command."),
        CLIOptionHelp("--version", "Show the version."),
        CLIOptionHelp("--", "Everything after it is plain text, even if it starts with a dash."),
    ]

    public static func general() -> String {
        var lines = [
            "simdeckctl \(SimDeckCLI.version): SimDeck's actions from Terminal, for iOS simulators and Android emulators.",
            "",
            "Usage: simdeckctl [--device <udid|serial|name>] <command> [arguments]",
            "",
            "Commands:",
        ]
        let rows = CLICommands.all.flatMap { spec in spec.usage.enumerated().map { ($0.element, $0.offset == 0 ? spec.summary : "") } }
            + [("help [command]", "Show this help, or a command's help.")]
        lines += table(rows)
        lines += ["", "Options for every command:"]
        lines += table(globalOptions.map { ($0.usage, $0.text) })
        lines += [
            "",
            "Exit codes: 0 done, 1 the action failed, 2 the command line was wrong.",
            "Results go to standard output; errors and notes go to standard error.",
        ]
        return lines.joined(separator: "\n")
    }

    public static func command(_ spec: CLICommandSpec) -> String {
        var lines = ["Usage:"]
        lines += spec.usage.map { "  simdeckctl \($0)" }
        lines += ["", spec.summary]
        if !spec.details.isEmpty {
            lines += [""] + spec.details
        }
        if !spec.options.isEmpty {
            lines += ["", "Options:"]
            lines += table(spec.options.map { ($0.usage, $0.text) })
        }
        lines += ["", "Also: --device, --xcrun, --adb, --json. Run \"simdeckctl help\" for those."]
        return lines.joined(separator: "\n")
    }

    static func table(_ rows: [(String, String)]) -> [String] {
        let width = min(rows.map(\.0.count).max() ?? 0, 44)
        return rows.map { left, right in
            guard !right.isEmpty else { return "  \(left)" }
            let padding = String(repeating: " ", count: max(width - left.count, 0) + 2)
            return "  \(left)\(padding)\(right)"
        }
    }
}
