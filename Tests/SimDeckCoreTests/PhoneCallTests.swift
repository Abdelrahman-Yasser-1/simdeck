import Foundation
import Testing
@testable import SimDeckCore

@Suite struct PhoneCallTests {
    let emulator = Device(id: "emulator-5554", name: "Pixel 7", osVersion: "Android 14", platform: .android, apiLevel: 34)
    let simulator = Device(id: "UDID-1", name: "iPhone 16", osVersion: "iOS 18.2", platform: .ios)

    // Assumed sample: the emulator source prints "%s %-10s : %s" per call, then OK.
    // Not captured from a real emulator yet.
    static let assumedListOutput = """
        inbound from 5551234    : incoming
        outbound to  +15550001111 : active
        OK

        """

    private func makeAndroid() -> (FakeCommandRunner, AndroidEmulatorController) {
        let runner = FakeCommandRunner()
        return (runner, AndroidEmulatorController(runner: runner, adb: .fakeAdb))
    }

    @Test(arguments: [
        (PhoneCallAction.call, "call"),
        (.accept, "accept"),
        (.cancel, "cancel"),
        (.busy, "busy"),
        (.hold, "hold"),
    ])
    func sendsTheExactConsoleCommand(action: PhoneCallAction, word: String) async throws {
        let (runner, android) = makeAndroid()
        runner.stub(["-s", "emulator-5554", "emu", "gsm", word, "5551234"], CommandResult(stdout: "OK\n"))
        runner.stub(["-s", "emulator-5554", "emu", "gsm", "list"], CommandResult(stdout: Self.assumedListOutput))
        let calls = try await android.phoneCall(action, number: " 5551234 ", on: emulator)
        #expect(runner.argumentLists == [
            ["-s", "emulator-5554", "emu", "gsm", word, "5551234"],
            ["-s", "emulator-5554", "emu", "gsm", "list"],
        ])
        #expect(calls.count == 2)
    }

    @Test func keepsALeadingPlus() throws {
        let (_, android) = makeAndroid()
        let command = try android.phoneCallCommand(serial: "emulator-5556", action: .call, number: "+15551234567")
        #expect(command.arguments == ["-s", "emulator-5556", "emu", "gsm", "call", "+15551234567"])
        #expect(command.executable == .fakeAdb)
    }

    @Test func validatesNumbers() throws {
        #expect(try PhoneCallSupport.validatedNumber("5551234") == "5551234")
        #expect(try PhoneCallSupport.validatedNumber("  +201001234567\n") == "+201001234567")
        #expect(try PhoneCallSupport.validatedNumber(String(repeating: "1", count: 20)).count == 20)
        #expect(throws: CommandError.invalidInput("Enter the phone number to call from.")) {
            try PhoneCallSupport.validatedNumber("   ")
        }
        for bad in ["+", "555 1234", "555-1234", "12a", "1;reboot", "++1", "1+2", "#31#", "٥٥٥"] {
            #expect(throws: CommandError.invalidInput(
                "The phone number can only have digits, with an optional + at the start.")) {
                try PhoneCallSupport.validatedNumber(bad)
            }
        }
        #expect(throws: CommandError.invalidInput("The phone number can be at most 20 characters.")) {
            try PhoneCallSupport.validatedNumber(String(repeating: "1", count: 21))
        }
        #expect(throws: CommandError.invalidInput("The phone number can be at most 20 characters.")) {
            try PhoneCallSupport.validatedNumber("+" + String(repeating: "1", count: 20))
        }
    }

    @Test func badNumberSendsNothing() async {
        let (runner, android) = makeAndroid()
        await #expect(throws: CommandError.self) {
            _ = try await android.phoneCall(.call, number: "555; kill", on: emulator)
        }
        #expect(runner.argumentLists.isEmpty)
    }

    @Test func consoleKOWithExitZeroIsAnError() async {
        let (runner, android) = makeAndroid()
        runner.stub(["-s", "emulator-5554", "emu", "gsm", "busy", "5551234"],
                    CommandResult(exitCode: 0, stdout: "KO: no current outbound call to number '5551234'\n"))
        do {
            _ = try await android.phoneCall(.busy, number: "5551234", on: emulator)
            Issue.record("Expected an error")
        } catch let error as CommandError {
            let message = error.localizedDescription
            #expect(message.contains("no current outbound call to number '5551234'"))
            #expect(message.contains("~/.emulator_console_auth_token"))
        } catch {
            Issue.record("Unexpected error \(error)")
        }
        // Stops after the refusal: the call list isn't read.
        #expect(runner.argumentLists == [["-s", "emulator-5554", "emu", "gsm", "busy", "5551234"]])
    }

    @Test func detectsKOVariants() {
        #expect(PhoneCallSupport.consoleFailure(stdout: "KO: missing argument\n", stderr: "") == "missing argument")
        #expect(PhoneCallSupport.consoleFailure(stdout: "", stderr: "KO\n") == "The emulator refused the command.")
        #expect(PhoneCallSupport.consoleFailure(stdout: "OK\n", stderr: "") == nil)
        #expect(PhoneCallSupport.consoleFailure(stdout: "inbound from 5551234    : incoming\nOK\n", stderr: "") == nil)
        #expect(PhoneCallSupport.consoleFailure(stdout: "KOALA\n", stderr: "") == nil)
    }

    @Test func nonZeroExitIsAnError() async {
        let (runner, android) = makeAndroid()
        runner.stub(["-s", "emulator-5554", "emu", "gsm", "call", "5551234"],
                    CommandResult(exitCode: 1, stdout: "", stderr: "error: device offline"))
        await #expect(throws: CommandError.failed(
            command: "adb -s emulator-5554 emu gsm call 5551234",
            exitCode: 1,
            message: "Couldn't send the call command to the emulator: error: device offline")) {
            _ = try await android.phoneCall(.call, number: "5551234", on: emulator)
        }
    }

    @Test func parsesTheCallList() {
        let calls = PhoneCallSupport.parseList(Self.assumedListOutput)
        #expect(calls == [
            PhoneCallEntry(direction: .inbound, number: "5551234", state: "incoming"),
            PhoneCallEntry(direction: .outbound, number: "+15550001111", state: "active"),
        ])
        #expect(calls[0].summary == "From 5551234: incoming")
        #expect(calls[1].summary == "To +15550001111: active")
    }

    @Test func parsesWindowsLineEndingsAndSkipsNoise() {
        let text = "inbound from 5551234    : held\r\nsomething else\r\ninbound from : \r\nOK\r\n"
        #expect(PhoneCallSupport.parseList(text) == [
            PhoneCallEntry(direction: .inbound, number: "5551234", state: "held"),
        ])
        #expect(PhoneCallSupport.parseList("OK\n").isEmpty)
        #expect(PhoneCallSupport.parseList("").isEmpty)
    }

    @Test func listsCalls() async throws {
        let (runner, android) = makeAndroid()
        runner.stub(["-s", "emulator-5554", "emu", "gsm", "list"], CommandResult(stdout: "OK\n"))
        #expect(try await android.phoneCalls(on: emulator).isEmpty)
        #expect(runner.argumentLists == [["-s", "emulator-5554", "emu", "gsm", "list"]])
    }

    @Test func iosRefusesWithAReason() async {
        let runner = FakeCommandRunner()
        let ios = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        await #expect(throws: CommandError.unsupported(PhoneCallSupport.iosUnsupportedReason)) {
            _ = try await ios.phoneCall(.call, number: "5551234", on: simulator)
        }
        await #expect(throws: CommandError.unsupported(PhoneCallSupport.iosUnsupportedReason)) {
            _ = try await ios.phoneCalls(on: simulator)
        }
        #expect(runner.argumentLists.isEmpty)
        #expect(PhoneCallSupport.iosUnsupportedReason.contains("no phone service"))
    }

    @Test func androidControllerRefusesAnIOSDevice() async {
        let (runner, android) = makeAndroid()
        await #expect(throws: CommandError.unsupported(PhoneCallSupport.iosUnsupportedReason)) {
            _ = try await android.phoneCall(.call, number: "5551234", on: simulator)
        }
        #expect(runner.argumentLists.isEmpty)
    }
}
