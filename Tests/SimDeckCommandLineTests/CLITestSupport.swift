import Foundation
import SimDeckCore
@testable import SimDeckCommandLine

/// Fixtures for running `simdeckctl` against a fake runner.
enum CLIFixture {
    static let xcrun = "/usr/bin/xcrun"
    static let adb = "/sdk/platform-tools/adb"

    static let iPhone = Device(id: "AAAA-1111", name: "iPhone 16", osVersion: "iOS 18.2", platform: .ios)
    static let iPad = Device(id: "BBBB-2222", name: "iPad Air", osVersion: "iOS 18.2", platform: .ios)
    static let pixel = Device(id: "emulator-5554", name: "Pixel 7", osVersion: "Android 14", platform: .android, apiLevel: 34)

    static let simctlList = ["simctl", "list", "devices", "booted", "-j"]
    static let adbList = ["devices", "-l"]

    /// A runner that reports these booted devices. Emulators answer their name and version.
    static func runner(ios: [Device] = [], android: [Device] = []) -> CLIFakeRunner {
        let runner = CLIFakeRunner()
        let entries = ios.map { #"{"udid":"\#($0.id)","name":"\#($0.name)","state":"Booted"}"# }
        let json = #"{"devices":{"com.apple.CoreSimulator.SimRuntime.iOS-18-2":[\#(entries.joined(separator: ","))]}}"#
        runner.stub(simctlList, CommandResult(stdout: json))
        var adbText = "List of devices attached\n"
        for device in android {
            adbText += "\(device.id)          device product:sdk_gphone64_arm64 model:sdk_gphone64_arm64 transport_id:1\n"
            runner.stub(["-s", device.id, "emu", "avd", "name"],
                        CommandResult(stdout: device.name.replacingOccurrences(of: " ", with: "_") + "\nOK\n"))
            runner.stub(["-s", device.id, "shell", "getprop ro.build.version.release; getprop ro.build.version.sdk"],
                        CommandResult(stdout: "14\n\(device.apiLevel ?? 34)\n"))
        }
        runner.stub(adbList, CommandResult(stdout: adbText))
        return runner
    }

    /// Finds xcrun and adb at the fixture paths, whatever machine runs the tests.
    static func environment(
        _ runner: CLIFakeRunner,
        tools: Set<String> = [xcrun, adb],
        currentDirectory: URL = URL(fileURLWithPath: "/tmp", isDirectory: true)
    ) -> CLIEnvironment {
        let locator = ToolLocator(
            environment: ["ANDROID_HOME": "/sdk"],
            homeDirectory: URL(fileURLWithPath: "/home/nobody"),
            isExecutable: { tools.contains($0) })
        return CLIEnvironment(
            runner: runner,
            locator: locator,
            currentDirectory: currentDirectory,
            now: { Date(timeIntervalSince1970: 1_798_540_860) }, // 2026-12-29 10:41 UTC
            timeZone: TimeZone(identifier: "UTC")!)
    }

    static func run(_ arguments: [String], _ runner: CLIFakeRunner, tools: Set<String> = [xcrun, adb],
                    currentDirectory: URL = URL(fileURLWithPath: "/tmp", isDirectory: true)) async -> CLIResult {
        await SimDeckCLI(environment: environment(runner, tools: tools, currentDirectory: currentDirectory)).run(arguments)
    }

    /// The commands sent after the device scan (which every device command starts with).
    static func actionCommands(_ runner: CLIFakeRunner) -> [[String]] {
        runner.argumentLists.filter { args in
            args != simctlList && args != adbList
                && !(args.count == 5 && args[2] == "emu" && args[3] == "avd" && args[4] == "name")
                && !(args.count == 4 && args[2] == "shell" && args[3].hasPrefix("getprop ro.build"))
        }
    }

    /// Parses a command line and returns its action, for parse tests.
    static func action(_ arguments: [String]) throws -> any CLIAction {
        try SimDeckCLI.parse(arguments).action
    }

    /// The usage message of a command line that should be refused.
    static func usageMessage(_ arguments: [String]) -> String? {
        do {
            _ = try SimDeckCLI.parse(arguments)
            return nil
        } catch let error as CLIError {
            guard case .usage(let message) = error else { return nil }
            return message
        } catch {
            return nil
        }
    }
}
