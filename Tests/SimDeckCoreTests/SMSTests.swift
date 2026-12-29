import Foundation
import Testing
@testable import SimDeckCore

@Suite struct SMSTests {
    static let emulator = Device(id: "emulator-5554", name: "Pixel 7", osVersion: "Android 14", platform: .android, apiLevel: 34)
    static let simulator = Device(id: "B2C1-UDID", name: "iPhone 16", osVersion: "iOS 18.2", platform: .ios)

    func android(_ runner: FakeCommandRunner) -> AndroidEmulatorController {
        AndroidEmulatorController(runner: runner, adb: .fakeAdb)
    }

    func ios(_ runner: FakeCommandRunner) -> IOSSimulatorController {
        IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
    }

    // MARK: Android

    @Test func sendsTheTextAsOneArgument() async throws {
        let runner = FakeCommandRunner()
        let expected = ["-s", "emulator-5554", "emu", "sms", "send", "5551234", "Your code is 123456"]
        runner.stub(expected, CommandResult(stdout: "OK\r\n"))
        try await android(runner).sendIncomingSMS(from: "5551234", text: "Your code is 123456", on: Self.emulator)
        #expect(runner.argumentLists == [expected])
        #expect(runner.calls.first?.executable == .fakeAdb)
        #expect(runner.calls.first?.input == nil)
    }

    @Test func keepsQuotesAndUnicodeAsIs() async throws {
        let runner = FakeCommandRunner()
        let text = #"He said "it's 42" — مرحبا 👋 $HOME; `x`"#
        let expected = ["-s", "emulator-5554", "emu", "sms", "send", "+15551234567", text]
        runner.stub(expected, CommandResult(stdout: "OK\n"))
        try await android(runner).sendIncomingSMS(from: " +15551234567 ", text: text, on: Self.emulator)
        #expect(runner.argumentLists == [expected])
    }

    @Test func turnsLineBreaksIntoSpaces() async throws {
        let runner = FakeCommandRunner()
        let expected = ["-s", "emulator-5554", "emu", "sms", "send", "5551234", "line one line two line three line four"]
        runner.stub(expected, CommandResult(stdout: "OK\n"))
        try await android(runner).sendIncomingSMS(
            from: "5551234", text: "line one\nline two\r\nline three\rline four", on: Self.emulator)
        #expect(runner.argumentLists == [expected])
        #expect(try SMSMessage.validatedText("a\r\n\nb") == "a  b")
    }

