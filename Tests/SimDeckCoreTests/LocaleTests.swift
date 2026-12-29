import Foundation
import Testing
@testable import SimDeckCore

@Suite struct LocaleTests {
    let udid = "1111-2222"
    let serial = "emulator-5554"

    private func iosDevice() -> Device {
        Device(id: udid, name: "iPhone 16", osVersion: "iOS 18.2", platform: .ios)
    }

    private func androidDevice(api: Int? = 34) -> Device {
        Device(id: serial, name: "Pixel 8", osVersion: "Android 14", platform: .android, apiLevel: api)
    }

    private func shellArgs(_ line: String) -> [String] { ["-s", serial, "shell", line] }

    // MARK: Codes

    @Test func parsesAndNormalizesCodes() throws {
        #expect(try AppLocaleCode.parse("ar-EG") == AppLocaleCode(language: "ar", region: "EG"))
        #expect(try AppLocaleCode.parse(" ar_eg ") == AppLocaleCode(language: "ar", region: "EG"))
        #expect(try AppLocaleCode.parse("ZH-hans-cn") == AppLocaleCode(language: "zh", script: "Hans", region: "CN"))
        #expect(try AppLocaleCode.parse("es-419") == AppLocaleCode(language: "es", region: "419"))
        #expect(try AppLocaleCode.parse("fil") == AppLocaleCode(language: "fil"))
        #expect(try AppLocaleCode.parse("sr-Latn") == AppLocaleCode(language: "sr", script: "Latn"))
    }

    @Test(arguments: ["", "a", "arab", "ar-E", "ar-EGY", "ar-12", "ar-EG-x", "ar-Latn-EG-1",
                      "ar EG", "ar-EG; reboot", "ar'EG", "(ar)", "ar--EG", "عر", "ar-EG\n"])
    func rejectsBadCodes(_ raw: String) {
        // "ar-EG\n" is trimmed and valid; everything else must fail.
        if raw == "ar-EG\n" {
            #expect((try? AppLocaleCode.parse(raw)) == AppLocaleCode(language: "ar", region: "EG"))
        } else {
            #expect(throws: CommandError.self) { try AppLocaleCode.parse(raw) }
        }
    }

    @Test func separateRegionWins() throws {
        #expect(try AppLocaleCode.make(language: "en-US", region: "gb").languageTag == "en-GB")
        #expect(try AppLocaleCode.make(language: "ar", region: nil).languageTag == "ar")
        #expect(try AppLocaleCode.make(language: "ar", region: "  ").languageTag == "ar")
        #expect(throws: CommandError.self) { try AppLocaleCode.make(language: "ar", region: "EGY") }
        #expect(throws: CommandError.self) { try AppLocaleCode.make(language: "ar", region: "E;G") }
    }

    @Test func formsAppleLocaleAndTag() throws {
        let chinese = try AppLocaleCode.parse("zh-Hans-CN")
        #expect(chinese.languageTag == "zh-Hans-CN")
        #expect(chinese.appleLocale == "zh_Hans_CN")
        #expect(try AppLocaleCode.parse("ar-EG").appleLocale == "ar_EG")
        #expect(try AppLocaleCode.parse("ar").appleLocale == nil)
    }

    @Test func knowsRightToLeft() throws {
        #expect(try AppLocaleCode.parse("ar-EG").isRightToLeft)
        #expect(try AppLocaleCode.parse("fa").isRightToLeft)
        #expect(try AppLocaleCode.parse("pa-Arab").isRightToLeft)
        #expect(!(try AppLocaleCode.parse("en-US").isRightToLeft))
        #expect(!(try AppLocaleCode.parse("ja").isRightToLeft))
    }

    @Test func presetsAreValidAndMarkRTL() throws {
        #expect(AppLocalePreset.all.count == 12)
        #expect(Set(AppLocalePreset.all.map(\.id)).count == AppLocalePreset.all.count)
        for preset in AppLocalePreset.all {
            #expect(try AppLocaleCode.make(language: preset.language, region: preset.region) == preset.code)
        }
        let rtl = AppLocalePreset.all.filter(\.isRightToLeft).map(\.id)
        #expect(rtl == ["ar-EG", "ar-SA", "he-IL", "ur-PK"])
        #expect(AppLocalePreset.all.map(\.id).contains("zh-Hans-CN"))
    }

    // MARK: iOS

