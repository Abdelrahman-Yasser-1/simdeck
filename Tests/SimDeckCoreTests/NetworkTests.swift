import Foundation
import Testing
@testable import SimDeckCore

@Suite struct NetworkTests {
    let android = Device(id: "emulator-5554", name: "Pixel 7", osVersion: "Android 14", platform: .android, apiLevel: 34)
    let iphone = Device(id: "ABC-123", name: "iPhone 16", osVersion: "iOS 18.2", platform: .ios)

    private func okRunner() -> FakeCommandRunner {
        let runner = FakeCommandRunner()
        runner.stub(where: { $0.starts(with: ["-s", "emulator-5554"]) }, CommandResult(stdout: "OK\n"))
        return runner
    }

    @Test func everyProfileSendsTheExactCommands() async throws {
        let expected: [NetworkProfile: (String, String)] = [
            .full: ("full", "none"),
            .lte: ("lte", "none"),
            .hsdpa: ("hsdpa", "umts"),
            .umts: ("umts", "umts"),
            .edge: ("edge", "edge"),
            .gprs: ("gprs", "gprs"),
            .gsm: ("gsm", "gprs"),
        ]
        for (profile, (speed, delay)) in expected {
            let runner = okRunner()
            let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
            try await controller.applyNetworkProfile(profile, on: android)
            #expect(runner.argumentLists == [
                ["-s", "emulator-5554", "emu", "network", "speed", speed],
                ["-s", "emulator-5554", "emu", "network", "delay", delay],
                ["-s", "emulator-5554", "shell", "svc wifi enable && svc data enable"],
            ], "profile \(profile)")
            #expect(controller.networkCommands(for: profile, serial: "emulator-5554").map(\.arguments)
                == runner.argumentLists)
            #expect(runner.calls.allSatisfy { $0.executable == .fakeAdb })
        }
        #expect(expected.count == NetworkProfile.allCases.count - 1)
    }

    @Test func offlineTurnsWifiAndDataOff() async throws {
        let runner = okRunner()
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        try await controller.applyNetworkProfile(.offline, on: android)
        #expect(runner.argumentLists == [["-s", "emulator-5554", "shell", "svc wifi disable && svc data disable"]])
        #expect(NetworkProfile.offline.consoleSpeed == nil)
        #expect(NetworkProfile.offline.consoleDelay == nil)
    }

    @Test func consoleKOWithExitZeroIsAnError() async {
        let runner = FakeCommandRunner()
        runner.stub(["-s", "emulator-5554", "emu", "network", "speed", "umts"],
                    CommandResult(exitCode: 0, stdout: "KO: authentication token does not match ~/.emulator_console_auth_token\n"))
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        do {
            try await controller.applyNetworkProfile(.umts, on: android)
            Issue.record("Expected an error")
        } catch let error as CommandError {
            let message = error.localizedDescription
            #expect(message.contains("network speed umts"))
            #expect(message.contains("authentication token does not match"))
            #expect(message.contains("~/.emulator_console_auth_token"))
        } catch {
            Issue.record("Unexpected error \(error)")
        }
        // Stops at the first failure: no delay, no Wi-Fi change.
        #expect(runner.argumentLists.count == 1)
    }

    @Test func detectsKOLines() {
        #expect(NetworkSupport.consoleFailure(stdout: "OK\n", stderr: "") == nil)
        #expect(NetworkSupport.consoleFailure(stdout: "", stderr: "") == nil)
        #expect(NetworkSupport.consoleFailure(stdout: "KO: bad speed\n", stderr: "") == "bad speed")
        #expect(NetworkSupport.consoleFailure(stdout: "", stderr: "  KO\n") == "the emulator refused the command")
        #expect(NetworkSupport.consoleFailure(stdout: "KOALA\n", stderr: "") == nil)
    }

    @Test func adbFailureIsExplained() async {
        let runner = FakeCommandRunner()
        runner.stub(["-s", "emulator-5554", "emu", "network", "speed", "full"],
                    CommandResult(exitCode: 1, stdout: "", stderr: "error: device offline"))
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        await #expect(throws: CommandError.failed(
            command: "adb -s emulator-5554 emu network speed full", exitCode: 1,
            message: "Couldn't send \"network speed full\" to the emulator: error: device offline")) {
            try await controller.applyNetworkProfile(.full, on: android)
        }
    }

    @Test func shellFailureIsExplained() async {
        let runner = FakeCommandRunner()
        runner.stub(["-s", "emulator-5554", "shell", "svc wifi disable && svc data disable"],
                    CommandResult(exitCode: 255, stdout: "", stderr: "svc: permission denied"))
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        await #expect(throws: CommandError.failed(
            command: "adb -s emulator-5554 shell svc wifi disable && svc data disable", exitCode: 255,
            message: "Couldn't turn the emulator's Wi-Fi and mobile data off: svc: permission denied")) {
            try await controller.applyNetworkProfile(.offline, on: android)
        }
    }

    @Test func iosIsUnsupportedAndRunsNothing() async {
        let runner = FakeCommandRunner()
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        await #expect(throws: CommandError.self) {
            try await controller.applyNetworkProfile(.umts, on: iphone)
        }
        #expect(runner.calls.isEmpty)
        #expect(!NetworkSupport.iosHowTo.isEmpty)
        #expect(NetworkSupport.iosHowTo.joined().contains("Network Link Conditioner"))
        #expect(NetworkSupport.iosDownloadsPage.host == "developer.apple.com")
    }

    @Test func androidControllerRefusesAnIOSDevice() async {
        let runner = FakeCommandRunner()
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        await #expect(throws: CommandError.unsupported(NetworkSupport.iosUnsupportedReason)) {
            try await controller.applyNetworkProfile(.offline, on: iphone)
        }
        #expect(runner.calls.isEmpty)
    }

    @Test func linkConditionerPaths() {
        let paths = NetworkSupport.linkConditionerPaths(home: URL(fileURLWithPath: "/Users/me"))
        #expect(paths.map(\.path) == [
            "/Users/me/Library/PreferencePanes/Network Link Conditioner.prefPane",
            "/Library/PreferencePanes/Network Link Conditioner.prefPane",
        ])
    }
}
