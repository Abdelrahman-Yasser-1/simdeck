import Foundation
import Testing
@testable import SimDeckCore

@Suite struct ShakeTests {
    let android = Device(id: "emulator-5556", name: "Pixel 7", osVersion: "Android 14", platform: .android, apiLevel: 34)
    let iphone = Device(id: "ABC-123", name: "iPhone 16", osVersion: "iOS 18.2", platform: .ios)
    let emu = ["-s", "emulator-5556", "emu"]
    let getAcceleration = ["-s", "emulator-5556", "emu", "sensor", "get", "acceleration"]

    private func set(_ value: String) -> [String] {
        emu + ["sensor", "set", "acceleration", value]
    }

    /// Every console command answers OK; `sensor get` answers `resting`.
    private func emulatorRunner(resting: String = "acceleration = 0:9.81:0\nOK\n") -> FakeCommandRunner {
        let runner = FakeCommandRunner()
        runner.stub(where: { $0.starts(with: ["-s", "emulator-5556", "emu"]) }, CommandResult(stdout: "OK\n"))
        runner.stub(getAcceleration, CommandResult(stdout: resting))
        return runner
    }

    // MARK: iOS

    @Test func iosPostsTheSimulatorShakeNotification() async throws {
        let runner = FakeCommandRunner()
        runner.stub(["simctl", "notify_post", "ABC-123", "com.apple.UIKit.SimulatorShake"], CommandResult())
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        let message = try await controller.shake(iphone)
        #expect(message == "Shook iPhone 16")
        #expect(runner.argumentLists == [["simctl", "notify_post", "ABC-123", "com.apple.UIKit.SimulatorShake"]])
        #expect(runner.calls.first?.executable == .fakeXcrun)
    }

    @Test func iosDevMenuIsAShake() async throws {
        let runner = FakeCommandRunner()
        runner.stub(["simctl", "notify_post", "ABC-123", "com.apple.UIKit.SimulatorShake"], CommandResult())
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        let message = try await controller.openDevMenu(iphone)
        #expect(message.contains("dev menu"))
        #expect(runner.argumentLists == [["simctl", "notify_post", "ABC-123", "com.apple.UIKit.SimulatorShake"]])
    }