    @Test func iosRelaunchesWithLaunchArguments() async throws {
        let runner = FakeCommandRunner()
        runner.stub(["simctl", "terminate", udid, "com.example.App"], CommandResult())
        runner.stub(["simctl", "launch", udid, "com.example.App", "-AppleLanguages", "(ar-EG)", "-AppleLocale", "ar_EG"],
                    CommandResult(stdout: "com.example.App: 4242\n"))
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        try await controller.relaunch(app: "com.example.App", language: "ar", region: "EG", on: iosDevice())
        #expect(runner.argumentLists == [
            ["simctl", "terminate", udid, "com.example.App"],
            ["simctl", "launch", udid, "com.example.App", "-AppleLanguages", "(ar-EG)", "-AppleLocale", "ar_EG"],
        ])
        #expect(runner.calls.allSatisfy { $0.executable == .fakeXcrun })
    }

    @Test func iosWithoutRegionSendsOnlyTheLanguage() async throws {
        let runner = FakeCommandRunner()
        runner.stub(where: { $0.first == "simctl" }, CommandResult())
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        try await controller.relaunch(app: "com.example.App", language: "zh-Hans", region: nil, on: iosDevice())
        #expect(runner.argumentLists.last == ["simctl", "launch", udid, "com.example.App", "-AppleLanguages", "(zh-Hans)"])
    }

    @Test func iosIgnoresTerminateFailure() async throws {
        let runner = FakeCommandRunner()
        runner.stub(["simctl", "terminate", udid, "com.example.App"],
                    CommandResult(exitCode: 3, stdout: "", stderr: "found nothing to terminate"))
        runner.stub(["simctl", "launch", udid, "com.example.App"], CommandResult(stdout: "com.example.App: 1\n"))
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        try await controller.resetAppLocale(app: "com.example.App", on: iosDevice())
        #expect(runner.argumentLists == [
            ["simctl", "terminate", udid, "com.example.App"],
            ["simctl", "launch", udid, "com.example.App"],
        ])
    }

    @Test func iosExplainsMissingApp() async {
        let runner = FakeCommandRunner()
        runner.stub(["simctl", "terminate", udid, "com.example.App"], CommandResult())
        runner.stub(where: { $0.starts(with: ["simctl", "launch"]) },
                    CommandResult(exitCode: 4, stdout: "", stderr: "An error was encountered processing the command (domain=FBSOpenApplicationErrorDomain, code=4)"))
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        do {
            try await controller.relaunch(app: "com.example.App", language: "ar", region: "EG", on: iosDevice())
            Issue.record("expected an error")
        } catch {
            #expect(error.localizedDescription == "Couldn't open com.example.App. Is it installed on this simulator?")
        }
    }

    @Test func iosRejectsBadInputBeforeRunning() async {
        let runner = FakeCommandRunner()
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        await #expect(throws: CommandError.self) {
            try await controller.relaunch(app: "com.example.App", language: "ar)(-x", region: nil, on: iosDevice())
        }
        await #expect(throws: CommandError.self) {
            try await controller.relaunch(app: "com.example;App", language: "ar", region: nil, on: iosDevice())
        }
        #expect(runner.argumentLists.isEmpty)
    }

    // MARK: Android

    private func stubAndroidLaunch(_ runner: FakeCommandRunner, package: String = "com.example.app") {
        runner.stub(shellArgs("am force-stop '\(package)'"), CommandResult())
        runner.stub(shellArgs(AppLocaleCommands.androidResolveLine(package: package)),
                    CommandResult(stdout: "priority=0 preferredOrder=0 match=0x108000 specificIndex=-1 isDefault=true\n\(package)/.MainActivity\n"))
        runner.stub(shellArgs("am start -n '\(package)/.MainActivity'"),
                    CommandResult(stdout: "Starting: Intent { cmp=\(package)/.MainActivity }\n"))
    }

    @Test func androidSetsPerAppLocaleAndRelaunches() async throws {
        let runner = FakeCommandRunner()
        runner.stub(shellArgs("cmd locale set-app-locales 'com.example.app' --locales 'ar-EG'"), CommandResult())
        stubAndroidLaunch(runner)
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        try await controller.relaunch(app: "com.example.app", language: "ar", region: "EG", on: androidDevice())
        #expect(runner.argumentLists == [
            shellArgs("cmd locale set-app-locales 'com.example.app' --locales 'ar-EG'"),
            shellArgs("am force-stop 'com.example.app'"),
            shellArgs("cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.LAUNCHER 'com.example.app'"),
            shellArgs("am start -n 'com.example.app/.MainActivity'"),
        ])
    }

    @Test func androidResetLeavesOutLocales() async throws {
        let runner = FakeCommandRunner()
        runner.stub(shellArgs("cmd locale set-app-locales 'com.example.app'"), CommandResult())
        stubAndroidLaunch(runner)
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        try await controller.resetAppLocale(app: "com.example.app", on: androidDevice())
        #expect(runner.argumentLists.first == shellArgs("cmd locale set-app-locales 'com.example.app'"))
        #expect(runner.argumentLists.count == 4)
    }

    @Test func androidScriptCodesKeepTheirForm() {
        let line = AppLocaleCommands.androidSetLine(package: "com.example.app",
                                                    code: AppLocaleCode(language: "zh", script: "Hans", region: "CN"))
        #expect(line == "cmd locale set-app-locales 'com.example.app' --locales 'zh-Hans-CN'")
    }

    @Test func androidBelowAPI33IsUnsupported() async {
        let runner = FakeCommandRunner()
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        do {
            try await controller.relaunch(app: "com.example.app", language: "ar", region: "EG", on: androidDevice(api: 32))
            Issue.record("expected an error")
        } catch let error as CommandError {
            guard case .unsupported(let message) = error else { Issue.record("wrong error \(error)"); return }
            #expect(message.contains("Android 13 (API 33)"))
            #expect(message.contains("API 32"))
        } catch {
            Issue.record("wrong error \(error)")
        }
        #expect(runner.argumentLists.isEmpty)
    }

    @Test func androidReadsUnknownAPILevel() async throws {
        let runner = FakeCommandRunner()
        runner.stub(shellArgs("getprop ro.build.version.sdk"), CommandResult(stdout: "31\n"))
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        await #expect(throws: CommandError.self) {
            try await controller.resetAppLocale(app: "com.example.app", on: androidDevice(api: nil))
        }
        #expect(runner.argumentLists == [shellArgs("getprop ro.build.version.sdk")])

        let newer = FakeCommandRunner()
        newer.stub(shellArgs("getprop ro.build.version.sdk"), CommandResult(stdout: "33\n"))
        newer.stub(shellArgs("cmd locale set-app-locales 'com.example.app' --locales 'he-IL'"), CommandResult())
        stubAndroidLaunch(newer)
        try await AndroidEmulatorController(runner: newer, adb: .fakeAdb)
            .relaunch(app: "com.example.app", language: "he-IL", region: nil, on: androidDevice(api: nil))
        #expect(newer.argumentLists.count == 5)
    }

    @Test func androidUnknownPackageStopsBeforeLaunching() async {
        let runner = FakeCommandRunner()
        runner.stub(shellArgs("cmd locale set-app-locales 'com.example.app' --locales 'ar-EG'"),
                    CommandResult(exitCode: 0, stdout: "",
                                  stderr: "Exception occurred while executing 'set-app-locales':\njava.lang.IllegalArgumentException: Unknown package name com.example.app\n"))
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        do {
            try await controller.relaunch(app: "com.example.app", language: "ar-EG", region: nil, on: androidDevice())
            Issue.record("expected an error")
        } catch {
            #expect(error.localizedDescription.contains("Is it installed on this emulator?"))
        }
        #expect(runner.argumentLists.count == 1)
    }

    @Test func androidNoLauncherScreenIsExplained() async {
        let runner = FakeCommandRunner()
        runner.stub(shellArgs("cmd locale set-app-locales 'com.example.app' --locales 'ar-EG'"), CommandResult())
        runner.stub(shellArgs("am force-stop 'com.example.app'"), CommandResult())
        runner.stub(shellArgs(AppLocaleCommands.androidResolveLine(package: "com.example.app")),
                    CommandResult(stdout: "No activity found\n"))
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        do {
            try await controller.relaunch(app: "com.example.app", language: "ar", region: "EG", on: androidDevice())
            Issue.record("expected an error")
        } catch {
            #expect(error.localizedDescription.contains("no launcher screen"))
        }
    }

    @Test func androidStartErrorIsCaughtButScreenNamesAreNot() async throws {
        #expect(AppLocaleCommands.androidOutputLooksLikeError("Error: Activity class {a/.B} does not exist."))
        #expect(AppLocaleCommands.androidOutputLooksLikeError("Exception occurred while executing 'set-app-locales':"))
        #expect(!AppLocaleCommands.androidOutputLooksLikeError("Starting: Intent { cmp=com.exceptions.app/.ErrorActivity }"))
        #expect(!AppLocaleCommands.androidOutputLooksLikeError(""))
    }

    @Test func androidRejectsBadInputBeforeRunning() async {
        let runner = FakeCommandRunner()
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        await #expect(throws: CommandError.self) {
            try await controller.relaunch(app: "com.example.app", language: "ar'; reboot; '", region: nil, on: androidDevice())
        }
        await #expect(throws: CommandError.self) {
            try await controller.relaunch(app: "com.example.app;reboot", language: "ar", region: nil, on: androidDevice())
        }
        #expect(runner.argumentLists.isEmpty)
    }

    @Test func parsesResolvedActivity() {
        #expect(AppLocaleCommands.parseResolvedActivity("priority=0 x\ncom.a.b/.Main\n") == "com.a.b/.Main")
        #expect(AppLocaleCommands.parseResolvedActivity("com.a.b/com.a.b.Main$Inner") == "com.a.b/com.a.b.Main$Inner")
        #expect(AppLocaleCommands.parseResolvedActivity("No activity found") == nil)
        #expect(AppLocaleCommands.parseResolvedActivity("com.a/.M; reboot") == nil)
        #expect(AppLocaleCommands.parseResolvedActivity("") == nil)
    }
}
