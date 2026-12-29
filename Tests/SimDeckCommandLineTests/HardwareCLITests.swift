import Foundation
import Testing
import SimDeckCore
@testable import SimDeckCommandLine

/// `simdeckctl biometrics ...` and `simdeckctl button <name>`.
@Suite struct HardwareCLITests {
    typealias F = CLIFixture

    func parse<A: CLIAction & Equatable>(_ arguments: [String], as type: A.Type) throws -> A {
        let action = try F.action(arguments)
        return try #require(action as? A, "\(arguments) parsed to \(action)")
    }

    @Test func biometricsParsing() throws {
        #expect(try parse(["biometrics", "match"], as: CLIBiometricsAction.self)
            == CLIBiometricsAction(step: .match(true, nil)))
        #expect(try parse(["biometrics", "nomatch", "face"], as: CLIBiometricsAction.self)
            == CLIBiometricsAction(step: .match(false, .faceID)))
        #expect(try parse(["biometrics", "Match", "Touch"], as: CLIBiometricsAction.self)
            == CLIBiometricsAction(step: .match(true, .touchID)))
        #expect(try parse(["biometrics", "enroll"], as: CLIBiometricsAction.self)
            == CLIBiometricsAction(step: .enroll(true)))
        #expect(try parse(["biometrics", "unenroll"], as: CLIBiometricsAction.self)
            == CLIBiometricsAction(step: .enroll(false)))
        #expect(try parse(["biometrics", "touch", "2"], as: CLIBiometricsAction.self)
            == CLIBiometricsAction(step: .touch(2)))
        #expect(F.usageMessage(["biometrics"]) != nil)
        #expect(F.usageMessage(["biometrics", "match", "eye"])?.contains("not \"eye\"") == true)
        #expect(F.usageMessage(["biometrics", "touch"]) != nil)
        #expect(F.usageMessage(["biometrics", "touch", "11"])?.contains("between 1 and 10") == true)
        #expect(F.usageMessage(["biometrics", "touch", "one"])?.contains("between 1 and 10") == true)
        #expect(F.usageMessage(["biometrics", "enroll", "now"]) != nil)
        #expect(F.usageMessage(["biometrics", "scan"])?.contains("not \"scan\"") == true)
    }

    @Test func buttonParsing() throws {
        #expect(try parse(["button", "home"], as: CLIButtonAction.self) == CLIButtonAction(button: .home))
        #expect(try parse(["button", "Volume-Up"], as: CLIButtonAction.self) == CLIButtonAction(button: .volumeUp))
        #expect(try parse(["button", "app-switcher"], as: CLIButtonAction.self) == CLIButtonAction(button: .appSwitcher))
        #expect(try parse(["button", "rotate-left"], as: CLIButtonAction.self) == CLIButtonAction(button: .rotateLeft))
        #expect(try parse(["button", "quick-settings"], as: CLIButtonAction.self)
            == CLIButtonAction(button: .quickSettings))
        #expect(F.usageMessage(["button", "selfie"])?.contains("no button called \"selfie\"") == true)
        #expect(F.usageMessage(["button"]) != nil)
        #expect(F.usageMessage(["button", "home", "back"]) != nil)
        // Every button has a distinct word.
        let words = HardwareButton.allCases.map(CLICommands.buttonWord)
        #expect(Set(words).count == words.count)
        #expect(CLICommands.buttonWord(.closePanels) == "close-panels")
    }

    @Test func matchOnIOSGuessesFaceIDFromTheModel() async {
        let runner = F.runner(ios: [F.iPhone])
        let post: [String] = ["simctl", "spawn", "AAAA-1111", "notifyutil", "-p", "com.apple.BiometricKit_Sim.pearl.match"]
        runner.stub(post, CommandResult())
        let result = await F.run(["biometrics", "match"], runner)
        #expect(result == CLIResult(exitCode: 0, stdout: "Sent a matching face (Face ID) to iPhone 16.\n"))
        #expect(F.actionCommands(runner) == [post])
    }

    @Test func enrollOnIOSSetsThenPosts() async {
        let runner = F.runner(ios: [F.iPhone])
        runner.stub(where: { $0.starts(with: ["simctl", "spawn"]) }, CommandResult())
        let result = await F.run(["biometrics", "enroll"], runner)
        #expect(result.exitCode == 0)
        let key = "com.apple.BiometricKit.enrollmentChanged"
        let expected: [[String]] = [
            ["simctl", "spawn", "AAAA-1111", "notifyutil", "-s", key, "1"],
            ["simctl", "spawn", "AAAA-1111", "notifyutil", "-p", key],
        ]
        #expect(F.actionCommands(runner) == expected)
    }

    @Test func touchOnAndroidTapsTheSensor() async {
        let runner = F.runner(android: [F.pixel])
        runner.stub(where: { $0.count > 3 && $0[2] == "emu" && $0[3] == "finger" }, CommandResult(stdout: "OK\n"))
        let result = await F.run(["biometrics", "touch", "1"], runner)
        #expect(result == CLIResult(exitCode: 0, stdout: "Touched the fingerprint sensor of Pixel 7 with finger 1.\n"))
        let expected: [[String]] = [
            ["-s", "emulator-5554", "emu", "finger", "touch", "1"],
            ["-s", "emulator-5554", "emu", "finger", "remove"],
        ]
        #expect(F.actionCommands(runner) == expected)
    }

    @Test func matchOnAndroidExplainsFingerNumbers() async {
        let runner = F.runner(android: [F.pixel])
        let result = await F.run(["biometrics", "match"], runner)
        #expect(result.exitCode == 1)
        #expect(result.stderr.contains("finger number"))
        #expect(F.actionCommands(runner).isEmpty)
    }

    @Test func buttonOnAndroidSendsTheKey() async {
        let runner = F.runner(android: [F.pixel])
        runner.stub(["-s", "emulator-5554", "shell", "input keyevent 26"], CommandResult())
        let result = await F.run(["button", "power"], runner)
        #expect(result == CLIResult(exitCode: 0, stdout: "Pressed Power on Pixel 7.\n"))
        #expect(F.actionCommands(runner) == [["-s", "emulator-5554", "shell", "input keyevent 26"]])
    }

    @Test func androidOnlyButtonOnIOSFails() async {
        let runner = F.runner(ios: [F.iPhone])
        let result = await F.run(["button", "back"], runner)
        #expect(result.exitCode == 1)
        #expect(result.stderr.contains("Back isn't something the iOS Simulator can press."))
        #expect(F.actionCommands(runner).isEmpty)
    }
}