    @Test func iosShutDownSimulatorGetsAPlainError() async {
        let runner = FakeCommandRunner()
        runner.stub(["simctl", "notify_post", "ABC-123", "com.apple.UIKit.SimulatorShake"], CommandResult(
            exitCode: 149,
            stdout: "",
            stderr: "An error was encountered processing the command (domain=com.apple.CoreSimulator.SimError, code=405):\n"
                + "Unable to lookup in current state: Shutdown\n"))
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        await #expect(throws: CommandError.failed(
            command: "xcrun simctl notify_post ABC-123 com.apple.UIKit.SimulatorShake",
            exitCode: 149,
            message: "The simulator is shut down. Boot it first, then shake it.")) {
            _ = try await controller.shake(iphone)
        }
    }

    @Test func iosUnknownSimulatorGetsAPlainError() async {
        let runner = FakeCommandRunner()
        // What simctl printed for a UDID it doesn't know (exit code 148).
        runner.stub(where: { $0.first == "simctl" }, CommandResult(
            exitCode: 148, stdout: "", stderr: "Invalid device: 00000000-0000-0000-0000-000000000000\n"))
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        do {
            _ = try await controller.shake(iphone)
            Issue.record("expected an error")
        } catch {
            #expect(error.localizedDescription.hasPrefix("Simulator can't find this device any more."))
        }
    }

    @Test func iosOtherFailuresKeepSimctlsWords() async {
        let runner = FakeCommandRunner()
        runner.stub(where: { $0.first == "simctl" }, CommandResult(exitCode: 1, stdout: "", stderr: "Something odd\n"))
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        do {
            _ = try await controller.shake(iphone)
            Issue.record("expected an error")
        } catch {
            #expect(error.localizedDescription == "Couldn't shake the simulator: Something odd")
        }
    }

    @Test func iosControllerRefusesAnAndroidDevice() async {
        let runner = FakeCommandRunner()
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        await #expect(throws: CommandError.unsupported(ShakeSupport.notIOSReason)) {
            _ = try await controller.shake(android)
        }
        #expect(runner.argumentLists.isEmpty)
    }

    // MARK: Android

    @Test func androidSwingsTheAccelerometerAndPutsItBack() async throws {
        let runner = emulatorRunner()
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        let message = try await controller.shake(android, pause: .zero)
        #expect(message == "Shook Pixel 7")
        let values: [String] = ["20:9.81:0", "-20:9.81:0", "20:9.81:0", "-20:9.81:0", "20:9.81:0", "-20:9.81:0", "0:9.81:0"]
        let expected: [[String]] = [getAcceleration] + values.map { set($0) }
        #expect(runner.argumentLists == expected)
        #expect(runner.calls.allSatisfy { $0.executable == .fakeAdb })
    }

    @Test func androidRestoresTheValueItRead() async throws {
        let runner = emulatorRunner(resting: "acceleration = 0:9.77622:0.812417\nOK\n")
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        _ = try await controller.shake(android, pause: .zero)
        let lists = runner.argumentLists
        #expect(lists.count == 8)
        #expect(lists[1] == set("20:9.77622:0.812417"))
        #expect(lists[2] == set("-20:9.77622:0.812417"))
        #expect(lists.last == set("0:9.77622:0.812417"))
    }

    @Test func androidFallsBackToUprightWhenTheValueCantBeRead() async throws {
        let runner = emulatorRunner(resting: "OK\n")
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        _ = try await controller.shake(android, pause: .zero)
        #expect(runner.argumentLists.last == set("0:9.81:0"))
        #expect(runner.argumentLists[1] == set("20:9.81:0"))
    }

    @Test func androidShakeThroughTheProtocolWaitsBetweenSwings() async throws {
        let runner = emulatorRunner()
        let controller: any ShakeCapable = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        let clock = ContinuousClock()
        let start = clock.now
        _ = try await controller.shake(android)
        // Six swings with a pause between them and after the last one.
        #expect(clock.now - start >= ShakeSupport.swingPause * 5)
        #expect(runner.argumentLists.count == 8)
    }

    @Test func androidConsoleKOBecomesAPlainErrorAndStillRestores() async {
        let runner = emulatorRunner()
        runner.stub(set("-20:9.81:0"), CommandResult(stdout: "KO: bad sensor value\n"))
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        do {
            _ = try await controller.shake(android, pause: .zero)
            Issue.record("expected an error")
        } catch {
            #expect(error.localizedDescription.hasPrefix("The emulator refused the shake (bad sensor value)."))
        }
        // Stopped at the refused swing, then put the sensor back.
        #expect(runner.argumentLists == [getAcceleration, set("20:9.81:0"), set("-20:9.81:0"), set("0:9.81:0")])
    }

    @Test func androidKOOnTheFirstReadStopsBeforeAnySwing() async {
        let runner = FakeCommandRunner()
        runner.stub(getAcceleration, CommandResult(stdout: "KO: authentication required\n"))
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        do {
            _ = try await controller.shake(android, pause: .zero)
            Issue.record("expected an error")
        } catch {
            #expect(error.localizedDescription.contains("authentication required"))
            #expect(error.localizedDescription.contains("emulator_console_auth_token"))
        }
        #expect(runner.argumentLists == [getAcceleration])
    }

    @Test func androidAdbFailureIsPlain() async {
        let runner = FakeCommandRunner()
        runner.stub(getAcceleration, CommandResult(exitCode: 1, stdout: "", stderr: "error: device offline\n"))
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        do {
            _ = try await controller.shake(android, pause: .zero)
            Issue.record("expected an error")
        } catch {
            #expect(error.localizedDescription == "Couldn't shake the emulator: error: device offline")
        }
    }

    @Test func androidDevMenuPressesTheMenuKey() async throws {
        let runner = FakeCommandRunner()
        runner.stub(["-s", "emulator-5556", "shell", "input keyevent 82"], CommandResult())
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        let message = try await controller.openDevMenu(android)
        #expect(message.contains("dev menu"))
        #expect(runner.argumentLists == [["-s", "emulator-5556", "shell", "input keyevent 82"]])
    }

    @Test func androidDevMenuFailureIsPlain() async {
        let runner = FakeCommandRunner()
        runner.stub(where: { _ in true }, CommandResult(exitCode: 1, stdout: "", stderr: "error: closed\n"))
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        do {
            _ = try await controller.openDevMenu(android)
            Issue.record("expected an error")
        } catch {
            #expect(error.localizedDescription == "Couldn't press the Menu key on the emulator: error: closed")
        }
    }

    @Test func androidControllerRefusesAnIOSDevice() async {
        let runner = FakeCommandRunner()
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        await #expect(throws: CommandError.unsupported(ShakeSupport.notAndroidReason)) {
            _ = try await controller.shake(iphone)
        }
        await #expect(throws: CommandError.unsupported(ShakeSupport.notAndroidReason)) {
            _ = try await controller.openDevMenu(iphone)
        }
        #expect(runner.argumentLists.isEmpty)
    }

    // MARK: Parsing

    @Test func parsesTheConsolesAccelerationReply() {
        #expect(ShakeSupport.parseRestingAcceleration("acceleration = 0:9.81:0\nOK\n") == "0:9.81:0")
        #expect(ShakeSupport.parseRestingAcceleration("acceleration = 0:9.77622:0.812417\r\nOK\r\n") == "0:9.77622:0.812417")
        #expect(ShakeSupport.parseRestingAcceleration("0:9.81:0\nOK") == "0:9.81:0")
        #expect(ShakeSupport.parseRestingAcceleration("-1.5:2:-3e-2\n") == "-1.5:2:-3e-2")
        #expect(ShakeSupport.parseRestingAcceleration("OK\n") == nil)
        #expect(ShakeSupport.parseRestingAcceleration("acceleration = 1:2\nOK") == nil)
        #expect(ShakeSupport.parseRestingAcceleration("acceleration = a:b:c") == nil)
        #expect(ShakeSupport.parseRestingAcceleration("acceleration = nan:1:2") == nil)
        #expect(ShakeSupport.parseRestingAcceleration("") == nil)
    }

    @Test func swingsAlternateSidewaysAndKeepGravity() {
        let swings = ShakeSupport.swings(around: "0:9.81:0")
        #expect(swings == ["20:9.81:0", "-20:9.81:0", "20:9.81:0", "-20:9.81:0", "20:9.81:0", "-20:9.81:0"])
        #expect(ShakeSupport.swings(around: "garbage") == swings)
        #expect(ShakeSupport.swingCount >= 4)
        // Above React Native's 1.33 g threshold.
        #expect(Double(ShakeSupport.swingForce) > 9.80665 * 1.33)
    }
}
