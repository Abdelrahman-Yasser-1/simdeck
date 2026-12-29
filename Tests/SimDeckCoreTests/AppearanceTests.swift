import Foundation
import Testing
@testable import SimDeckCore

@Suite struct AppearanceTests {
    let iPhone = Device(id: "UDID-1", name: "iPhone 16", osVersion: "iOS 18.2", platform: .ios)
    let pixel = Device(id: "emulator-5554", name: "Pixel 7", osVersion: "Android 14", platform: .android, apiLevel: 34)
    let oldPixel = Device(id: "emulator-5556", name: "Pixel 2", osVersion: "Android 9", platform: .android, apiLevel: 28)
    let unknownPixel = Device(id: "emulator-5558", name: "Pixel", osVersion: "Android", platform: .android)

    // MARK: iOS

    @Test func iosSetsDarkAndLight() async throws {
        let runner = FakeCommandRunner()
        runner.stub(where: { $0.first == "simctl" }, CommandResult())
        let ios = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        try await ios.setAppearance(.dark, on: iPhone)
        try await ios.setAppearance(.light, on: iPhone)
        #expect(runner.argumentLists == [
            ["simctl", "ui", "UDID-1", "appearance", "dark"],
            ["simctl", "ui", "UDID-1", "appearance", "light"],
        ])
    }

    @Test func iosReadsTheCurrentLook() async throws {
        let runner = FakeCommandRunner()
        runner.stub(["simctl", "ui", "UDID-1", "appearance"], CommandResult(stdout: "dark\n"))
        let ios = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        #expect(try await ios.currentAppearance(on: iPhone) == .dark)
        #expect(runner.argumentLists == [["simctl", "ui", "UDID-1", "appearance"]])
    }

    @Test func parsesSimctlOutput() {
        #expect(Appearance.parseSimctl("light\n") == .light)
        #expect(Appearance.parseSimctl(" Dark ") == .dark)
        #expect(Appearance.parseSimctl("unsupported\n") == nil)
        #expect(Appearance.parseSimctl("") == nil)
    }

    @Test func iosShowsSimctlErrors() async {
        let runner = FakeCommandRunner()
        runner.stub(where: { _ in true }, CommandResult(exitCode: 2, stdout: "", stderr: "Unable to set appearance"))
        let ios = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        await #expect(throws: CommandError.failed(
            command: "xcrun simctl ui UDID-1 appearance dark", exitCode: 2, message: "Unable to set appearance")
        ) {
            try await ios.setAppearance(.dark, on: iPhone)
        }
    }

    // MARK: Android

    @Test func androidSetsNightModeYesAndNo() async throws {
        let runner = FakeCommandRunner()
        runner.stub(where: { $0.contains("shell") }, CommandResult(stdout: "Night mode: yes\n"))
        let android = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        try await android.setAppearance(.dark, on: pixel)
        try await android.setAppearance(.light, on: pixel)
        #expect(runner.argumentLists == [
            ["-s", "emulator-5554", "shell", "cmd uimode night yes"],
            ["-s", "emulator-5554", "shell", "cmd uimode night no"],
        ])
    }

    @Test func androidReadsTheCurrentLook() async throws {
        let runner = FakeCommandRunner()
        runner.stub(["-s", "emulator-5554", "shell", "cmd uimode night"], CommandResult(stdout: "Night mode: no\n"))
        let android = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        #expect(try await android.currentAppearance(on: pixel) == .light)
    }

    @Test func parsesUIModeOutput() {
        #expect(Appearance.parseUIMode("Night mode: yes\n") == .dark)
        #expect(Appearance.parseUIMode("Night mode: no\r\n") == .light)
        #expect(Appearance.parseUIMode("Night mode: auto\n") == nil)
        #expect(Appearance.parseUIMode("Night mode: custom\n") == nil)
        #expect(Appearance.parseUIMode("something else") == nil)
    }

    @Test func androidNineAndOlderAreRefusedWithoutRunningAnything() async {
        let runner = FakeCommandRunner()
        let android = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        let refusal = CommandError.unsupported("Android 9 and older can't switch dark mode by command.")
        await #expect(throws: refusal) { try await android.setAppearance(.dark, on: oldPixel) }
        await #expect(throws: refusal) { _ = try await android.currentAppearance(on: oldPixel) }
        #expect(runner.calls.isEmpty)
    }

    @Test func apiLevelCheck() {
        #expect(Appearance.unavailableReason(on: oldPixel) != nil)
        #expect(Appearance.unavailableReason(on: Device(
            id: "e", name: "Q", osVersion: "Android 10", platform: .android, apiLevel: 29)) == nil)
        #expect(Appearance.unavailableReason(on: pixel) == nil)
        // An unknown level is given a try; the emulator's own answer shows if it fails.
        #expect(Appearance.unavailableReason(on: unknownPixel) == nil)
        #expect(Appearance.unavailableReason(on: iPhone) == nil)
    }

    @Test func androidUnknownLevelStillTries() async throws {
        let runner = FakeCommandRunner()
        runner.stub(["-s", "emulator-5558", "shell", "cmd uimode night yes"], CommandResult(stdout: "Night mode: yes\n"))
        try await AndroidEmulatorController(runner: runner, adb: .fakeAdb).setAppearance(.dark, on: unknownPixel)
        #expect(runner.argumentLists.count == 1)
    }
}
