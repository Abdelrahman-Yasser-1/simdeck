import Foundation
import Testing
import SimDeckCore
@testable import SimDeckCommandLine

/// Whole runs against a fake runner: exit codes, what's printed, and the exact simctl/adb arguments.
@Suite struct CLIRunTests {
    typealias F = CLIFixture

    func json(_ text: String) throws -> [String: Any] {
        let object = try JSONSerialization.jsonObject(with: Data(text.utf8))
        return try #require(object as? [String: Any])
    }

    func makeTempFolder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("simdeckctl-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    // MARK: devices

    @Test func devicesPrintsOneTabSeparatedLinePerDevice() async {
        let runner = F.runner(ios: [F.iPhone], android: [F.pixel])
        let result = await F.run(["devices"], runner)
        #expect(result == CLIResult(
            exitCode: 0,
            stdout: "AAAA-1111\tios\tiOS 18.2\tiPhone 16\nemulator-5554\tandroid\tAndroid 14\tPixel 7\n"))
    }

    @Test func devicesAsJSON() async throws {
        let runner = F.runner(ios: [F.iPhone], android: [F.pixel])
        let result = await F.run(["devices", "--json"], runner)
        #expect(result.exitCode == 0)
        let root = try json(result.stdout)
        let devices = try #require(root["devices"] as? [[String: Any]])
        #expect(devices.count == 2)
        #expect(devices[1]["id"] as? String == "emulator-5554")
        #expect(devices[1]["platform"] as? String == "android")
        #expect(devices[1]["apiLevel"] as? Int == 34)
        #expect(devices[0]["apiLevel"] is NSNull)
        #expect((root["problems"] as? [String: Any])?.isEmpty == true)
    }

    @Test func devicesStillListsOnePlatformWhenTheOtherToolIsMissing() async {
        let runner = F.runner(ios: [F.iPhone])
        let result = await F.run(["devices"], runner, tools: [F.xcrun])
        #expect(result.exitCode == 0)
        #expect(result.stdout == "AAAA-1111\tios\tiOS 18.2\tiPhone 16\n")
        #expect(result.stderr.contains("adb wasn't found"))
        #expect(!runner.argumentLists.contains(F.adbList))
    }

    @Test func noToolsAtAllIsAFailure() async {
        let result = await F.run(["devices"], CLIFakeRunner(), tools: [])
        #expect(result.exitCode == 1)
        #expect(result.stderr.contains("xcrun wasn't found"))
        #expect(result.stderr.contains("adb wasn't found"))
    }

    @Test func aToolPathThatDoesntExistIsAFailure() async {
        let result = await F.run(["--adb", "/nope/adb", "devices"], F.runner(android: [F.pixel]))
        #expect(result == CLIResult(exitCode: 1, stderr: "simdeckctl: There's no program to run at /nope/adb (from --adb).\n"))
    }

    @Test func toolOverridesAreUsed() async {
        let runner = F.runner(android: [F.pixel])
        let result = await F.run(["--adb", "/opt/adb", "devices"], runner, tools: [F.xcrun, "/opt/adb"])
        #expect(result.exitCode == 0)
        #expect(runner.calls.contains { $0.executable.path == "/opt/adb" && $0.arguments == F.adbList })
    }

    // MARK: device choice

    @Test func severalBootedDevicesNeedDevice() async {
        let runner = F.runner(ios: [F.iPhone], android: [F.pixel])
        let result = await F.run(["appearance", "dark"], runner)
        #expect(result.exitCode == 1)
        #expect(result.stdout.isEmpty)
        #expect(result.stderr.contains("2 devices are booted. Pick one with --device"))
        #expect(F.actionCommands(runner).isEmpty)
    }

    @Test func noBootedDeviceIsAFailure() async {
        let result = await F.run(["screenshot"], F.runner())
        #expect(result.exitCode == 1)
        #expect(result.stderr.contains("No booted iOS simulator or Android emulator was found."))
    }

    // MARK: screenshot

    @Test func screenshotNamesTheFileAfterTheDeviceAndTime() async throws {
        let folder = try makeTempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let runner = F.runner(ios: [F.iPhone])
        let expected = folder.appendingPathComponent("SimDeck iPhone 16 2026-12-29 at 10.41.00.png").path
        runner.stub(["simctl", "io", "AAAA-1111", "screenshot", "--type=png", expected], CommandResult())
        let result = await F.run(["screenshot"], runner, currentDirectory: folder)
        #expect(result == CLIResult(exitCode: 0, stdout: expected + "\n"))
        #expect(F.actionCommands(runner) == [["simctl", "io", "AAAA-1111", "screenshot", "--type=png", expected]])
    }

    @Test func screenshotRelativePathAndMissingFolder() async throws {
        let folder = try makeTempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let runner = F.runner(ios: [F.iPhone])
        runner.stub(where: { $0.starts(with: ["simctl", "io"]) }, CommandResult())
        let ok = await F.run(["screenshot", "home.png"], runner, currentDirectory: folder)
        #expect(ok.stdout == folder.appendingPathComponent("home.png").path + "\n")

        let missing = await F.run(["screenshot", "nope/home.png"], runner, currentDirectory: folder)
        #expect(missing.exitCode == 1)
        #expect(missing.stderr.contains("doesn't exist"))
    }

    // MARK: open

    @Test func openOnAndroidAimsAtThePackage() async {
        let runner = F.runner(ios: [F.iPhone], android: [F.pixel])
        let line = "am start -W -a android.intent.action.VIEW -d 'myapp://home?id=1' com.example.app"
        runner.stub(["-s", "emulator-5554", "shell", line], CommandResult(stdout: "Starting: Intent { }\nStatus: ok\n"))
        let result = await F.run(["--device", "pixel 7", "open", "myapp://home?id=1", "--package", "com.example.app"], runner)
        #expect(result == CLIResult(exitCode: 0, stdout: "Opened myapp://home?id=1 on Pixel 7.\n"))
        #expect(F.actionCommands(runner) == [["-s", "emulator-5554", "shell", line]])
    }

    @Test func openOnIOSIgnoresThePackageWithANote() async {
        let runner = F.runner(ios: [F.iPhone])
        runner.stub(["simctl", "openurl", "AAAA-1111", "myapp://home"], CommandResult())
        let result = await F.run(["open", "myapp://home", "--package", "com.example.app"], runner)
        #expect(result.exitCode == 0)
        #expect(result.stderr.contains("--package only applies to Android"))
        #expect(F.actionCommands(runner) == [["simctl", "openurl", "AAAA-1111", "myapp://home"]])
    }

    // MARK: location and appearance

    @Test func locationOnAndroidSendsLongitudeFirst() async {
        let runner = F.runner(android: [F.pixel])
        runner.stub(["-s", "emulator-5554", "emu", "geo", "fix", "31.235700", "30.044400"], CommandResult(stdout: "OK\n"))
        let result = await F.run(["location", "set", "30.0444", "31.2357"], runner)
        #expect(result == CLIResult(exitCode: 0, stdout: "Set the location of Pixel 7 to 30.044400, 31.235700.\n"))
        #expect(F.actionCommands(runner) == [["-s", "emulator-5554", "emu", "geo", "fix", "31.235700", "30.044400"]])
    }

    @Test func clearingTheLocationOnAndroidExplainsWhyNot() async {
        let runner = F.runner(android: [F.pixel])
        let result = await F.run(["location", "clear"], runner)
        #expect(result.exitCode == 1)
        #expect(result.stderr.contains("no command to clear"))
        #expect(F.actionCommands(runner).isEmpty)
    }

    @Test func locationClearOnIOS() async {
        let runner = F.runner(ios: [F.iPhone])
        runner.stub(["simctl", "location", "AAAA-1111", "clear"], CommandResult())
        let result = await F.run(["location", "clear"], runner)
        #expect(result.exitCode == 0)
        #expect(F.actionCommands(runner) == [["simctl", "location", "AAAA-1111", "clear"]])
    }

    @Test func appearanceGetPrintsTheMode() async throws {
        let runner = F.runner(ios: [F.iPhone])
        runner.stub(["simctl", "ui", "AAAA-1111", "appearance"], CommandResult(stdout: "dark\n"))
        let plain = await F.run(["appearance", "get"], runner)
        #expect(plain == CLIResult(exitCode: 0, stdout: "dark\n"))
        let asJSON = await F.run(["appearance", "get", "--json"], runner)
        let root = try json(asJSON.stdout)
        #expect(root["appearance"] as? String == "dark")
        #expect(root["device"] as? String == "AAAA-1111")
    }

    @Test func appearanceSetOnAndroid() async {
        let runner = F.runner(android: [F.pixel])
        runner.stub(["-s", "emulator-5554", "shell", "cmd uimode night yes"], CommandResult(stdout: "Night mode: yes\n"))
        let result = await F.run(["appearance", "dark"], runner)
        #expect(result == CLIResult(exitCode: 0, stdout: "Pixel 7 is now in dark mode.\n"))
    }

    // MARK: SMS and clipboard

    @Test func smsOnAndroidSendsTheConsoleCommand() async {
        let runner = F.runner(android: [F.pixel])
        let expected = ["-s", "emulator-5554", "emu", "sms", "send", "5551234", "Your code is 123456"]
        runner.stub(expected, CommandResult(stdout: "OK\n"))
        let result = await F.run(["sms", "5551234", "Your", "code", "is", "123456"], runner)
        #expect(result == CLIResult(exitCode: 0, stdout: "Sent an SMS from 5551234 to Pixel 7.\n"))
        #expect(F.actionCommands(runner) == [expected])
    }

    @Test func smsOnIOSPointsToTheClipboard() async {
        let runner = F.runner(ios: [F.iPhone])
        let result = await F.run(["sms", "5551234", "hi"], runner)
        #expect(result.exitCode == 1)
        #expect(result.stderr.contains("can't receive an SMS"))
        #expect(result.stderr.contains("simdeckctl clipboard"))
        #expect(F.actionCommands(runner).isEmpty)
    }

    @Test func clipboardOnIOSSendsTheTextAsInput() async {
        let runner = F.runner(ios: [F.iPhone])
        runner.stub(["simctl", "pbcopy", "AAAA-1111"], CommandResult())
        let result = await F.run(["clipboard", "123456"], runner)
        #expect(result.exitCode == 0)
        let call = runner.calls.last
        #expect(call?.arguments == ["simctl", "pbcopy", "AAAA-1111"])
        #expect(call?.input == Data("123456".utf8))
    }

    @Test func clipboardOnAndroidPointsToSMS() async {
        let runner = F.runner(android: [F.pixel])
        let result = await F.run(["clipboard", "123456"], runner)
        #expect(result.exitCode == 1)
        #expect(result.stderr.contains("simdeckctl sms"))
    }

    // MARK: network and battery

    @Test func networkProfileOnAndroid() async {
        let runner = F.runner(android: [F.pixel])
        runner.stub(where: { $0.count > 3 && ($0[3] == "network" || $0[3].hasPrefix("svc")) }, CommandResult(stdout: "OK\n"))
        let result = await F.run(["network", "edge"], runner)
        #expect(result == CLIResult(exitCode: 0, stdout: "The network of Pixel 7 is now EDGE (2G).\n"))
        #expect(F.actionCommands(runner) == [
            ["-s", "emulator-5554", "emu", "network", "speed", "edge"],
            ["-s", "emulator-5554", "emu", "network", "delay", "edge"],
            ["-s", "emulator-5554", "shell", "svc wifi enable && svc data enable"],
        ])
    }

    @Test func networkOnIOSIsUnsupported() async {
        let result = await F.run(["network", "offline"], F.runner(ios: [F.iPhone]))
        #expect(result.exitCode == 1)
        #expect(result.stderr.contains("Network Link Conditioner"))
    }

    @Test func networkListNeedsNoDevice() async {
        let runner = CLIFakeRunner()
        let result = await F.run(["network", "list"], runner)
        #expect(result.exitCode == 0)
        #expect(result.stdout.hasPrefix("full\tFull speed\t"))
        #expect(runner.argumentLists.isEmpty)
    }

    @Test func batteryLevelAndCharger() async {
        let runner = F.runner(android: [F.pixel])
        runner.stub(where: { $0.count > 2 && $0[2] == "emu" && $0[3] == "power" }, CommandResult(stdout: "OK\n"))
        let result = await F.run(["battery", "20", "--charging"], runner)
        #expect(result == CLIResult(exitCode: 0, stdout: "Set the battery of Pixel 7 to 20%, charging.\n"))
        #expect(F.actionCommands(runner) == [
            ["-s", "emulator-5554", "emu", "power", "capacity", "20"],
            ["-s", "emulator-5554", "emu", "power", "ac", "on"],
            ["-s", "emulator-5554", "emu", "power", "status", "charging"],
        ])
    }

    @Test func consoleRefusalIsAFailure() async {
        let runner = F.runner(android: [F.pixel])
        runner.stub(["-s", "emulator-5554", "emu", "power", "capacity", "20"], CommandResult(stdout: "KO: authentication required\n"))
        let result = await F.run(["battery", "20"], runner)
        #expect(result.exitCode == 1)
        #expect(result.stderr.contains("emulator_console_auth_token"))
    }

    // MARK: app data

    @Test func dataDeleteWithoutYesRunsNothing() async {
        let runner = F.runner(android: [F.pixel])
        let result = await F.run(["data", "delete", "--app", "com.example.app"], runner)
        #expect(result.exitCode == 2)
        #expect(result.stderr.contains("Add --yes to go ahead"))
        #expect(runner.argumentLists.isEmpty)
    }

    @Test func dataDeleteOnAndroidRunsPmClear() async {
        let runner = F.runner(android: [F.pixel])
        runner.stub(["-s", "emulator-5554", "shell", "pm clear 'com.example.app'"], CommandResult(stdout: "Success\n"))
        let result = await F.run(["data", "delete", "--app", "com.example.app", "--yes"], runner)
        #expect(result == CLIResult(exitCode: 0, stdout: "Deleted all data of com.example.app on Pixel 7.\n"))
        #expect(F.actionCommands(runner) == [["-s", "emulator-5554", "shell", "pm clear 'com.example.app'"]])
    }

    @Test func cacheClearOnAndroid() async throws {
        let runner = F.runner(android: [F.pixel])
        runner.stub(where: { $0.count > 2 && $0[2] == "shell" && !$0[3].hasPrefix("getprop") }, CommandResult())
        let result = await F.run(["cache", "clear", "--app", "com.example.app", "--json"], runner)
        #expect(result.exitCode == 0)
        #expect(F.actionCommands(runner) == [
            ["-s", "emulator-5554", "shell", "am force-stop 'com.example.app'"],
            ["-s", "emulator-5554", "shell", "run-as 'com.example.app' sh -c 'rm -rf cache/* code_cache/*'"],
            ["-s", "emulator-5554", "shell", "rm -rf /sdcard/Android/data/com.example.app/cache/*"],
        ])
        let root = try json(result.stdout)
        #expect(root["app"] as? String == "com.example.app")
        #expect(root["clearedAreas"] as? [String] == ["cache", "code_cache", "shared storage cache"])
        #expect(root["bytesFreed"] is NSNull)
    }

    @Test func anInvalidAppIDIsRefusedBeforeAnyCommand() async {
        let runner = F.runner(android: [F.pixel])
        let result = await F.run(["cache", "clear", "--app", "com.example.my-app"], runner)
        #expect(result.exitCode == 1)
        #expect(result.stderr.contains("doesn't look like a valid Android app identifier"))
        #expect(F.actionCommands(runner).isEmpty)
    }

    // MARK: app info

    @Test func appInfoOnAndroid() async throws {
        let runner = F.runner(android: [F.pixel])
        let dumpsys = """
            Packages:
              Package [com.example.notes] (1a2b3c4):
                codePath=/data/app/~~abc==/com.example.notes-xyz==
                versionCode=42 minSdk=24 targetSdk=34
                versionName=1.4.2
                dataDir=/data/user/0/com.example.notes
                flags=[ DEBUGGABLE HAS_CODE ALLOW_CLEAR_USER_DATA ]
                firstInstallTime=2026-12-20 09:00:00
                lastUpdateTime=2026-12-28 17:30:12
            """
        runner.stub(["-s", "emulator-5554", "shell", "dumpsys package 'com.example.notes'"], CommandResult(stdout: dumpsys))
        let plain = await F.run(["appinfo", "--app", "com.example.notes"], runner)
        #expect(plain.exitCode == 0)
        #expect(plain.stdout == """
            app: com.example.notes
            version: 1.4.2
            build: 42
            minimumOS: API 24
            targetSDK: API 34
            dataFolder: /data/user/0/com.example.notes
            appLocation: /data/app/~~abc==/com.example.notes-xyz==
            installedAt: 2026-12-20 09:00:00
            updatedAt: 2026-12-28 17:30:12
            debuggable: yes

            """)
        let asJSON = try json(await F.run(["appinfo", "--app", "com.example.notes", "--json"], runner).stdout)
        #expect(asJSON["version"] as? String == "1.4.2")
        #expect(asJSON["debuggable"] as? Bool == true)
        #expect(asJSON["name"] is NSNull)
        #expect(asJSON["platform"] as? String == "android")
    }

    // MARK: snapshots

    @Test func snapshotListPrintsNameSizeAndDate() async throws {
        let runner = F.runner(android: [F.pixel])
        let list = """
            List of snapshots present on all disks:
            ID        TAG                 VM SIZE                DATE       VM CLOCK
            --        default_boot           741M 2026-12-29 09:12:44   00:03:12.517
            --        logged-in              702M 2026-12-29 10:41:07   00:05:01.002
            OK
            """
        runner.stub(["-s", "emulator-5554", "emu", "avd", "snapshot", "list"], CommandResult(stdout: list))
        let result = await F.run(["snapshot", "list"], runner)
        #expect(result.exitCode == 0)
        let lines = result.stdout.split(separator: "\n").map { $0.split(separator: "\t").map(String.init) }
        #expect(lines.map { $0.first } == ["default_boot", "logged-in"])
        #expect(lines.allSatisfy { $0.count == 3 })
        let root = try json(await F.run(["snapshot", "list", "--json"], runner).stdout)
        let snapshots = try #require(root["snapshots"] as? [[String: Any]])
        #expect(snapshots.first?["quickBoot"] as? Bool == true)
    }

    @Test func snapshotSaveWithoutANamePicksOne() async {
        let runner = F.runner(android: [F.pixel])
        let expected = ["-s", "emulator-5554", "emu", "avd", "snapshot", "save", "simdeck-2026-12-29-1041"]
        runner.stub(expected, CommandResult(stdout: "OK\n"))
        let result = await F.run(["snapshot", "save"], runner)
        #expect(result == CLIResult(exitCode: 0, stdout: "Saved the snapshot \"simdeck-2026-12-29-1041\" on Pixel 7.\n"))
        #expect(F.actionCommands(runner) == [expected])
    }

    @Test func snapshotsOnIOSAreUnsupported() async {
        let result = await F.run(["snapshot", "list"], F.runner(ios: [F.iPhone]))
        #expect(result.exitCode == 1)
        #expect(result.stderr.contains("simctl has no snapshot command"))
    }

    // MARK: help, version, usage

    @Test func helpAndVersionSucceed() async {
        let help = await F.run(["help"], CLIFakeRunner())
        #expect(help.exitCode == 0)
        #expect(help.stdout.contains("Commands:"))
        let commandHelp = await F.run(["sms", "--help"], CLIFakeRunner())
        #expect(commandHelp.stdout.hasPrefix("Usage:\n  simdeckctl sms <number> <text...>"))
        let version = await F.run(["--version"], CLIFakeRunner())
        #expect(version == CLIResult(exitCode: 0, stdout: "simdeckctl \(SimDeckCLI.version)\n"))
    }

    @Test func usageErrorsExitWithTwo() async {
        for arguments in [[], ["fly"], ["devices", "--colour"], ["open"], ["battery", "500"], ["sms", "5551234", "hi", "--yes"]] {
            let runner = CLIFakeRunner()
            let result = await F.run(arguments, runner)
            #expect(result.exitCode == 2, "\(arguments)")
            #expect(result.stdout.isEmpty)
            #expect(result.stderr.hasPrefix("simdeckctl: "))
            #expect(runner.argumentLists.isEmpty)
        }
    }

    @Test func plainMessagesBecomeJSONWithJSON() async throws {
        let runner = F.runner(android: [F.pixel])
        runner.stub(["-s", "emulator-5554", "shell", "pm clear 'com.example.app'"], CommandResult(stdout: "Success\n"))
        let result = await F.run(["data", "delete", "--app", "com.example.app", "--yes", "--json"], runner)
        let root = try json(result.stdout)
        #expect(root["message"] as? String == "Deleted all data of com.example.app on Pixel 7.")
        #expect(root["device"] as? String == "emulator-5554")
    }
}
