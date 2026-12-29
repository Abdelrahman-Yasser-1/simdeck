import Foundation
import Testing
@testable import SimDeckCore

@Suite struct HardwareButtonsTests {
    let iphone = Device(id: "ABC-123", name: "iPhone 16 Pro", osVersion: "iOS 26.0", platform: .ios)
    let android = Device(id: "emulator-5554", name: "Pixel 8", osVersion: "Android 14", platform: .android, apiLevel: 34)

    private func androidRunner(console: String = "OK\n") -> FakeCommandRunner {
        let runner = FakeCommandRunner()
        runner.stub(where: { $0.starts(with: ["-s", "emulator-5554", "shell"]) }, CommandResult(stdout: ""))
        runner.stub(where: { $0.starts(with: ["-s", "emulator-5554", "emu"]) }, CommandResult(stdout: console))
        return runner
    }

    @Test func androidButtonsSendTheExactCommands() async throws {
        let expected: [HardwareButton: [String]] = [
            .home: ["shell", "input keyevent 3"],
            .back: ["shell", "input keyevent 4"],
            .appSwitcher: ["shell", "input keyevent 187"],
            .power: ["shell", "input keyevent 26"],
            .volumeUp: ["shell", "input keyevent 24"],
            .volumeDown: ["shell", "input keyevent 25"],
            .rotate: ["emu", "rotate"],
            .notifications: ["shell", "cmd statusbar expand-notifications"],
            .quickSettings: ["shell", "cmd statusbar expand-settings"],
            .closePanels: ["shell", "cmd statusbar collapse"],
        ]
        #expect(Set(expected.keys) == Set(HardwareButtonsSupport.androidButtons))
        for (button, arguments) in expected {
            let runner = androidRunner()
            let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
            try await controller.pressHardwareButton(button, on: android)
            #expect(runner.argumentLists == [["-s", "emulator-5554"] + arguments], "button \(button)")
        }
    }

