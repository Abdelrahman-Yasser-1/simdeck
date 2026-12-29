import Foundation
import Testing
@testable import SimDeckCore

@Suite struct StatusBarTests {
    let iPhone = Device(id: "UDID-1", name: "iPhone 16", osVersion: "iOS 18.2", platform: .ios)
    let pixel = Device(id: "emulator-5554", name: "Pixel 7", osVersion: "Android 14", platform: .android, apiLevel: 34)

    static let androidEnter = "settings put global sysui_demo_allowed 1"
        + " && am broadcast -a com.android.systemui.demo -e command enter"
        + " && am broadcast -a com.android.systemui.demo -e command clock -e hhmm 0941"
        + " && am broadcast -a com.android.systemui.demo -e command battery -e level 100 -e plugged false"
        + " && am broadcast -a com.android.systemui.demo -e command network -e wifi show -e level 4"
        + " && am broadcast -a com.android.systemui.demo -e command network -e mobile show -e datatype none -e level 4"
        + " && am broadcast -a com.android.systemui.demo -e command notifications -e visible false"

    @Test func iosCleanStatusBarSendsTheOverride() async throws {
        let runner = FakeCommandRunner()
        runner.stub(where: { _ in true }, CommandResult())
        try await IOSSimulatorController(runner: runner, xcrun: .fakeXcrun).applyCleanStatusBar(on: iPhone)
        #expect(runner.calls.map(\.executable) == [.fakeXcrun])
        #expect(runner.argumentLists == [[
            "simctl", "status_bar", "UDID-1", "override",
            "--time", "9:41",
            "--dataNetwork", "wifi",
            "--wifiMode", "active",
            "--wifiBars", "3",
            "--cellularMode", "active",
            "--cellularBars", "4",
            "--operatorName", "",
            "--batteryState", "charged",
            "--batteryLevel", "100",
        ]])
    }

    @Test func iosResetClearsTheOverride() async throws {
        let runner = FakeCommandRunner()
        runner.stub(["simctl", "status_bar", "UDID-1", "clear"], CommandResult())
        try await IOSSimulatorController(runner: runner, xcrun: .fakeXcrun).resetStatusBar(on: iPhone)
        #expect(runner.argumentLists == [["simctl", "status_bar", "UDID-1", "clear"]])
    }

    @Test func androidCleanStatusBarIsOneDemoModeLine() async throws {
        let runner = FakeCommandRunner()
        runner.stub(["-s", "emulator-5554", "shell", Self.androidEnter], CommandResult())
        try await AndroidEmulatorController(runner: runner, adb: .fakeAdb).applyCleanStatusBar(on: pixel)
        #expect(runner.calls.map(\.executable) == [.fakeAdb])
        #expect(runner.argumentLists == [["-s", "emulator-5554", "shell", Self.androidEnter]])
        #expect(StatusBarCommands.androidEnterLine == Self.androidEnter)
    }

    @Test func androidResetLeavesDemoMode() async throws {
        let runner = FakeCommandRunner()
        let exit = "am broadcast -a com.android.systemui.demo -e command exit"
        runner.stub(["-s", "emulator-5554", "shell", exit], CommandResult())
        try await AndroidEmulatorController(runner: runner, adb: .fakeAdb).resetStatusBar(on: pixel)
        #expect(runner.argumentLists == [["-s", "emulator-5554", "shell", exit]])
    }

    @Test func failuresReachTheUserInPlainWords() async {
        let runner = FakeCommandRunner()
        runner.stub(where: { _ in true }, CommandResult(exitCode: 1, stdout: "", stderr: "Status bar overrides require iOS 13 or later."))
        await #expect(throws: CommandError.failed(
            command: "xcrun simctl status_bar UDID-1 clear", exitCode: 1,
            message: "Status bar overrides require iOS 13 or later.")) {
            try await IOSSimulatorController(runner: runner, xcrun: .fakeXcrun).resetStatusBar(on: iPhone)
        }
    }
}
