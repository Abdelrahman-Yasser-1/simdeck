import Foundation
import Testing
@testable import SimDeckCore

@Suite struct PermissionsTests {
    let iPhone = Device(id: "UDID-1", name: "iPhone 16", osVersion: "iOS 18.2", platform: .ios)

    func pixel(api: Int?) -> Device {
        Device(id: "emulator-5554", name: "Pixel", osVersion: "Android", platform: .android, apiLevel: api)
    }

    func ios(_ runner: FakeCommandRunner) -> IOSSimulatorController {
        IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
    }

    func android(_ runner: FakeCommandRunner) -> AndroidEmulatorController {
        AndroidEmulatorController(runner: runner, adb: .fakeAdb)
    }

    func okRunner() -> FakeCommandRunner {
        let runner = FakeCommandRunner()
        runner.stub(where: { _ in true }, CommandResult())
        return runner
    }

    // MARK: iOS

    @Test(arguments: [PermissionAction.grant, .revoke, .reset])
    func iosSendsSimctlPrivacy(action: PermissionAction) async throws {
        let runner = okRunner()
        try await ios(runner).setPermission(.locationAlways, action, app: " com.example.App ", on: iPhone)
        #expect(runner.argumentLists == [["simctl", "privacy", "UDID-1", action.rawValue, "location-always", "com.example.App"]])
    }

    @Test func iosServiceNames() {
        let expected: [PermissionKind: String] = [
            .location: "location", .locationAlways: "location-always", .photos: "photos",
            .photosAdd: "photos-add", .contacts: "contacts", .calendar: "calendar",
            .reminders: "reminders", .microphone: "microphone", .motion: "motion",
            .mediaLibrary: "media-library", .siri: "siri",
        ]
        for kind in PermissionKind.allCases {
            #expect(kind.iosService == expected[kind], "\(kind)")
        }
    }

