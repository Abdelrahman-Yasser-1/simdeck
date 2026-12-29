import Foundation

/// Problems that stop `simdeckctl`, with the exit code each one gives.
public enum CLIError: Error, Equatable, LocalizedError {
    /// The command line itself is wrong (unknown command, missing argument). Exit code 2.
    case usage(String)
    /// The command line was fine but the action couldn't be done. Exit code 1.
    case failure(String)

    public var errorDescription: String? {
        switch self {
        case .usage(let message), .failure(let message): return message
        }
    }

    public var exitCode: Int32 {
        switch self {
        case .usage: return CLIExitCode.usage
        case .failure: return CLIExitCode.failure
        }
    }
}

/// Exit codes, stable for scripts.
public enum CLIExitCode {
    public static let success: Int32 = 0
    public static let failure: Int32 = 1
    public static let usage: Int32 = 2
}

/// Whether an option takes a value (`--app com.example`) or stands alone (`--yes`).
public enum CLIOptionKind: Sendable, Equatable {
    case value
    case flag
}

/// The command line split into words and options, before any command reads it.
public struct CLIParsedArguments: Sendable, Equatable {
    /// Words that aren't options, in order. The first one is the command.
    public var positionals: [String]
    /// Options with a value, such as `--device` → `iPhone 16`.
    public var values: [String: String]
    /// Options without a value, such as `--json`.
    public var flags: Set<String>

    public init(positionals: [String] = [], values: [String: String] = [:], flags: Set<String> = []) {
        self.positionals = positionals
        self.values = values
        self.flags = flags
    }

    /// Every option given, with or without a value.
    public var optionNames: Set<String> { flags.union(values.keys) }
}

/// A small parser: no third-party code. Options may come before or after the command,
/// `--name=value` works as well as `--name value`, and `--` ends the options so text that
/// starts with a dash can be passed as is.
public enum CLIArgumentParser {
    /// Options every command accepts.
    public static let globalOptions: [String: CLIOptionKind] = [
        "--device": .value,
        "--xcrun": .value,
        "--adb": .value,
        "--json": .flag,
        "--help": .flag,
        "-h": .flag,
        "--version": .flag,
    ]

    /// Options that only some commands accept. Each command lists the ones it takes.
    public static let commandOptions: [String: CLIOptionKind] = [
        "--app": .value,
        "--package": .value,
        "--yes": .flag,
        "--charging": .flag,
        "--unplugged": .flag,
    ]

    public static var allOptions: [String: CLIOptionKind] {
        globalOptions.merging(commandOptions) { first, _ in first }
    }

    public static func parse(_ arguments: [String]) throws -> CLIParsedArguments {
        let known = allOptions
        var parsed = CLIParsedArguments()
        var index = 0
        var optionsEnded = false
        while index < arguments.count {
            let word = arguments[index]
            index += 1
            if optionsEnded || !looksLikeOption(word) {
                parsed.positionals.append(word)
                continue
            }
            if word == "--" {
                optionsEnded = true
                continue
            }
            var name = word
            var inlineValue: String?
            if word.hasPrefix("--"), let equals = word.firstIndex(of: "=") {
                name = String(word[..<equals])
                inlineValue = String(word[word.index(after: equals)...])
            }
            guard let kind = known[name] else {
                throw CLIError.usage("Unknown option \(name). Run \"simdeckctl help\" to see the options.")
            }
            switch kind {
            case .flag:
                if inlineValue != nil {
                    throw CLIError.usage("\(name) doesn't take a value.")
                }
                parsed.flags.insert(name)
            case .value:
                let value: String
                if let inlineValue {
                    value = inlineValue
                } else {
                    guard index < arguments.count, !arguments[index].hasPrefix("--") else {
                        throw CLIError.usage("\(name) needs a value.")
                    }
                    value = arguments[index]
                    index += 1
                }
                guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw CLIError.usage("\(name) needs a value.")
                }
                guard parsed.values[name] == nil else {
                    throw CLIError.usage("\(name) was given more than once.")
                }
                parsed.values[name] = value
            }
        }
        return parsed
    }

    /// `-5` and `-33.86` are numbers (a latitude, say), not options.
    static func looksLikeOption(_ word: String) -> Bool {
        guard word.hasPrefix("-"), word.count > 1 else { return false }
        let second = word[word.index(after: word.startIndex)]
        return !(second.isNumber || second == ".")
    }
}

/// The options every command shares.
public struct CLIGlobalOptions: Sendable, Equatable {
    /// `--device`: a UDID, an emulator serial or a device name.
    public var device: String?
    public var xcrunPath: String?
    public var adbPath: String?
    public var json: Bool

    public init(device: String? = nil, xcrunPath: String? = nil, adbPath: String? = nil, json: Bool = false) {
        self.device = device
        self.xcrunPath = xcrunPath
        self.adbPath = adbPath
        self.json = json
    }

    public init(_ parsed: CLIParsedArguments) {
        self.init(
            device: parsed.values["--device"],
            xcrunPath: parsed.values["--xcrun"],
            adbPath: parsed.values["--adb"],
            json: parsed.flags.contains("--json"))
    }
}
