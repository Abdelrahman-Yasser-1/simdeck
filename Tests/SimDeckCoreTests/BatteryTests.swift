import Foundation
import Testing
@testable import SimDeckCore

@Suite struct BatteryTests {
    let android = Device(id: "emulator-5556", name: "Pixel 7", osVersion: "Android 14", platform: .android, apiLevel: 34)
    let iphone = Device(id: "ABC-123", name: "iPhone 16", osVersion: "iOS 18.2", platform: .ios)
    let prefix = ["-s", "emulator-5556", "emu"]

    private func okRunner() -> FakeCommandRunner {
        let runner = FakeCommandRunner()
        runner.stub(where: { $0.starts(with: ["-s", "emulator-5556", "emu"]) }, CommandResult(stdout: "OK\n"))
        return runner
    }

    @Test func everyPresetSendsTheExactCommands() async throws {
        let expected: [BatteryPreset: [[String]]] = [
            .lowBattery: [["power", "ac", "off"], ["power", "status", "discharging"], ["power", "capacity", "5"]],
            .charging: [["power", "ac", "on"], ["power", "status", "charging"], ["power", "capacity", "50"]],
            .full: [["power", "ac", "on"], ["power", "status", "full"], ["power", "capacity", "100"]],
            .noSignal: [["gsm", "signal-profile", "0"], ["gsm", "data", "off"], ["gsm", "voice", "off"]],
            .normal: [
                ["power", "ac", "on"], ["power", "status", "charging"], ["power", "capacity", "100"],
                ["gsm", "signal-profile", "4"], ["gsm", "data", "on"], ["gsm", "voice", "on"],
            ],
        ]
        #expect(expected.count == BatteryPreset.allCases.count)
        for (preset, lists) in expected {
            let runner = okRunner()
            let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
            try await controller.applyBatteryPreset(preset, on: android)
            #expect(runner.argumentLists == lists.map { prefix + $0 }, "preset \(preset)")
        }
    }

    @Test func singleControlsSendTheExactCommands() async throws {
        let runner = okRunner()
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        try await controller.setBatteryLevel(42, on: android)
        try await controller.setBatteryCharger(pluggedIn: false, on: android)
        try await controller.setBatteryCharger(pluggedIn: true, on: android)
        try await controller.setBatterySignal(profile: 2, on: android)
        try await controller.setBatteryCellState(.roaming, on: android)
        try await controller.setBatteryCellState(.denied, on: android)
        #expect(runner.argumentLists == [
            ["power", "capacity", "42"],
            ["power", "ac", "off"], ["power", "status", "discharging"],
            ["power", "ac", "on"], ["power", "status", "charging"],
            ["gsm", "signal-profile", "2"],
            ["gsm", "data", "roaming"], ["gsm", "voice", "roaming"],
            ["gsm", "data", "denied"], ["gsm", "voice", "denied"],
        ].map { prefix + $0 })
    }

    @Test func consoleValuesMatchTheDocs() {
        #expect(BatteryChargeStatus.allCases.map(\.rawValue) == ["unknown", "charging", "discharging", "not-charging", "full"])
        #expect(BatteryCellState.allCases.map(\.rawValue) == ["home", "roaming", "searching", "denied", "unregistered", "on", "off"])
        #expect(BatteryConsole.status(.notCharging) == ["power", "status", "not-charging"])
    }

    @Test func levelMustBe0To100() async throws {
        #expect(try BatteryConsole.capacity(0) == ["power", "capacity", "0"])
        #expect(try BatteryConsole.capacity(100) == ["power", "capacity", "100"])
        #expect(throws: CommandError.invalidInput("The battery level must be between 0 and 100%.")) {
            try BatteryConsole.capacity(101)
        }
        #expect(throws: CommandError.self) { try BatteryConsole.capacity(-1) }
        let runner = okRunner()
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        await #expect(throws: CommandError.self) { try await controller.setBatteryLevel(150, on: android) }
        #expect(runner.calls.isEmpty)
    }

    @Test func signalProfileMustBe0To4() async throws {
        #expect(try BatteryConsole.signalProfile(0) == ["gsm", "signal-profile", "0"])
        #expect(try BatteryConsole.signalProfile(4) == ["gsm", "signal-profile", "4"])
        #expect(throws: CommandError.invalidInput("The signal strength must be between 0 and 4 bars.")) {
            try BatteryConsole.signalProfile(5)
        }
        #expect(throws: CommandError.self) { try BatteryConsole.signalProfile(-1) }
        let runner = okRunner()
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        await #expect(throws: CommandError.self) { try await controller.setBatterySignal(profile: 9, on: android) }
        #expect(runner.calls.isEmpty)
        #expect(BatteryConsole.signalName(0) == "None")
        #expect(BatteryConsole.signalName(4) == "Great")
    }

    @Test func koStopsThePresetAndMentionsTheToken() async {
        let runner = okRunner()
        runner.stub(prefix + ["power", "status", "discharging"], CommandResult(exitCode: 0, stdout: "KO: unknown status\n"))
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        do {
            try await controller.applyBatteryPreset(.lowBattery, on: android)
            Issue.record("Expected an error")
        } catch {
            #expect(error.localizedDescription.contains("power status discharging"))
            #expect(error.localizedDescription.contains("unknown status"))
            #expect(error.localizedDescription.contains("~/.emulator_console_auth_token"))
        }
        #expect(runner.argumentLists == [prefix + ["power", "ac", "off"], prefix + ["power", "status", "discharging"]])
    }

    @Test func iosIsUnsupportedForEveryControl() async {
        let runner = FakeCommandRunner()
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        let unsupported = CommandError.unsupported(BatteryConsole.iosUnsupportedReason)
        await #expect(throws: unsupported) { try await controller.applyBatteryPreset(.lowBattery, on: iphone) }
        await #expect(throws: unsupported) { try await controller.setBatteryLevel(5, on: iphone) }
        await #expect(throws: unsupported) { try await controller.setBatteryCharger(pluggedIn: true, on: iphone) }
        await #expect(throws: unsupported) { try await controller.setBatterySignal(profile: 0, on: iphone) }
        await #expect(throws: unsupported) { try await controller.setBatteryCellState(.off, on: iphone) }
        #expect(runner.calls.isEmpty)
    }

    @Test func androidControllerRefusesAnIOSDevice() async {
        let runner = FakeCommandRunner()
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        await #expect(throws: CommandError.unsupported(BatteryConsole.iosUnsupportedReason)) {
            try await controller.applyBatteryPreset(.full, on: iphone)
        }
        #expect(runner.calls.isEmpty)
    }
}