    @Test(arguments: [PermissionKind.camera, .notifications])
    func iosCameraAndNotificationsAreUnsupported(kind: PermissionKind) async {
        let runner = okRunner()
        #expect(ios(runner).permissionSupport(kind, on: iPhone) == .unsupported("iOS simulators have no simctl switch."))
        await #expect(throws: CommandError.unsupported("\(kind.displayName) can't be set here. iOS simulators have no simctl switch.")) {
            try await ios(runner).setPermission(kind, .grant, app: "com.example.App", on: iPhone)
        }
        #expect(runner.calls.isEmpty)
    }

    @Test func iosRejectsBadOrMissingBundleIDs() async {
        let runner = okRunner()
        await #expect(throws: CommandError.invalidInput("Enter the app's iOS bundle ID first.")) {
            try await ios(runner).setPermission(.photos, .grant, app: "  ", on: iPhone)
        }
        await #expect(throws: CommandError.invalidInput("\"com.x;reboot\" doesn't look like a valid iOS app identifier.")) {
            try await ios(runner).setPermission(.photos, .grant, app: "com.x;reboot", on: iPhone)
        }
        #expect(runner.calls.isEmpty)
    }

    // MARK: Android commands

    @Test func androidGrantJoinsEveryPermission() async throws {
        let runner = okRunner()
        try await android(runner).setPermission(.location, .grant, app: "com.example.app", on: pixel(api: 34))
        #expect(runner.argumentLists == [[
            "-s", "emulator-5554", "shell",
            "pm grant 'com.example.app' android.permission.ACCESS_FINE_LOCATION && pm grant 'com.example.app' android.permission.ACCESS_COARSE_LOCATION",
        ]])
    }

    @Test func androidRevoke() async throws {
        let runner = okRunner()
        try await android(runner).setPermission(.contacts, .revoke, app: "com.example.app", on: pixel(api: 34))
        #expect(runner.argumentLists == [[
            "-s", "emulator-5554", "shell",
            "pm revoke 'com.example.app' android.permission.READ_CONTACTS && pm revoke 'com.example.app' android.permission.WRITE_CONTACTS",
        ]])
    }

    @Test func androidResetRevokesThenClearsFlags() async throws {
        let runner = okRunner()
        try await android(runner).setPermission(.calendar, .reset, app: "com.example.app", on: pixel(api: 34))
        #expect(runner.argumentLists == [[
            "-s", "emulator-5554", "shell",
            "pm revoke 'com.example.app' android.permission.READ_CALENDAR"
                + " && pm clear-permission-flags 'com.example.app' android.permission.READ_CALENDAR user-set user-fixed"
                + " && pm revoke 'com.example.app' android.permission.WRITE_CALENDAR"
                + " && pm clear-permission-flags 'com.example.app' android.permission.WRITE_CALENDAR user-set user-fixed",
        ]])
    }

    @Test func androidResetBeforeAndroid11OnlyRevokes() async throws {
        let runner = okRunner()
        try await android(runner).setPermission(.camera, .reset, app: "com.example.app", on: pixel(api: 29))
        #expect(runner.argumentLists == [["-s", "emulator-5554", "shell", "pm revoke 'com.example.app' android.permission.CAMERA"]])
    }

    @Test func androidReadsTheAPILevelWhenUnknown() async throws {
        let runner = FakeCommandRunner()
        runner.stub(["-s", "emulator-5554", "shell", "getprop ro.build.version.sdk"], CommandResult(stdout: "32\n"))
        runner.stub(where: { $0.last?.hasPrefix("pm ") == true }, CommandResult())
        try await android(runner).setPermission(.photos, .grant, app: "com.example.app", on: pixel(api: nil))
        #expect(runner.argumentLists == [
            ["-s", "emulator-5554", "shell", "getprop ro.build.version.sdk"],
            ["-s", "emulator-5554", "shell", "pm grant 'com.example.app' android.permission.READ_EXTERNAL_STORAGE"],
        ])
    }

    @Test func androidUnknownAPILevelStillChecksTheMinimum() async {
        let runner = FakeCommandRunner()
        runner.stub(["-s", "emulator-5554", "shell", "getprop ro.build.version.sdk"], CommandResult(stdout: "30\n"))
        await #expect(throws: CommandError.unsupported("Notifications can't be set here. Needs Android 13 (API 33) or newer.")) {
            try await android(runner).setPermission(.notifications, .grant, app: "com.example.app", on: pixel(api: nil))
        }
        #expect(runner.argumentLists.count == 1)
    }

    // MARK: Android mappings

    @Test func androidMappingsDependOnAPILevel() {
        #expect(PermissionKind.photos.androidPermissions(apiLevel: 33) == ["android.permission.READ_MEDIA_IMAGES"])
        #expect(PermissionKind.photos.androidPermissions(apiLevel: 32) == ["android.permission.READ_EXTERNAL_STORAGE"])
        #expect(PermissionKind.photos.androidPermissions(apiLevel: 22) == nil)
        #expect(PermissionKind.notifications.androidPermissions(apiLevel: 33) == ["android.permission.POST_NOTIFICATIONS"])
        #expect(PermissionKind.notifications.androidPermissions(apiLevel: 32) == nil)
        #expect(PermissionKind.motion.androidPermissions(apiLevel: 29) == ["android.permission.ACTIVITY_RECOGNITION"])
        #expect(PermissionKind.motion.androidPermissions(apiLevel: 28) == nil)
        #expect(PermissionKind.locationAlways.androidPermissions(apiLevel: 29) == ["android.permission.ACCESS_BACKGROUND_LOCATION"])
        #expect(PermissionKind.locationAlways.androidPermissions(apiLevel: 28) == nil)
        #expect(PermissionKind.microphone.androidPermissions(apiLevel: 23) == ["android.permission.RECORD_AUDIO"])
        #expect(PermissionKind.camera.androidPermissions(apiLevel: 34) == ["android.permission.CAMERA"])
    }

    @Test func androidSupportExplainsWhy() {
        #expect(PermissionsMapping.support(for: .notifications, on: pixel(api: 32)) == .unsupported("Needs Android 13 (API 33) or newer."))
        #expect(PermissionsMapping.support(for: .motion, on: pixel(api: 28)) == .unsupported("Needs Android 10 (API 29) or newer."))
        #expect(PermissionsMapping.support(for: .camera, on: pixel(api: 22)) == .unsupported("Needs Android 6.0 (API 23) or newer."))
        #expect(PermissionsMapping.support(for: .notifications, on: pixel(api: 34)) == .supported)
        #expect(PermissionsMapping.support(for: .notifications, on: pixel(api: nil)) == .supported)
        for kind in [PermissionKind.photosAdd, .reminders, .mediaLibrary, .siri] {
            #expect(PermissionsMapping.support(for: kind, on: pixel(api: 34)) == .unsupported("iOS only; Android has no matching permission."))
        }
    }

    @Test func androidIOSOnlyKindSendsNothing() async {
        let runner = okRunner()
        await #expect(throws: CommandError.unsupported("Siri can't be set here. iOS only; Android has no matching permission.")) {
            try await android(runner).setPermission(.siri, .grant, app: "com.example.app", on: pixel(api: 34))
        }
        #expect(runner.calls.isEmpty)
    }

    @Test func androidRejectsBadOrMissingPackages() async {
        let runner = okRunner()
        await #expect(throws: CommandError.invalidInput("Enter the app's Android package name first.")) {
            try await android(runner).setPermission(.camera, .grant, app: "", on: pixel(api: 34))
        }
        await #expect(throws: CommandError.invalidInput("\"com.example.app && reboot\" doesn't look like a valid Android app identifier.")) {
            try await android(runner).setPermission(.camera, .grant, app: "com.example.app && reboot", on: pixel(api: 34))
        }
        await #expect(throws: CommandError.invalidInput("\"com.ex'ample\" doesn't look like a valid Android app identifier.")) {
            try await android(runner).setPermission(.camera, .grant, app: "com.ex'ample", on: pixel(api: 34))
        }
        #expect(runner.calls.isEmpty)
    }

    @Test func androidErrorsAreRewrittenInPlainWords() async {
        let line = "pm grant 'com.example.app' android.permission.CAMERA"
        let cases: [(String, String)] = [
            ("Exception occurred while executing 'grant':\njava.lang.IllegalArgumentException: Unknown package: com.example.app",
             "com.example.app isn't installed on this emulator."),
            ("Exception occurred while executing 'grant':\njava.lang.SecurityException: Package com.example.app has not requested permission android.permission.CAMERA",
             "The app doesn't list Camera in its AndroidManifest.xml, so Android won't change it."),
            ("Something else went wrong", "Something else went wrong"),
        ]
        for (stderr, plain) in cases {
            let runner = FakeCommandRunner()
            runner.stub(["-s", "emulator-5554", "shell", line], CommandResult(exitCode: 255, stdout: "", stderr: stderr))
            await #expect(throws: CommandError.failed(command: "adb -s emulator-5554 shell \(line)", exitCode: 255, message: plain)) {
                try await android(runner).setPermission(.camera, .grant, app: "com.example.app", on: pixel(api: 34))
            }
        }
    }

    @Test func everyKindHasANameAndAtLeastOnePlatform() {
        #expect(PermissionKind.allCases.count >= 13)
        for kind in PermissionKind.allCases {
            #expect(!kind.displayName.isEmpty)
            #expect(kind.iosService != nil || kind.minimumAndroidAPI != nil)
        }
    }
}
