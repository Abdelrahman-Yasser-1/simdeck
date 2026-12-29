import Foundation
import Testing
import SimDeckCore
@testable import SimDeckCommandLine

/// `simdeckctl shake` and `simdeckctl shake dev-menu`.
@Suite struct ShakeCLITests {
    typealias F = CLIFixture

    func parse<A: CLIAction & Equatable>(_ arguments: [String], as type: A.Type) throws -> A {
        let action = try F.action(arguments)
        return try #require(action as? A, "\(arguments) parsed to \(action)")
    }

    @Test func parsing() throws {
        #expect(try parse(["shake"], as: CLIShakeAction.self) == CLIShakeAction(devMenu: false))
        #expect(try parse(["shake", "dev-menu"], as: CLIShakeAction.self) == CLIShakeAction(devMenu: true))
        #expect(try parse(["shake", "DEV-MENU"], as: CLIShakeAction.self) == CLIShakeAction(devMenu: true))
        #expect(F.usageMessage(["shake", "hard"])?.contains("not \"hard\"") == true)
        #expect(F.usageMessage(["shake", "dev-menu", "now"]) != nil)
        #expect(try parse(["shake", "--help"], as: CLIHelpAction.self) == CLIHelpAction(topic: "shake"))
    }

    @Test func shakeOnIOSPostsTheSimulatorShake() async {
        let runner = F.runner(ios: [F.iPhone])
        runner.stub(["simctl", "notify_post", "AAAA-1111", "com.apple.UIKit.SimulatorShake"], CommandResult())
        let result = await F.run(["shake"], runner)
        #expect(result == CLIResult(exitCode: 0, stdout: "Shook iPhone 16.\n"))
        #expect(F.actionCommands(runner) == [["simctl", "notify_post", "AAAA-1111", "com.apple.UIKit.SimulatorShake"]])
    }

    @Test func devMenuOnIOSShakesToo() async {
        let runner = F.runner(ios: [F.iPhone])
        runner.stub(["simctl", "notify_post", "AAAA-1111", "com.apple.UIKit.SimulatorShake"], CommandResult())
        let result = await F.run(["shake", "dev-menu"], runner)
        #expect(result.exitCode == 0)
        #expect(result.stdout == "Shook iPhone 16, which opens React Native's dev menu on iOS.\n")
    }

    @Test func shakeOnAndroidSwingsTheSensorAndRestoresIt() async {
        let runner = F.runner(android: [F.pixel])
        runner.stub(where: { $0.count > 3 && $0[2] == "emu" && $0[3] == "sensor" }, CommandResult(stdout: "OK\n"))
        runner.stub(["-s", "emulator-5554", "emu", "sensor", "get", "acceleration"],
                    CommandResult(stdout: "acceleration = 0:9.81:0\nOK\n"))
        let result = await F.run(["--device", "Pixel 7", "shake"], runner)
        #expect(result == CLIResult(exitCode: 0, stdout: "Shook Pixel 7.\n"))
        let set: [String] = ["-s", "emulator-5554", "emu", "sensor", "set", "acceleration"]
        let values: [String] = ["20:9.81:0", "-20:9.81:0", "20:9.81:0", "-20:9.81:0", "20:9.81:0", "-20:9.81:0", "0:9.81:0"]
        let expected: [[String]] = [["-s", "emulator-5554", "emu", "sensor", "get", "acceleration"]]
            + values.map { set + [$0] }
        #expect(F.actionCommands(runner) == expected)
    }

    @Test func devMenuOnAndroidPressesMenu() async {
        let runner = F.runner(android: [F.pixel])
        runner.stub(["-s", "emulator-5554", "shell", "input keyevent 82"], CommandResult())
        let result = await F.run(["shake", "dev-menu"], runner)
        #expect(result == CLIResult(
            exitCode: 0, stdout: "Pressed Menu on Pixel 7, which opens a React Native debug app's dev menu.\n"))
        #expect(F.actionCommands(runner) == [["-s", "emulator-5554", "shell", "input keyevent 82"]])
    }

    @Test func consoleRefusalIsAFailure() async {
        let runner = F.runner(android: [F.pixel])
        runner.stub(["-s", "emulator-5554", "emu", "sensor", "get", "acceleration"],
                    CommandResult(stdout: "KO: authentication required\n"))
        let result = await F.run(["shake"], runner)
        #expect(result.exitCode == 1)
        #expect(result.stderr.contains("The emulator refused the shake"))
    }
}
