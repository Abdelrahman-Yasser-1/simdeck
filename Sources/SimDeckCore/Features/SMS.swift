import Foundation

/// Devices that can receive a simulated incoming SMS.
///
/// Only the Android emulator can: its console has `sms send <number> <text>`.
/// The iOS Simulator has no phone or Messages service, so it throws a clear reason instead.
public protocol SMSCapable: Sendable {
    func sendIncomingSMS(from number: String, text: String, on device: Device) async throws
}

/// Devices whose clipboard can be set from the Mac, so a one-time code can be pasted into an app.
public protocol ClipboardCapable: Sendable {
    func copyToDeviceClipboard(_ text: String, on device: Device) async throws
}

/// Checks and tidies what goes into a simulated SMS.
public enum SMSMessage {
    /// Longest sender number accepted.
    public static let maxNumberLength = 20
    /// Longest message accepted, in characters. The emulator splits long texts into parts itself.
    public static let maxTextLength = 1000
    /// Longest text put on the simulator clipboard.
    public static let maxClipboardLength = 10_000

    public static let iosUnsupportedReason =
        "The iOS Simulator has no phone or Messages service, so it can't receive an SMS."

    /// Returns the trimmed sender number, or a plain-words error.
    /// Accepts digits with an optional leading `+`, such as `5551234` or `+15551234567`.
    public static func validatedNumber(_ raw: String) throws -> String {
        let number = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !number.isEmpty else {
            throw CommandError.invalidInput("Enter the sender's phone number.")
        }
        let digits = number.hasPrefix("+") ? number.dropFirst() : Substring(number)
        guard !digits.isEmpty, digits.unicodeScalars.allSatisfy({ $0 >= "0" && $0 <= "9" }) else {
            throw CommandError.invalidInput("The sender's number can only have digits, with an optional + at the start.")
        }
        guard number.count <= maxNumberLength else {
            throw CommandError.invalidInput("The sender's number can be at most \(maxNumberLength) characters.")
        }
        return number
    }

    /// Returns the message ready for the emulator console, or a plain-words error.
    ///
    /// The console reads one command per line, so line breaks (`\r\n`, `\n`, `\r`) become
    /// single spaces instead of ending the command early. Other text, including quotes and
    /// emoji, is passed as is.
    public static func validatedText(_ raw: String) throws -> String {
        let text = raw
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw CommandError.invalidInput("Type the message to send.")
        }
        guard text.count <= maxTextLength else {
            throw CommandError.invalidInput("The message can be at most \(maxTextLength) characters.")
        }
        return text
    }

    /// Returns the text for the clipboard (line breaks kept), or a plain-words error.
    public static func validatedClipboardText(_ raw: String) throws -> String {
        guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw CommandError.invalidInput("Type the text to copy, such as a one-time code.")
        }
        guard raw.count <= maxClipboardLength else {
            throw CommandError.invalidInput("The text can be at most \(maxClipboardLength) characters.")
        }
        return raw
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
}

extension AndroidEmulatorController: SMSCapable {
    /// Builds `adb -s <serial> emu sms send <number> <text>`.
    /// `adb emu` joins its arguments with spaces into one console line, so the text is one argument.
    public func smsSendCommand(serial: String, number: String, text: String) throws -> Command {
        emu(serial, ["sms", "send", try SMSMessage.validatedNumber(number), try SMSMessage.validatedText(text)])
    }

    public func sendIncomingSMS(from number: String, text: String, on device: Device) async throws {
        guard device.platform == .android else {
            throw CommandError.unsupported(SMSMessage.iosUnsupportedReason)
        }
        let command = try smsSendCommand(serial: device.id, number: number, text: text)
        let result = try await runner.run(command)
        if let reason = SMSMessage.consoleFailure(stdout: result.stdoutText, stderr: result.stderrText) {
            throw CommandError.failed(
                command: command.description,
                exitCode: result.exitCode,
                message: "The emulator didn't accept the SMS (\(reason)). If it asks for a console token, "
                    + "check that ~/.emulator_console_auth_token exists and is readable, or make it an empty file.")
        }
        guard result.succeeded else {
            let detail = CommandError.bestMessage(stderr: result.stderrText, stdout: result.stdoutText)
            throw CommandError.failed(
                command: command.description,
                exitCode: result.exitCode,
                message: detail.isEmpty
                    ? "Couldn't send the SMS to the emulator (exit code \(result.exitCode))."
                    : "Couldn't send the SMS to the emulator: \(detail)")
        }
    }
}

extension IOSSimulatorController: SMSCapable {
    /// The iOS Simulator can't receive an SMS; this always explains why.
    public func sendIncomingSMS(from number: String, text: String, on device: Device) async throws {
        throw CommandError.unsupported(SMSMessage.iosUnsupportedReason)
    }
}

extension IOSSimulatorController: ClipboardCapable {
    /// Builds `xcrun simctl pbcopy <udid>` with the text as standard input.
    public func smsClipboardCommand(udid: String, text: String) throws -> Command {
        var command = simctl(["pbcopy", udid])
        command.input = Data(try SMSMessage.validatedClipboardText(text).utf8)
        return command
    }

    public func copyToDeviceClipboard(_ text: String, on device: Device) async throws {
        guard device.platform == .ios else {
            throw CommandError.unsupported("Copying to the clipboard only works on iOS simulators here.")
        }
        try await runner.runChecked(try smsClipboardCommand(udid: device.id, text: text))
    }
}
