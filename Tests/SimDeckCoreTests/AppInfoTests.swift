import Foundation
import Testing
@testable import SimDeckCore

/// File reads served from memory, so the iOS side is testable without a simulator.
private struct AppInfoFakeFiles: AppInfoFileAccess {
    var plists: [String: [String: String]] = [:]
    var folders: [String: [String]] = [:]
    var files: [String: Data] = [:]

    func stringValues(ofPlistAt url: URL) -> [String: String]? { plists[url.path] }
    func fileNames(inDirectory url: URL) -> [String]? { folders[url.path] }
    func contents(of url: URL) throws -> Data {
        guard let data = files[url.path] else { throw CommandError.invalidOutput("missing \(url.path)") }
        return data
    }
}

@Suite struct AppInfoTests {
    let udid = "6E1A2B3C-0000-4D5E-8F90-ABCDEF123456"
    let serial = "emulator-5554"
    let bundle = "com.example.Notes"
    let package = "com.example.notes"

    var iosDevice: Device { Device(id: udid, name: "iPhone 16", osVersion: "iOS 18.2", platform: .ios) }
    var androidDevice: Device { Device(id: serial, name: "Pixel 8", osVersion: "Android 14", platform: .android, apiLevel: 34) }

    static let deviceRoot = "/Users/sam/Library/Developer/CoreSimulator/Devices/6E1A2B3C-0000-4D5E-8F90-ABCDEF123456/data"
    static let appPath = deviceRoot + "/Containers/Bundle/Application/11111111-2222-3333-4444-555555555555/Notes.app"
    static let dataPath = deviceRoot + "/Containers/Data/Application/AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE"
    static let groupPath = deviceRoot + "/Containers/Shared/AppGroup/99999999-8888-7777-6666-555555555555"

    /// Close to what `xcrun simctl appinfo booted <bundle>` prints.
    static let appinfoSample = """
        {
            ApplicationType = User;
            Bundle = "file:///Users/sam/Library/Developer/CoreSimulator/Devices/6E1A2B3C-0000-4D5E-8F90-ABCDEF123456/data/Containers/Bundle/Application/11111111-2222-3333-4444-555555555555/Notes.app/";
            BundleContainer = "file:///Users/sam/Library/Developer/CoreSimulator/Devices/6E1A2B3C-0000-4D5E-8F90-ABCDEF123456/data/Containers/Bundle/Application/11111111-2222-3333-4444-555555555555/";
            CFBundleDisplayName = "My \\"Notes\\" \\U00e9t\\U00e9";
            CFBundleExecutable = Notes;
            CFBundleIdentifier = "com.example.Notes";
            CFBundleName = Notes;
            CFBundleVersion = 42;
            DataContainer = "file:///Users/sam/Library/Developer/CoreSimulator/Devices/6E1A2B3C-0000-4D5E-8F90-ABCDEF123456/data/Containers/Data/Application/AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE/";
            GroupContainers =     {
                "group.com.example.notes" = "file:///Users/sam/Library/Developer/CoreSimulator/Devices/6E1A2B3C-0000-4D5E-8F90-ABCDEF123456/data/Containers/Shared/AppGroup/99999999-8888-7777-6666-555555555555/";
            };
            Path = "/Users/sam/Library/Developer/CoreSimulator/Devices/6E1A2B3C-0000-4D5E-8F90-ABCDEF123456/data/Containers/Bundle/Application/11111111-2222-3333-4444-555555555555/Notes.app";
            SBAppTags =     (
            );
        }

        """

