import Foundation

/// The actions the emulator console's `gsm` command offers for fake phone calls.
public enum PhoneCallAction: String, Sendable, CaseIterable, Equatable {
    /// `gsm call <number>`: a call comes in to the emulator from `number`.
    case call
    /// `gsm accept <number>`: the call becomes active, as if the other side picked up.
    case accept
    /// `gsm cancel <number>`: the call ends, whichever side started it.
    case cancel
    /// `gsm busy <number>`: the other side is busy. Only works on a call the emulator is making.
    case busy
    /// `gsm hold <number>`: the call is put on hold.
    case hold
}

/// Whether a call goes into or out of the emulator.
public enum PhoneCallDirection: String, Sendable, Equatable {
    case inbound
    case outbound
}

/// One line of `adb emu gsm list`.
public struct PhoneCallEntry: Sendable, Equatable {
    public var direction: PhoneCallDirection
    public var number: String
    /// As the console prints it: `incoming`, `active`, `held`, `waiting`, `ringing`, ...
    public var state: String

    public init(direction: PhoneCallDirection, number: String, state: String) {
        self.direction = direction
        self.number = number
        self.state = state
    }

    /// A short line for the panel, such as "From 5551234: incoming".
    public var summary: String {
        (direction == .inbound ? "From " : "To ") + number + ": " + state
    }
}

/// Devices that can fake phone calls.
///
/// Only the Android emulator can, through its console's `gsm` commands.
/// The iOS Simulator has no phone service, so it throws a clear reason instead.
public protocol PhoneCallCapable: Sendable {
    /// Runs one call action and returns the calls the device has afterwards.
    func phoneCall(_ action: PhoneCallAction, number: String, on device: Device) async throws -> [PhoneCallEntry]
    /// The calls the device has right now.
    func phoneCalls(on device: Device) async throws -> [PhoneCallEntry]
}

/// Checks numbers and reads the console's answers for fake phone calls.
public enum PhoneCallSupport {
    /// Longest phone number accepted.
    public static let maxNumberLength = 20

    public static let iosUnsupportedReason =
        "The iOS Simulator has no phone service, so it can't get a phone call. "
        + "Test call interruptions on a real iPhone."

    /// Returns the trimmed phone number, or a plain-words error.
    /// Accepts digits with an optional leading `+`, such as `5551234` or `+15551234567`.
    public static func validatedNumber(_ raw: String) throws -> String {
        let number = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !number.isEmpty else {
            throw CommandError.invalidInput("Enter the phone number to call from.")
        }
        let digits = number.hasPrefix("+") ? number.dropFirst() : Substring(number)
        guard !digits.isEmpty, digits.unicodeScalars.allSatisfy({ $0 >= "0" && $0 <= "9" }) else {
            throw CommandError.invalidInput("The phone number can only have digits, with an optional + at the start.")
        }
        guard number.count <= maxNumberLength else {
            throw CommandError.invalidInput("The phone number can be at most \(maxNumberLength) characters.")
        }
        return number
    }