    @Test func rejectsBadNumbers() throws {
        #expect(throws: CommandError.invalidInput("Enter the sender's phone number.")) {
            try SMSMessage.validatedNumber("  ")
        }
        for bad in ["555-1234", "+", "++1555", "1+555", "555 1234", "abc", "5551234; kill", "٥٥٥"] {
            #expect(throws: CommandError.invalidInput("The sender's number can only have digits, with an optional + at the start.")) {
                try SMSMessage.validatedNumber(bad)
            }
        }
        #expect(throws: CommandError.invalidInput("The sender's number can be at most 20 characters.")) {
            try SMSMessage.validatedNumber("+123456789012345678901")
        }
        #expect(try SMSMessage.validatedNumber("+1234567890123456789") == "+1234567890123456789")
    }

    @Test func rejectsEmptyOrLongText() throws {
        #expect(throws: CommandError.invalidInput("Type the message to send.")) {
            try SMSMessage.validatedText("")
        }
        #expect(throws: CommandError.invalidInput("Type the message to send.")) {
            try SMSMessage.validatedText(" \n\r\n ")
        }
        #expect(throws: CommandError.invalidInput("The message can be at most 1000 characters.")) {
            try SMSMessage.validatedText(String(repeating: "a", count: 1001))
        }
        #expect(try SMSMessage.validatedText(String(repeating: "é", count: 1000)).count == 1000)
    }

    @Test func invalidInputSendsNothing() async {
        let runner = FakeCommandRunner()
        await #expect(throws: CommandError.self) {
            try await android(runner).sendIncomingSMS(from: "abc", text: "hi", on: Self.emulator)
        }
        await #expect(throws: CommandError.self) {
            try await android(runner).sendIncomingSMS(from: "5551234", text: "", on: Self.emulator)
        }
        #expect(runner.calls.isEmpty)
    }

    @Test func consoleKOIsAnErrorEvenWithExitCodeZero() async {
        let runner = FakeCommandRunner()
        runner.stub(where: { $0.contains("sms") },
                    CommandResult(exitCode: 0, stdout: "KO: authentication required\r\n"))
        do {
            try await android(runner).sendIncomingSMS(from: "5551234", text: "hi", on: Self.emulator)
            Issue.record("expected an error")
        } catch {
            let message = error.localizedDescription
            #expect(message.contains("authentication required"))
            #expect(message.contains("~/.emulator_console_auth_token"))
        }
    }

    @Test func detectsConsoleFailures() {
        #expect(SMSMessage.consoleFailure(stdout: "OK\r\n", stderr: "") == nil)
        #expect(SMSMessage.consoleFailure(stdout: "", stderr: "") == nil)
        #expect(SMSMessage.consoleFailure(stdout: "KO: bad phone number\n", stderr: "") == "bad phone number")
        #expect(SMSMessage.consoleFailure(stdout: "", stderr: "KO: unknown command\n") == "unknown command")
        #expect(SMSMessage.consoleFailure(stdout: "KO\n", stderr: "") == "The emulator refused the command.")
        #expect(SMSMessage.consoleFailure(stdout: "KOREA\n", stderr: "") == nil)
    }

    @Test func nonZeroExitIsAnError() async {
        let runner = FakeCommandRunner()
        runner.stub(where: { $0.contains("sms") },
                    CommandResult(exitCode: 1, stdout: "", stderr: "error: could not connect to TCP port 5554: Connection refused"))
        await #expect(throws: CommandError.failed(
            command: "adb -s emulator-5554 emu sms send 5551234 hi",
            exitCode: 1,
            message: "Couldn't send the SMS to the emulator: error: could not connect to TCP port 5554: Connection refused")) {
            try await android(runner).sendIncomingSMS(from: "5551234", text: "hi", on: Self.emulator)
        }
    }

    // MARK: iOS

    @Test func iosCantReceiveAnSMS() async {
        let runner = FakeCommandRunner()
        await #expect(throws: CommandError.unsupported(SMSMessage.iosUnsupportedReason)) {
            try await ios(runner).sendIncomingSMS(from: "5551234", text: "hi", on: Self.simulator)
        }
        #expect(runner.calls.isEmpty)
    }

    @Test func androidControllerRefusesAnIOSDevice() async {
        let runner = FakeCommandRunner()
        await #expect(throws: CommandError.unsupported(SMSMessage.iosUnsupportedReason)) {
            try await android(runner).sendIncomingSMS(from: "5551234", text: "hi", on: Self.simulator)
        }
        #expect(runner.calls.isEmpty)
    }

    @Test func copiesTextToTheSimulatorClipboard() async throws {
        let runner = FakeCommandRunner()
        let expected = ["simctl", "pbcopy", "B2C1-UDID"]
        runner.stub(expected, CommandResult())
        let text = "Code: 123456 ✅\nline two"
        try await ios(runner).copyToDeviceClipboard(text, on: Self.simulator)
        #expect(runner.argumentLists == [expected])
        #expect(runner.calls.first?.executable == .fakeXcrun)
        #expect(runner.calls.first?.input == Data(text.utf8))
    }

    @Test func clipboardRejectsEmptyTextAndReportsFailures() async {
        let runner = FakeCommandRunner()
        await #expect(throws: CommandError.invalidInput("Type the text to copy, such as a one-time code.")) {
            try await ios(runner).copyToDeviceClipboard(" \n", on: Self.simulator)
        }
        #expect(runner.calls.isEmpty)
        runner.stub(["simctl", "pbcopy", "B2C1-UDID"],
                    CommandResult(exitCode: 1, stdout: "", stderr: "Invalid device: B2C1-UDID"))
        await #expect(throws: CommandError.failed(command: "xcrun simctl pbcopy B2C1-UDID", exitCode: 1, message: "Invalid device: B2C1-UDID")) {
            try await ios(runner).copyToDeviceClipboard("123456", on: Self.simulator)
        }
        await #expect(throws: CommandError.self) {
            try await ios(runner).copyToDeviceClipboard("123456", on: Self.emulator)
        }
    }
}