    /// A trimmed `adb shell dumpsys package com.example.notes` from an Android 14 emulator.
    static let dumpsysSample = """
        Activity Resolver Table:
          Non-Data Actions:
              android.intent.action.MAIN:
                5d2a1c0 com.example.notes/.MainActivity filter 9f8e7d6
                  Action: "android.intent.action.MAIN"
                  Category: "android.intent.category.LAUNCHER"

        Permissions:
          Permission [com.example.notes.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION] (b3c4d5e):
            sourcePackage=com.example.notes
            uid=10191 gids=null type=0 prot=signature
            packageSetting=PackageSetting{1a2b3c4 com.example.notes/10191}

        Key Set Manager:
          [com.example.notes]
              Signing KeySets: 52

        Packages:
          Package [com.example.notes] (8c7b6a5):
            appId=10191
            pkg=Package{4f3e2d1 com.example.notes}
            codePath=/data/app/~~Zx9_Qw==/com.example.notes-Ab12Cd==
            resourcePath=/data/app/~~Zx9_Qw==/com.example.notes-Ab12Cd==
            legacyNativeLibraryDir=/data/app/~~Zx9_Qw==/com.example.notes-Ab12Cd==/lib
            extractNativeLibs=false
            primaryCpuAbi=x86_64
            secondaryCpuAbi=null
            cpuAbiOverride=null
            versionCode=1042 minSdk=24 targetSdk=34
            minExtensionVersions=[]
            versionName=2.3.0 beta
            usesNonSdkApi=false
            splits=[base]
            apkSigningVersion=2
            flags=[ DEBUGGABLE HAS_CODE ALLOW_CLEAR_USER_DATA ALLOW_BACKUP ]
            privateFlags=[ PRIVATE_FLAG_ACTIVITIES_RESIZE_MODE_RESIZEABLE_VIA_SDK_VERSION ALLOW_AUDIO_PLAYBACK_CAPTURE ]
            forceQueryable=false
            dataDir=/data/user/0/com.example.notes
            supportsScreenSizes=[small, medium, large, xlarge]
            timeStamp=2026-12-28 10:15:02
            lastUpdateTime=2026-12-28 10:15:03
            installerPackageName=null
            User 0: ceDataInode=131301 installed=true hidden=false suspended=false distractionFlags=0 stopped=false notLaunched=false enabled=0 instant=false virtual=false
              firstInstallTime=2026-12-20 09:00:41
              gids=[3003]
              runtime permissions:
            User 10: ceDataInode=0 installed=true hidden=false suspended=false
              firstInstallTime=2026-12-27 18:00:00

        Queries:
          system apps queryable: false

        Hidden system packages:
          Package [com.example.notes] (0000000):
            versionName=0.1
            dataDir=/data/user/0/elsewhere

        """

    // MARK: Old-style plist parser

    @Test func parsesSimctlAppinfo() throws {
        let info = try AppInfoOpenStepParser.parseDictionary(Self.appinfoSample)
        #expect(info["CFBundleIdentifier"] == .string("com.example.Notes"))
        #expect(info["CFBundleVersion"] == .string("42"))
        #expect(info["CFBundleDisplayName"] == .string("My \"Notes\" été"))
        #expect(info["Path"] == .string(Self.appPath))
        #expect(info["SBAppTags"] == .array([]))
        #expect(info["GroupContainers"]?.dictionary?["group.com.example.notes"]?.string?.hasPrefix("file:///") == true)
    }

    @Test func parserHandlesArraysCommentsEscapesAndSurrogates() throws {
        let text = """
            Some leading noise
            { /* note */ list = ( a, "b c", ( d ), ); // trailing
              emoji = "\\Ud83d\\Ude80"; octal = "\\101\\n"; data = <0fa1 22>; key-with.dots = x/y:z; }
            """
        let info = try AppInfoOpenStepParser.parseDictionary(text)
        #expect(info["list"] == .array([.string("a"), .string("b c"), .array([.string("d")])]))
        #expect(info["emoji"] == .string("🚀"))
        #expect(info["octal"] == .string("A\n"))
        #expect(info["data"] == .string("<0fa1 22>"))
        #expect(info["key-with.dots"] == .string("x/y:z"))
    }

    @Test func parserRejectsBrokenText() {
        #expect(throws: CommandError.self) { try AppInfoOpenStepParser.parseDictionary("{ a = \"unterminated; }") }
        #expect(throws: CommandError.self) { try AppInfoOpenStepParser.parseDictionary("{ a = b }") }
        #expect(throws: CommandError.self) { try AppInfoOpenStepParser.parseDictionary("") }
    }

    // MARK: iOS