    /// `adb emu` can exit with 0 even when the console refused the command and printed `KO: ...`.
    /// Returns the console's reason when it did, or nil when the command went through.
    public static func consoleFailure(stdout: String, stderr: String) -> String? {
        for line in (stdout + "\n" + stderr).split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == "KO" || trimmed.hasPrefix("KO:") || trimmed.hasPrefix("KO ") {
                let reason = trimmed.dropFirst(2).drop(while: { $0 == ":" || $0 == " " })
                return reason.isEmpty ? "The emulator refused the command." : String(reason)
            }
        }
        return nil
    }

    /// Parses `adb emu gsm list`.
    ///
    /// The emulator prints one line per call with the format `"%s %-10s : %s"`, such as
    /// `inbound from 5551234    : incoming` or `outbound to  5551234    : active`, then `OK`.
    /// Other lines are skipped.
    public static func parseList(_ text: String) -> [PhoneCallEntry] {
        var entries: [PhoneCallEntry] = []
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            let direction: PhoneCallDirection
            let rest: Substring
            if line.hasPrefix("inbound from") {
                direction = .inbound
                rest = line.dropFirst("inbound from".count)
            } else if line.hasPrefix("outbound to") {
                direction = .outbound
                rest = line.dropFirst("outbound to".count)
            } else {
                continue
            }
            guard let colon = rest.lastIndex(of: ":") else { continue }
            let number = rest[..<colon].trimmingCharacters(in: .whitespaces)
            let state = rest[rest.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            guard !number.isEmpty, !state.isEmpty else { continue }
            entries.append(PhoneCallEntry(direction: direction, number: number, state: state))
        }
        return entries
    }

    static func consoleRefusal(_ reason: String, command: Command, exitCode: Int32) -> CommandError {
        .failed(
            command: command.description,
            exitCode: exitCode,
            message: "The emulator didn't accept the call command (\(reason)). If it asks for a console token, "
                + "check that ~/.emulator_console_auth_token exists and is readable, or make it an empty file.")
    }
}

extension AndroidEmulatorController: PhoneCallCapable {
    /// Builds `adb -s <serial> emu gsm <action> <number>`.
    public func phoneCallCommand(serial: String, action: PhoneCallAction, number: String) throws -> Command {
        emu(serial, ["gsm", action.rawValue, try PhoneCallSupport.validatedNumber(number)])
    }

    /// Builds `adb -s <serial> emu gsm list`.
    public func phoneCallListCommand(serial: String) -> Command {
        emu(serial, ["gsm", "list"])
    }

    public func phoneCall(_ action: PhoneCallAction, number: String, on device: Device) async throws -> [PhoneCallEntry] {
        guard device.platform == .android else {
            throw CommandError.unsupported(PhoneCallSupport.iosUnsupportedReason)
        }
        let command = try phoneCallCommand(serial: device.id, action: action, number: number)
        try await phoneCallRunConsole(command, failure: "Couldn't send the call command to the emulator")
        return try await phoneCalls(on: device)
    }

    public func phoneCalls(on device: Device) async throws -> [PhoneCallEntry] {
        guard device.platform == .android else {
            throw CommandError.unsupported(PhoneCallSupport.iosUnsupportedReason)
        }
        let result = try await phoneCallRunConsole(phoneCallListCommand(serial: device.id),
                                          failure: "Couldn't read the emulator's calls")
        return PhoneCallSupport.parseList(result.stdoutText)
    }

    @discardableResult
    private func phoneCallRunConsole(_ command: Command, failure: String) async throws -> CommandResult {
        let result = try await runner.run(command)
        if let reason = PhoneCallSupport.consoleFailure(stdout: result.stdoutText, stderr: result.stderrText) {
            throw PhoneCallSupport.consoleRefusal(reason, command: command, exitCode: result.exitCode)
        }
        guard result.succeeded else {
            let detail = CommandError.bestMessage(stderr: result.stderrText, stdout: result.stdoutText)
            throw CommandError.failed(
                command: command.description,
                exitCode: result.exitCode,
                message: detail.isEmpty ? "\(failure) (exit code \(result.exitCode))." : "\(failure): \(detail)")
        }
        return result
    }
}

extension IOSSimulatorController: PhoneCallCapable {
    /// The iOS Simulator can't get phone calls; this always explains why.
    public func phoneCall(_ action: PhoneCallAction, number: String, on device: Device) async throws -> [PhoneCallEntry] {
        throw CommandError.unsupported(PhoneCallSupport.iosUnsupportedReason)
    }

    /// The iOS Simulator can't get phone calls; this always explains why.
    public func phoneCalls(on device: Device) async throws -> [PhoneCallEntry] {
        throw CommandError.unsupported(PhoneCallSupport.iosUnsupportedReason)
    }
}
