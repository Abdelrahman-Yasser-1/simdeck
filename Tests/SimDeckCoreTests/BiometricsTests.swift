import Foundation
import Testing
@testable import SimDeckCore

@Suite struct BiometricsTests {
    let iphone = Device(id: "ABC-123", name: "iPhone 16 Pro", osVersion: "iOS 26.0", platform: .ios)
    let android = Device(id: "emulator-5554", name: "Pixel 8", osVersion: "Android 14", platform: .android, apiLevel: 34)

    private func iosRunner() -> FakeCommandRunner {
        let runner = FakeCommandRunner()
        runner.stub(where: { $0.first == "simctl" }, CommandResult(stdout: ""))
        return runner
    }

    private func androidRunner(_ output: String = "OK\n") -> FakeCommandRunner {
        let runner = FakeCommandRunner()
        runner.stub(where: { $0.starts(with: ["-s", "emulator-5554", "emu"]) }, CommandResult(stdout: output))
        return runner
    }

    @Test func enrollmentSetsThenPostsTheNotification() async throws {
        let runner = iosRunner()
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        try await controller.setBiometricEnrollment(true, on: iphone)
        try await controller.setBiometricEnrollment(false, on: iphone)
        let key = "com.apple.BiometricKit.enrollmentChanged"
        #expect(runner.argumentLists == [
            ["simctl", "spawn", "ABC-123", "notifyutil", "-s", key, "1"],
            ["simctl", "spawn", "ABC-123", "notifyutil", "-p", key],
            ["simctl", "spawn", "ABC-123", "notifyutil", "-s", key, "0"],
            ["simctl", "spawn", "ABC-123", "notifyutil", "-p", key],
        ])
        #expect(runner.calls.allSatisfy { $0.executable == .fakeXcrun })
    }

    @Test func matchAndNoMatchPostTheSimulatorNotifications() async throws {
        let runner = iosRunner()
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        try await controller.sendBiometricMatch(true, kind: .faceID, on: iphone)
        try await controller.sendBiometricMatch(false, kind: .faceID, on: iphone)
        try await controller.sendBiometricMatch(true, kind: .touchID, on: iphone)
        try await controller.sendBiometricMatch(false, kind: .touchID, on: iphone)
        let post: [String] = ["simctl", "spawn", "ABC-123", "notifyutil", "-p"]
        let names: [String] = [
            "com.apple.BiometricKit_Sim.pearl.match",
            "com.apple.BiometricKit_Sim.pearl.nomatch",
            "com.apple.BiometricKit_Sim.fingerTouch.match",
            "com.apple.BiometricKit_Sim.fingerTouch.nomatch",
        ]
        let expected: [[String]] = names.map { post + [$0] }
        #expect(runner.argumentLists == expected)
    }

    @Test func iosFailureIsShownInPlainWords() async throws {
        let runner = FakeCommandRunner()
        runner.stub(where: { $0.first == "simctl" },
                    CommandResult(exitCode: 148, stdout: "", stderr: "Invalid device: ABC-123"))
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        do {
            try await controller.sendBiometricMatch(true, kind: .faceID, on: iphone)
            Issue.record("expected an error")
        } catch let error as CommandError {
            #expect(error.localizedDescription == "Couldn't send a matching face: Invalid device: ABC-123")
        }
        await #expect(throws: CommandError.self) { try await controller.setBiometricEnrollment(true, on: iphone) }
        // Enrollment stops after the first failing command.
        #expect(runner.argumentLists.count == 2)
    }

    @Test func iosHasNoFingerNumbers() async throws {
        let runner = iosRunner()
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        await #expect(throws: CommandError.unsupported(BiometricsSupport.iosFingerUnsupported)) {
            try await controller.touchFingerprint(finger: 1, on: iphone)
        }
        #expect(runner.calls.isEmpty)
    }

    @Test func androidTouchesTheSensorWithTheFingerNumber() async throws {
        let runner = androidRunner()
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        try await controller.touchFingerprint(finger: 1, on: android)
        try await controller.touchFingerprint(finger: 2, on: android)
        try await controller.touchFingerprint(finger: 10, on: android)
        let emu: [String] = ["-s", "emulator-5554", "emu", "finger"]
        let expected: [[String]] = [
            emu + ["touch", "1"], emu + ["remove"],
            emu + ["touch", "2"], emu + ["remove"],
            emu + ["touch", "10"], emu + ["remove"],
        ]
        #expect(runner.argumentLists == expected)
    }

    @Test func fingerNumberMustBe1To10() async throws {
        #expect(try BiometricsSupport.fingerTouch(1) == ["finger", "touch", "1"])
        #expect(try BiometricsSupport.fingerTouch(10) == ["finger", "touch", "10"])
        #expect(throws: CommandError.invalidInput("The finger number must be between 1 and 10.")) {
            try BiometricsSupport.fingerTouch(0)
        }
        #expect(throws: CommandError.self) { try BiometricsSupport.fingerTouch(11) }
        let runner = androidRunner()
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        await #expect(throws: CommandError.self) { try await controller.touchFingerprint(finger: 11, on: android) }
        #expect(runner.calls.isEmpty)
    }

    @Test func androidConsoleKOIsAnError() async throws {
        let runner = androidRunner("KO: bad finger id\n")
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        do {
            try await controller.touchFingerprint(finger: 3, on: android)
            Issue.record("expected an error")
        } catch let error as CommandError {
            #expect(error.localizedDescription.contains("The emulator refused \"finger touch 3\" (bad finger id)."))
        }
        // A refused touch doesn't go on to lift the finger.
        #expect(runner.argumentLists.count == 1)
    }

    @Test func androidCantEnrollOrMatchByCommand() async throws {
        let runner = androidRunner()
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        await #expect(throws: CommandError.unsupported(BiometricsSupport.androidEnrollmentUnsupported)) {
            try await controller.setBiometricEnrollment(true, on: android)
        }
        await #expect(throws: CommandError.unsupported(BiometricsSupport.androidMatchUnsupported)) {
            try await controller.sendBiometricMatch(true, kind: .touchID, on: android)
        }
        #expect(runner.calls.isEmpty)
    }

    @Test func kindIsGuessedFromTheModel() {
        #expect(BiometricKind.guess(forDeviceName: "iPhone 16 Pro") == .faceID)
        #expect(BiometricKind.guess(forDeviceName: "iPhone 17") == .faceID)
        #expect(BiometricKind.guess(forDeviceName: "iPhone 16e") == .faceID)
        #expect(BiometricKind.guess(forDeviceName: "iPhone SE (3rd generation)") == .touchID)
        #expect(BiometricKind.guess(forDeviceName: "iPhone 8 Plus") == .touchID)
        #expect(BiometricKind.guess(forDeviceName: "iPad Air 11-inch (M2)") == .touchID)
        #expect(BiometricKind.guess(forDeviceName: "iPad mini (A17 Pro)") == .touchID)
        #expect(BiometricKind.guess(forDeviceName: "iPad Pro 13-inch (M4)") == .faceID)
        #expect(BiometricKind.faceID.displayName == "Face ID")
        #expect(BiometricKind.touchID.displayName == "Touch ID")
    }
}