    @Test func iosAppInfoReadsVersionFromInfoPlist() async throws {
        let runner = FakeCommandRunner()
        runner.stub(["simctl", "appinfo", udid, bundle], CommandResult(stdout: Self.appinfoSample))
        let files = AppInfoFakeFiles(plists: [
            Self.appPath + "/Info.plist": ["CFBundleShortVersionString": "2.3.0", "CFBundleVersion": "42", "MinimumOSVersion": "16.0"],
        ])
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)

        let details = try await controller.appInfo(app: bundle, on: iosDevice, files: files)

        #expect(runner.argumentLists == [["simctl", "appinfo", udid, bundle]])
        #expect(details == AppInfoDetails(
            platform: .ios, app: bundle, name: "My \"Notes\" été", version: "2.3.0", build: "42",
            dataFolder: Self.dataPath, appLocation: Self.appPath, minimumOS: "iOS 16.0",
            groupContainers: ["group.com.example.notes": Self.groupPath]))
        #expect(details.versionLabel == "2.3.0 (42)")
        #expect(details.dataFolderIsOnMac)
    }

    @Test func iosAppInfoAsksForFoldersWhenAppinfoDoesNotSay() async throws {
        let runner = FakeCommandRunner()
        runner.stub(["simctl", "appinfo", udid, bundle], CommandResult(stdout: "{\n    CFBundleIdentifier = \"com.example.Notes\";\n    CFBundleName = Notes;\n}\n"))
        runner.stub(["simctl", "get_app_container", udid, bundle, "app"], CommandResult(stdout: Self.appPath + "\n"))
        runner.stub(["simctl", "get_app_container", udid, bundle, "data"], CommandResult(stdout: Self.dataPath + "/\n"))
        let files = AppInfoFakeFiles(plists: [Self.appPath + "/Info.plist": ["CFBundleShortVersionString": "2.3.0"]])
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)

        let details = try await controller.appInfo(app: bundle, on: iosDevice, files: files)

        #expect(runner.argumentLists == [
            ["simctl", "appinfo", udid, bundle],
            ["simctl", "get_app_container", udid, bundle, "app"],
            ["simctl", "get_app_container", udid, bundle, "data"],
        ])
        #expect(details.name == "Notes")
        #expect(details.versionLabel == "2.3.0")
        #expect(details.appLocation == Self.appPath)
        #expect(details.dataFolder == Self.dataPath)
    }

    @Test func iosAppNotInstalled() async {
        let runner = FakeCommandRunner()
        runner.stub(["simctl", "appinfo", udid, bundle], CommandResult(stdout: "{\n}\n"))
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        await #expect(throws: CommandError.invalidInput("com.example.Notes isn't installed on this simulator.")) {
            try await controller.appInfo(app: bundle, on: iosDevice, files: AppInfoFakeFiles())
        }
    }

    @Test func iosRejectsBadBundleIDWithoutRunningAnything() async {
        let runner = FakeCommandRunner()
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        await #expect(throws: CommandError.self) {
            try await controller.appInfo(app: "com.example;ls", on: iosDevice, files: AppInfoFakeFiles())
        }
        #expect(runner.argumentLists.isEmpty)
    }

    @Test func iosListsUserDefaultsFilesWithTheAppsOwnFirst() async throws {
        let runner = FakeCommandRunner()
        runner.stub(["simctl", "appinfo", udid, bundle], CommandResult(stdout: Self.appinfoSample))
        let files = AppInfoFakeFiles(folders: [
            Self.dataPath + "/Library/Preferences": ["Zeta.plist", ".hidden.plist", "com.example.Notes.plist", "notes.txt", "Alpha.plist"],
            Self.groupPath + "/Library/Preferences": ["group.com.example.notes.plist"],
        ])
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)

        let list = try await controller.preferencesFiles(app: bundle, on: iosDevice, files: files)

        #expect(list.map(\.name) == ["com.example.Notes.plist", "Alpha.plist", "Zeta.plist", "group.com.example.notes.plist"])
        #expect(list[0].isMain)
        #expect(list[0].macURL?.path == Self.dataPath + "/Library/Preferences/com.example.Notes.plist")
        #expect(list[3].detail == "App group group.com.example.notes")
        #expect(list.allSatisfy { $0.devicePath == nil })
    }

    @Test func iosNoUserDefaultsYetIsAnEmptyList() async throws {
        let runner = FakeCommandRunner()
        runner.stub(["simctl", "appinfo", udid, bundle], CommandResult(stdout: Self.appinfoSample))
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        let list = try await controller.preferencesFiles(app: bundle, on: iosDevice, files: AppInfoFakeFiles())
        #expect(list.isEmpty)
    }

    @Test func realFilesReadBinaryAndXMLPlists() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("AppInfoTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let values: [String: Any] = ["CFBundleShortVersionString": "1.2", "CFBundleVersion": "7", "UIDeviceFamily": [1, 2]]
        let binary = folder.appendingPathComponent("binary.plist")
        let xml = folder.appendingPathComponent("xml.plist")
        try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0).write(to: binary)
        try PropertyListSerialization.data(fromPropertyList: values, format: .xml, options: 0).write(to: xml)

        let files = AppInfoLocalFiles()
        #expect(files.stringValues(ofPlistAt: binary) == ["CFBundleShortVersionString": "1.2", "CFBundleVersion": "7"])
        #expect(files.stringValues(ofPlistAt: xml) == ["CFBundleShortVersionString": "1.2", "CFBundleVersion": "7"])
        #expect(files.stringValues(ofPlistAt: folder.appendingPathComponent("missing.plist")) == nil)
        #expect(files.fileNames(inDirectory: folder)?.sorted() == ["binary.plist", "xml.plist"])
        #expect(files.fileNames(inDirectory: folder.appendingPathComponent("nope")) == nil)
    }

    // MARK: Android

    @Test func parsesDumpsysPackage() throws {
        let fields = try #require(AppInfoDumpsysParser.packageFields(Self.dumpsysSample, package: package))
        #expect(fields["versionName"] == "2.3.0 beta")
        #expect(fields["versionCode"] == "1042")
        #expect(fields["targetSdk"] == "34")
        #expect(fields["firstInstallTime"] == "2026-12-20 09:00:41")
        #expect(fields["dataDir"] == "/data/user/0/com.example.notes")
        #expect(fields["codePath"] == "/data/app/~~Zx9_Qw==/com.example.notes-Ab12Cd==")
    }

    @Test func dumpsysWithoutThePackageMeansNotInstalled() {
        #expect(AppInfoDumpsysParser.packageFields("Activity Resolver Table:\n\nPackages:\n", package: package) == nil)
        // A package whose name only starts the same isn't a match.
        #expect(AppInfoDumpsysParser.packageFields("Packages:\n  Package [com.example.notes2] (1):\n    versionName=1\n", package: package) == nil)
    }

    @Test func dumpsysLinePairs() {
        let pairs = AppInfoDumpsysParser.pairs(in: "    versionCode=7 minSdk=21 targetSdk=33")
        #expect(pairs.map(\.0) == ["versionCode", "minSdk", "targetSdk"])
        #expect(pairs.map(\.1) == ["7", "21", "33"])
        let flags = AppInfoDumpsysParser.pairs(in: "flags=[ HAS_CODE ALLOW_BACKUP ]")
        #expect(flags.first?.1 == "[ HAS_CODE ALLOW_BACKUP ]")
    }

    @Test func androidAppInfo() async throws {
        let runner = FakeCommandRunner()
        runner.stub(["-s", serial, "shell", "dumpsys package 'com.example.notes'"], CommandResult(stdout: Self.dumpsysSample))
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)

        let details = try await controller.appInfo(app: package, on: androidDevice)

        #expect(runner.argumentLists == [["-s", serial, "shell", "dumpsys package 'com.example.notes'"]])
        #expect(details == AppInfoDetails(
            platform: .android, app: package, version: "2.3.0 beta", build: "1042",
            dataFolder: "/data/user/0/com.example.notes",
            appLocation: "/data/app/~~Zx9_Qw==/com.example.notes-Ab12Cd==",
            minimumOS: "API 24", targetSDK: "API 34",
            installedAt: "2026-12-20 09:00:41", updatedAt: "2026-12-28 10:15:03", isDebuggable: true))
        #expect(details.versionLabel == "2.3.0 beta (1042)")
        #expect(!details.dataFolderIsOnMac)
    }

    @Test func androidReleaseBuildIsNotDebuggable() async throws {
        let release = Self.dumpsysSample.replacingOccurrences(of: "flags=[ DEBUGGABLE HAS_CODE", with: "flags=[ HAS_CODE")
        let runner = FakeCommandRunner()
        runner.stub(["-s", serial, "shell", "dumpsys package 'com.example.notes'"], CommandResult(stdout: release))
        let details = try await AndroidEmulatorController(runner: runner, adb: .fakeAdb).appInfo(app: package, on: androidDevice)
        #expect(details.isDebuggable == false)
    }

    @Test func androidAppNotInstalled() async {
        let runner = FakeCommandRunner()
        runner.stub(["-s", serial, "shell", "dumpsys package 'com.example.notes'"], CommandResult(stdout: "Activity Resolver Table:\n"))
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        await #expect(throws: CommandError.invalidInput("com.example.notes isn't installed on this emulator.")) {
            try await controller.appInfo(app: package, on: androidDevice)
        }
    }

    @Test func androidRejectsBadPackageWithoutRunningAnything() async {
        let runner = FakeCommandRunner()
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        await #expect(throws: CommandError.self) {
            try await controller.appInfo(app: "com.example;reboot", on: androidDevice)
        }
        await #expect(throws: CommandError.self) {
            try await controller.preferencesFiles(app: "com.ex'ample.notes", on: androidDevice)
        }
        #expect(runner.argumentLists.isEmpty)
    }

    @Test func androidListsSharedPreferences() async throws {
        let runner = FakeCommandRunner()
        runner.stub(["-s", serial, "shell", "run-as 'com.example.notes' ls -1 shared_prefs"],
                    CommandResult(stdout: "settings.xml\ncom.example.notes_preferences.xml\nbad name;rm.xml\nnotes.bak\n"))
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)

        let list = try await controller.preferencesFiles(app: package, on: androidDevice)

        #expect(runner.argumentLists == [["-s", serial, "shell", "run-as 'com.example.notes' ls -1 shared_prefs"]])
        #expect(list == [
            AppInfoPreferencesFile(name: "com.example.notes_preferences.xml", devicePath: "shared_prefs/com.example.notes_preferences.xml"),
            AppInfoPreferencesFile(name: "settings.xml", devicePath: "shared_prefs/settings.xml"),
        ])
    }

    @Test func androidNoSharedPreferencesYet() async throws {
        let runner = FakeCommandRunner()
        runner.stub(["-s", serial, "shell", "run-as 'com.example.notes' ls -1 shared_prefs"],
                    CommandResult(exitCode: 1, stdout: "", stderr: "ls: shared_prefs: No such file or directory\n"))
        let list = try await AndroidEmulatorController(runner: runner, adb: .fakeAdb).preferencesFiles(app: package, on: androidDevice)
        #expect(list.isEmpty)
    }

    @Test func androidReleaseBuildExplainsWhy() async {
        let runner = FakeCommandRunner()
        runner.stub(["-s", serial, "shell", "run-as 'com.example.notes' ls -1 shared_prefs"],
                    CommandResult(exitCode: 1, stdout: "", stderr: "run-as: package not debuggable: com.example.notes\n"))
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        await #expect(throws: CommandError.unsupported(
            "com.example.notes is a release build, and Android only lets other tools read the SharedPreferences of debug builds. "
                + "Install a debug build to see them.")) {
            try await controller.preferencesFiles(app: package, on: androidDevice)
        }
    }

    @Test func androidOldAdbReportsRunAsErrorsOnStdout() async {
        let runner = FakeCommandRunner()
        runner.stub(["-s", serial, "shell", "run-as 'com.example.notes' ls -1 shared_prefs"],
                    CommandResult(exitCode: 0, stdout: "run-as: unknown package: com.example.notes\n"))
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        await #expect(throws: CommandError.invalidInput("com.example.notes isn't installed on this emulator.")) {
            try await controller.preferencesFiles(app: package, on: androidDevice)
        }
    }

    @Test func androidReadsOneSharedPreferencesFile() async throws {
        let xml = "<?xml version='1.0' encoding='utf-8' standalone='yes' ?>\n<map>\n    <string name=\"token\">abc</string>\n</map>\n"
        let runner = FakeCommandRunner()
        runner.stub(["-s", serial, "shell", "run-as 'com.example.notes' cat 'shared_prefs/settings.xml'"], CommandResult(stdout: xml))
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        let file = AppInfoPreferencesFile(name: "settings.xml", devicePath: "shared_prefs/settings.xml")

        let data = try await controller.preferencesFileContents(file, app: package, on: androidDevice)

        #expect(String(decoding: data, as: UTF8.self) == xml)
        #expect(runner.argumentLists == [["-s", serial, "shell", "run-as 'com.example.notes' cat 'shared_prefs/settings.xml'"]])
    }

    @Test func androidRefusesUnsafeFileNamesWithoutRunningAnything() async {
        let runner = FakeCommandRunner()
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        for name in ["../databases/x.xml", "a b.xml", "x.xml;reboot", "it's.xml", "settings.plist", ".xml"] {
            let file = AppInfoPreferencesFile(name: name, devicePath: "shared_prefs/\(name)")
            await #expect(throws: CommandError.self) {
                try await controller.preferencesFileContents(file, app: package, on: androidDevice)
            }
        }
        // A valid name with a different path is refused too.
        let moved = AppInfoPreferencesFile(name: "settings.xml", devicePath: "databases/settings.xml")
        await #expect(throws: CommandError.self) {
            try await controller.preferencesFileContents(moved, app: package, on: androidDevice)
        }
        #expect(runner.argumentLists.isEmpty)
    }

    @Test func androidCatThatPrintsAnErrorIsNotTreatedAsTheFile() async {
        let runner = FakeCommandRunner()
        runner.stub(["-s", serial, "shell", "run-as 'com.example.notes' cat 'shared_prefs/settings.xml'"],
                    CommandResult(exitCode: 0, stdout: "cat: shared_prefs/settings.xml: No such file or directory\n"))
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        let file = AppInfoPreferencesFile(name: "settings.xml", devicePath: "shared_prefs/settings.xml")
        await #expect(throws: CommandError.invalidOutput(
            "Couldn't read settings.xml: cat: shared_prefs/settings.xml: No such file or directory")) {
            try await controller.preferencesFileContents(file, app: package, on: androidDevice)
        }
    }

    // MARK: File names and copies

    @Test func validatesSharedPreferencesNames() {
        for good in ["settings.xml", "com.example.notes_preferences.xml", "a-b_c.1.xml", "WebViewChromiumPrefs.xml"] {
            #expect(AppInfoPreferencesName.isValidSharedPreferencesName(good), "\(good)")
        }
        for bad in ["", ".xml", ".hidden.xml", "settings", "settings.xml.bak", "a/b.xml", "a b.xml", "x;y.xml", "x$(id).xml", "é.xml"] {
            #expect(!AppInfoPreferencesName.isValidSharedPreferencesName(bad), "\(bad)")
        }
    }

    @Test func savesACopyOnTheMac() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("AppInfoTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        let url = try AppInfoPreferencesCopy.save(Data("<map/>".utf8), fileName: "settings.xml", app: package, under: base)
        #expect(url.path == base.appendingPathComponent("com.example.notes/settings.xml").path)
        #expect(try Data(contentsOf: url) == Data("<map/>".utf8))
        // A second copy replaces the first.
        _ = try AppInfoPreferencesCopy.save(Data("<map></map>".utf8), fileName: "settings.xml", app: package, under: base)
        #expect(try Data(contentsOf: url) == Data("<map></map>".utf8))

        #expect(throws: CommandError.self) {
            try AppInfoPreferencesCopy.save(Data(), fileName: "../evil.xml", app: package, under: base)
        }
        #expect(throws: CommandError.self) {
            try AppInfoPreferencesCopy.save(Data(), fileName: "ok.xml", app: "../x", under: base)
        }
    }

    @Test func versionLabels() {
        #expect(AppInfoDetails(platform: .ios, app: "a.b", version: "1.0", build: "1.0").versionLabel == "1.0")
        #expect(AppInfoDetails(platform: .ios, app: "a.b", build: "7").versionLabel == "(7)")
        #expect(AppInfoDetails(platform: .ios, app: "a.b").versionLabel == nil)
    }
}
