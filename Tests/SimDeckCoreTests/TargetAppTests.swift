import Foundation
import Testing
@testable import SimDeckCore

@Suite struct TargetAppTests {
    let runner = FakeCommandRunner()
    let ios = Device(id: "sim", name: "iPhone", osVersion: "26", platform: .ios)
    let android = Device(id: "emulator-5554", name: "Pixel", osVersion: "15", platform: .android)

    @Test func listsSystemAndUserAppsAndSearchesByNameOrIdentifier() async throws {
        runner.stub(["simctl", "listapps", "sim"], CommandResult(stdout: """
            {
                "com.apple.Preferences" = { ApplicationType = System; CFBundleDisplayName = Settings; };
                "com.example.one" = { CFBundleName = "Café"; };
                "com.example.two" = { CFBundleDisplayName = "Café"; CFBundleName = Ignored; };
            }
            """))
        let controller = IOSSimulatorController(runner: runner, xcrun: URL(fileURLWithPath: "/usr/bin/xcrun"))
        let apps = try await controller.installedApps(on: ios)
        #expect(apps.map(\.name) == ["Café", "Café", "Settings"])
        #expect(apps.filter { $0.matches("  CAFE ") }.count == 2)
        #expect(apps.filter { $0.matches("EXAMPLE.TWO") }.map(\.id) == ["com.example.two"])
    }

    @Test func androidKeepsPackagesEvenWhenLabelsAreMissing() async throws {
        let adb = AndroidEmulatorController(runner: runner, adb: URL(fileURLWithPath: "/adb"))
        runner.stub(["-s", android.id, "shell", "pm list packages --user current"], CommandResult(stdout:
            "package:com.example.one\r\npackage:com.android.settings\npackage:com.example.one\npackage:android\n"))
        let apps = try await adb.installedApps(on: android, helper: nil)
        #expect(Set(apps.map(\.id)) == ["com.example.one", "com.android.settings", "android"])
        #expect(apps.count == 3)
    }

    @Test func androidReadsLabelsFromTheSelectedEmulatorAndCleansUp() async throws {
        let adb = AndroidEmulatorController(runner: runner, adb: URL(fileURLWithPath: "/adb"))
        runner.stub(["-s", android.id, "shell", "pm list packages --user current"],
                    CommandResult(stdout: "package:com.android.settings\n"))
        runner.stub(where: { $0.contains("push") }, CommandResult())
        runner.stub(where: { $0.last?.contains("app_process") == true },
                    CommandResult(stdout: "com.android.settings\tالإعدادات\n"))
        let apps = try await adb.installedApps(on: android, helper: URL(fileURLWithPath: "/labels.dex"))
        #expect(apps.first?.name == "الإعدادات")
        #expect(runner.argumentLists.allSatisfy { $0.prefix(2) == ["-s", "emulator-5554"] })
        #expect(runner.argumentLists.last?.last?.contains("rm -f") == true)
    }

    @Test func manualTargetsAreValidatedAndDoNotDuplicateInstalledApps() throws {
        let app = try AppChoice.manual(" com.example.two ", name: " My App ", platform: .android)
        #expect(app.id == "com.example.two")
        #expect(app.name == "My App")
        #expect(throws: CommandError.self) { try AppChoice.manual("bad id", name: "", platform: .ios) }
        #expect(throws: CommandError.self) { try AppChoice.manual("com.bad-name", name: "", platform: .android) }
        #expect(AppChoice.savedOnly([app], installed: [AppChoice(id: app.id, name: "Installed")]).isEmpty)
        #expect(AppChoice.savedOnly([app], installed: []) == [app])
    }
}