    @Test func eachPlatformListsOnlyWhatItSupports() {
        let ios = IOSSimulatorController(runner: FakeCommandRunner(), xcrun: .fakeXcrun)
        let droid = AndroidEmulatorController(runner: FakeCommandRunner(), adb: .fakeAdb)
        #expect(ios.supportedHardwareButtons == [
            .home, .lock, .appSwitcher, .volumeUp, .volumeDown, .rotateLeft, .rotateRight,
        ])
        #expect(droid.supportedHardwareButtons == [
            .home, .back, .appSwitcher, .power, .volumeUp, .volumeDown, .rotate,
            .notifications, .quickSettings, .closePanels,
        ])
        #expect(HardwareButtonsSupport.buttons(for: .ios) == ios.supportedHardwareButtons)
        #expect(HardwareButtonsSupport.buttons(for: .android) == droid.supportedHardwareButtons)
        for button in HardwareButton.allCases {
            #expect(!button.displayName.isEmpty && !button.systemImage.isEmpty && !button.detail.isEmpty)
        }
    }

    @Test func unsupportedButtonsThrowWithoutRunningAnything() async throws {
        let runner = androidRunner()
        let droid = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        for button in [HardwareButton.lock, .rotateLeft, .rotateRight] {
            await #expect(throws: CommandError.self) { try await droid.pressHardwareButton(button, on: android) }
        }
        let iosRunner = FakeCommandRunner()
        let ios = IOSSimulatorController(runner: iosRunner, xcrun: .fakeXcrun)
        for button in [HardwareButton.back, .power, .rotate, .notifications, .quickSettings, .closePanels] {
            do {
                try await ios.pressHardwareButton(button, on: iphone)
                Issue.record("expected \(button) to be unsupported")
            } catch let error as CommandError {
                guard case .unsupported = error else {
                    Issue.record("expected unsupported, got \(error)")
                    continue
                }
            }
        }
        #expect(runner.calls.isEmpty)
        #expect(iosRunner.calls.isEmpty)
    }

    @Test func androidRotateKOIsAnError() async throws {
        let runner = androidRunner(console: "KO: unknown command\n")
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        do {
            try await controller.pressHardwareButton(.rotate, on: android)
            Issue.record("expected an error")
        } catch let error as CommandError {
            #expect(error.localizedDescription.contains("The emulator refused \"rotate\" (unknown command)."))
        }
    }

    @Test func androidShellFailureIsShownInPlainWords() async throws {
        let runner = FakeCommandRunner()
        runner.stub(where: { $0.starts(with: ["-s", "emulator-5554", "shell"]) },
                    CommandResult(exitCode: 1, stdout: "", stderr: "error: device offline"))
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        do {
            try await controller.pressHardwareButton(.home, on: android)
            Issue.record("expected an error")
        } catch let error as CommandError {
            #expect(error.localizedDescription == "Couldn't press Home: error: device offline")
        }
    }

    @Test func iosPressesTheSimulatorMenuItemWithValuesAsArguments() async throws {
        let runner = FakeCommandRunner()
        runner.stub(where: { _ in true }, CommandResult(stdout: ""))
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        let tricky = Device(id: "ABC-123", name: "My \"Test\" phone & co", osVersion: "iOS 26.0", platform: .ios)
        try await controller.pressHardwareButton(.home, on: iphone)
        try await controller.pressHardwareButton(.lock, on: iphone)
        try await controller.pressHardwareButton(.rotateLeft, on: iphone)
        try await controller.pressHardwareButton(.rotateRight, on: tricky)
        try await controller.pressHardwareButton(.appSwitcher, on: iphone)
        try await controller.pressHardwareButton(.volumeUp, on: iphone)
        try await controller.pressHardwareButton(.volumeDown, on: iphone)
        let script: [String] = HardwareButtonsSupport.iosScriptLines.flatMap { ["-e", $0] }
        let tails: [[String]] = [
            ["iPhone 16 Pro", "Device", "Home"],
            ["iPhone 16 Pro", "Device", "Lock"],
            ["iPhone 16 Pro", "Device", "Rotate Left"],
            ["My \"Test\" phone & co", "Device", "Rotate Right"],
            ["iPhone 16 Pro", "Device", "App Switcher"],
            ["iPhone 16 Pro", "I/O", "Increase Volume"],
            ["iPhone 16 Pro", "I/O", "Decrease Volume"],
        ]
        let expected: [[String]] = tails.map { script + $0 }
        #expect(runner.argumentLists == expected)
        #expect(runner.calls.allSatisfy { $0.executable.path == "/usr/bin/osascript" })
        // The window is matched by its exact name or "<name> – <OS>", so "iPhone 16" can't pick "iPhone 16 Pro".
        #expect(HardwareButtonsSupport.iosScriptLines.contains("set matches to (every window whose name is deviceName)"))
        #expect(HardwareButtonsSupport.iosScriptLines.contains { $0.contains("(deviceName & \" \u{2013} \")") })
        // The device name never ends up inside the script's text.
        #expect(!HardwareButtonsSupport.iosScriptLines.joined().contains("iPhone"))
    }

    @Test func iosFailuresAreExplained() async throws {
        let cases: [(String, String)] = [
            ("execution error: System Events got an error: osascript is not allowed assistive access. (-25211)",
             HardwareButtonsSupport.iosAccessibilityHelp),
            ("execution error: Not authorized to send Apple events to System Events. (-1743)",
             HardwareButtonsSupport.iosAutomationHelp),
            ("execution error: Simulator isn't open. (1001)",
             "The Simulator app isn't open. Open it to use the hardware buttons."),
            ("execution error: No window. (1002)",
             "Couldn't find the Simulator window for iPhone 16 Pro. Show it in the Simulator app (Window menu) and try again."),
            ("execution error: System Events got an error: Can't get menu item \"Lock\". (-1728)",
             "The Simulator app has no \"Lock\" menu item in this Xcode version."),
        ]
        for (stderr, message) in cases {
            let runner = FakeCommandRunner()
            runner.stub(where: { _ in true }, CommandResult(exitCode: 1, stdout: "", stderr: stderr))
            let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
            do {
                try await controller.pressHardwareButton(.lock, on: iphone)
                Issue.record("expected an error for \(stderr)")
            } catch let error as CommandError {
                #expect(error.localizedDescription == message)
            }
        }
    }
}
