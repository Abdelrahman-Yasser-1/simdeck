import Foundation
import Testing
@testable import SimDeckCore

// MARK: - Helpers

/// Wraps `FakeCommandRunner` so a test can answer the same command differently each time
/// (the package list before and after an install) and act on a command (a fake unzip).
private final class InstallTestRunner: CommandRunner, @unchecked Sendable {
    let fake = FakeCommandRunner()
    private let lock = NSLock()
    private var queued: [[String]: [CommandResult]] = [:]
    private let onRun: @Sendable (Command) -> Void

    init(onRun: @escaping @Sendable (Command) -> Void = { _ in }) {
        self.onRun = onRun
    }

    var argumentLists: [[String]] { fake.argumentLists }

    func stub(_ arguments: [String], _ result: CommandResult) { fake.stub(arguments, result) }

    /// Answers `arguments` with each result in turn.
    func queue(_ arguments: [String], _ results: [CommandResult]) {
        lock.withLock { queued[arguments, default: []].append(contentsOf: results) }
    }

    func run(_ command: Command) async throws -> CommandResult {
        onRun(command)
        let next: CommandResult? = lock.withLock {
            guard var list = queued[command.arguments], !list.isEmpty else { return nil }
            let first = list.removeFirst()
            queued[command.arguments] = list
            return first
        }
        if let next { fake.stub(command.arguments, next) }
        return try await fake.run(command)
    }

    func launch(_ command: Command) throws -> any RunningCommand {
        try fake.launch(command)
    }
}

/// A fresh folder for one test's files. Call `remove()` in a `defer`.
private struct InstallScratch {
    let root: URL

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("InstallTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    func remove() { try? FileManager.default.removeItem(at: root) }

    /// A folder for SimDeck's own temporary work, so a test can check it is left empty.
    var workFolder: URL {
        let url = root.appendingPathComponent("work", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @discardableResult
    func file(_ name: String, _ text: String = "data") throws -> URL {
        let url = root.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    @discardableResult
    func folder(_ name: String) throws -> URL {
        let url = root.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Makes `<name>.app` with an Info.plist holding `plist`.
    @discardableResult
    func appBundle(_ name: String, in parent: URL? = nil, plist: [String: String]?) throws -> URL {
        let app = (parent ?? root).appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        if let plist {
            try InstallScratch.writePlist(plist, to: app.appendingPathComponent("Info.plist"))
        }
        return app
    }

    static func writePlist(_ values: [String: String], to url: URL) throws {
        let data = try PropertyListSerialization.data(fromPropertyList: values, format: .xml, options: 0)
        try data.write(to: url)
    }
}

private let simulator = Device(id: "SIM-UDID-1", name: "iPhone 16", osVersion: "iOS 18.2", platform: .ios)
private let emulator = Device(id: "emulator-5554", name: "Pixel 8", osVersion: "Android 14", platform: .android, apiLevel: 34)
private let fakeUnzipTool = URL(fileURLWithPath: "/fake/unzip")

private let simulatorPlist = [
    "CFBundleIdentifier": "com.example.Demo",
    "CFBundleDisplayName": "Demo",
    "DTPlatformName": "iphonesimulator",
]

private func messageOf(_ error: any Error) -> String {
    (error as? CommandError)?.errorDescription ?? "\(error)"
}

// MARK: - File kinds

@Suite("Install file kinds")
struct InstallFileKindTests {
    @Test func detectsTheThreeInstallableKinds() throws {
        let scratch = try InstallScratch()
        defer { scratch.remove() }
        #expect(try InstallFileKind.detect(try scratch.folder("Demo.app")) == .app)
        #expect(try InstallFileKind.detect(try scratch.file("Demo.ipa")) == .ipa)
        #expect(try InstallFileKind.detect(try scratch.file("demo.apk")) == .apk)
        #expect(try InstallFileKind.detect(try scratch.file("LOUD.APK")) == .apk)
    }

    @Test func platformsAndExtensions() {
        #expect(InstallFileKind.app.platform == .ios)
        #expect(InstallFileKind.ipa.platform == .ios)
        #expect(InstallFileKind.apk.platform == .android)
        #expect(InstallFileKind.extensions(for: .ios) == ["app", "ipa"])
        #expect(InstallFileKind.extensions(for: .android) == ["apk"])
    }

    @Test func missingFileIsReported() throws {
        let scratch = try InstallScratch()
        defer { scratch.remove() }
        let missing = scratch.root.appendingPathComponent("gone.apk")
        #expect(throws: CommandError.invalidInput("\"gone.apk\" wasn't found. It may have been moved or deleted.")) {
            try InstallFileKind.detect(missing)
        }
    }

    @Test func appBundleMustBeAFolderAndPackagesMustBeFiles() throws {
        let scratch = try InstallScratch()
        defer { scratch.remove() }
        #expect(throws: CommandError.self) { try InstallFileKind.detect(try scratch.file("Fake.app")) }
        #expect(throws: CommandError.self) { try InstallFileKind.detect(try scratch.folder("Folder.apk")) }
        #expect(throws: CommandError.self) { try InstallFileKind.detect(try scratch.folder("Folder.ipa")) }
    }

    @Test func aabIsExplained() throws {
        let scratch = try InstallScratch()
        defer { scratch.remove() }
        do {
            _ = try InstallFileKind.detect(try scratch.file("release.aab"))
            Issue.record("expected an error")
        } catch let error as CommandError {
            guard case .unsupported(let message) = error else { Issue.record("wrong error \(error)"); return }
            #expect(message.contains("Build an APK"))
            #expect(message.contains("bundletool"))
        }
    }

    @Test func archivesZipsAndOtherFilesAreUnsupported() throws {
        let scratch = try InstallScratch()
        defer { scratch.remove() }
        for url in [try scratch.folder("Demo.xcarchive"), try scratch.file("Demo.zip"), try scratch.file("notes.txt")] {
            do {
                _ = try InstallFileKind.detect(url)
                Issue.record("expected \(url.lastPathComponent) to be refused")
            } catch let error as CommandError {
                guard case .unsupported = error else { Issue.record("wrong error \(error)"); continue }
            }
        }
        #expect(throws: CommandError.unsupported("Unzip \"Demo.zip\" first, then drop the .app or .apk that's inside.")) {
            try InstallFileKind.detect(scratch.root.appendingPathComponent("Demo.zip"))
        }
    }

    @Test func systemUnzipCommand() {
        let command = InstallEnvironment.systemUnzip(
            URL(fileURLWithPath: "/in/My App.ipa"), URL(fileURLWithPath: "/tmp/out"))
        #if os(macOS)
        #expect(command.executable.path == "/usr/bin/ditto")
        #expect(command.arguments == ["-x", "-k", "/in/My App.ipa", "/tmp/out"])
        #else
        #expect(command.executable.path == "/usr/bin/unzip")
        #expect(command.arguments == ["-q", "/in/My App.ipa", "-d", "/tmp/out"])
        #endif
    }
}

// MARK: - iOS

@Suite("Install on iOS")
struct InstallIOSTests {
    @Test func installsASimulatorAppBundle() async throws {
        let scratch = try InstallScratch()
        defer { scratch.remove() }
        let app = try scratch.appBundle("Demo App.app", plist: simulatorPlist)
        let runner = InstallTestRunner()
        runner.stub(["simctl", "install", simulator.id, app.path], CommandResult())
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)

        let result = try await controller.install(fileAt: app, on: simulator)

        #expect(runner.argumentLists == [["simctl", "install", "SIM-UDID-1", app.path]])
        #expect(result == InstallResult(kind: .app, appIdentifier: "com.example.Demo", appName: "Demo"))
    }

    @Test func fallsBackToBundleNameAndDropsInvalidIdentifiers() async throws {
        let scratch = try InstallScratch()
        defer { scratch.remove() }
        let app = try scratch.appBundle("Odd.app", plist: [
            "CFBundleIdentifier": "not valid; id", "CFBundleName": "Odd", "DTPlatformName": "iphonesimulator",
        ])
        let runner = InstallTestRunner()
        runner.stub(["simctl", "install", simulator.id, app.path], CommandResult())
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)

        let result = try await controller.install(fileAt: app, on: simulator)
        #expect(result == InstallResult(kind: .app, appIdentifier: nil, appName: "Odd"))
    }

    @Test func refusesADeviceAppBundleWithoutRunningSimctl() async throws {
        let scratch = try InstallScratch()
        defer { scratch.remove() }
        let app = try scratch.appBundle("Device.app", plist: [
            "CFBundleIdentifier": "com.example.Demo", "DTPlatformName": "iphoneos",
        ])
        let runner = InstallTestRunner()
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)

        await #expect(throws: CommandError.self) { _ = try await controller.install(fileAt: app, on: simulator) }
        #expect(runner.argumentLists.isEmpty)
    }

    @Test func refusesAMacApp() async throws {
        let scratch = try InstallScratch()
        defer { scratch.remove() }
        let app = try scratch.appBundle("Mac.app", plist: ["DTPlatformName": "macosx"])
        let controller = IOSSimulatorController(runner: InstallTestRunner(), xcrun: .fakeXcrun)
        await #expect(throws: CommandError.unsupported("\"Mac.app\" is a Mac app, not an iOS simulator build.")) {
            _ = try await controller.install(fileAt: app, on: simulator)
        }
    }

    @Test func appWithoutInfoPlistIsRefused() async throws {
        let scratch = try InstallScratch()
        defer { scratch.remove() }
        let app = try scratch.appBundle("Bare.app", plist: nil)
        let runner = InstallTestRunner()
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        await #expect(throws: CommandError.self) { _ = try await controller.install(fileAt: app, on: simulator) }
        #expect(runner.argumentLists.isEmpty)
    }

    @Test func simctlFailureIsPassedOn() async throws {
        let scratch = try InstallScratch()
        defer { scratch.remove() }
        let app = try scratch.appBundle("Demo.app", plist: simulatorPlist)
        let runner = InstallTestRunner()
        runner.stub(["simctl", "install", simulator.id, app.path],
                    CommandResult(exitCode: 1, stdout: "", stderr: "Unable to install \"Demo\""))
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        do {
            _ = try await controller.install(fileAt: app, on: simulator)
            Issue.record("expected an error")
        } catch {
            #expect(messageOf(error) == "Unable to install \"Demo\"")
        }
    }

    /// A fake unzip that writes `Payload/<name>.app` with `plist` into the destination it was given.
    private func ipaRunner(appName: String = "Demo.app", plist: [String: String]?, exitCode: Int32 = 0) -> InstallTestRunner {
        let runner = InstallTestRunner { command in
            guard command.executable == fakeUnzipTool, exitCode == 0, let plist,
                  let destination = command.arguments.last else { return }
            let app = URL(fileURLWithPath: destination)
                .appendingPathComponent("Payload", isDirectory: true)
                .appendingPathComponent(appName, isDirectory: true)
            try? FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
            try? InstallScratch.writePlist(plist, to: app.appendingPathComponent("Info.plist"))
        }
        runner.fake.stub(where: { $0.count == 2 && $0[0].hasSuffix(".ipa") },
                         CommandResult(exitCode: exitCode, stdout: "", stderr: exitCode == 0 ? "" : "bad zip"))
        runner.fake.stub(where: { $0.count == 4 && $0[0] == "simctl" && $0[1] == "install" }, CommandResult())
        return runner
    }

    private func environment(_ scratch: InstallScratch) -> InstallEnvironment {
        InstallEnvironment(
            unzipCommand: { archive, destination in
                Command(executable: fakeUnzipTool, arguments: [archive.path, destination.path])
            },
            temporaryDirectory: scratch.workFolder)
    }

    private func leftovers(_ scratch: InstallScratch) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: scratch.workFolder.path)) ?? ["unreadable"]
    }

    @Test func installsASimulatorIPAAndCleansUp() async throws {
        let scratch = try InstallScratch()
        defer { scratch.remove() }
        let ipa = try scratch.file("Demo.ipa")
        let runner = ipaRunner(plist: simulatorPlist)
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)

        let result = try await controller.install(fileAt: ipa, on: simulator, environment: environment(scratch))

        #expect(result == InstallResult(kind: .ipa, appIdentifier: "com.example.Demo", appName: "Demo"))
        let calls = runner.argumentLists
        try #require(calls.count == 2)
        #expect(calls[0].first == ipa.path)
        let unzipFolder = try #require(calls[0].last)
        #expect(unzipFolder.hasPrefix(scratch.workFolder.path + "/SimDeck-Install-"))
        #expect(calls[1] == ["simctl", "install", "SIM-UDID-1", unzipFolder + "/Payload/Demo.app"])
        #expect(leftovers(scratch).isEmpty)
    }

    @Test func refusesADeviceIPAAndCleansUp() async throws {
        let scratch = try InstallScratch()
        defer { scratch.remove() }
        let ipa = try scratch.file("Store.ipa")
        let runner = ipaRunner(plist: ["CFBundleIdentifier": "com.example.Demo", "DTPlatformName": "iphoneos"])
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)

        await #expect(throws: CommandError.unsupported(
            "This .ipa is built for real iPhones, so the simulator can't run it. Build for a simulator destination in Xcode.")) {
            _ = try await controller.install(fileAt: ipa, on: simulator, environment: environment(scratch))
        }
        #expect(runner.argumentLists.count == 1)  // only the unzip, no simctl install
        #expect(leftovers(scratch).isEmpty)
    }

    @Test func damagedIPAIsReportedAndCleanedUp() async throws {
        let scratch = try InstallScratch()
        defer { scratch.remove() }
        let ipa = try scratch.file("Broken.ipa")
        let runner = ipaRunner(plist: simulatorPlist, exitCode: 9)
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        do {
            _ = try await controller.install(fileAt: ipa, on: simulator, environment: environment(scratch))
            Issue.record("expected an error")
        } catch {
            #expect(messageOf(error) == "\"Broken.ipa\" couldn't be unzipped. It may be damaged. (bad zip)")
        }
        #expect(runner.argumentLists.count == 1)
        #expect(leftovers(scratch).isEmpty)
    }

    @Test func ipaWithoutPayloadIsRefused() async throws {
        let scratch = try InstallScratch()
        defer { scratch.remove() }
        let ipa = try scratch.file("Empty.ipa")
        let runner = ipaRunner(plist: nil)
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        await #expect(throws: CommandError.self) {
            _ = try await controller.install(fileAt: ipa, on: simulator, environment: environment(scratch))
        }
        #expect(runner.argumentLists.count == 1)
        #expect(leftovers(scratch).isEmpty)
    }

    @Test func apkOnASimulatorIsRefused() async throws {
        let scratch = try InstallScratch()
        defer { scratch.remove() }
        let apk = try scratch.file("demo.apk")
        let runner = InstallTestRunner()
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        await #expect(throws: CommandError.invalidInput(
            "This .apk file is an Android app, so it can't go on an iOS simulator. Pick an Android emulator.")) {
            _ = try await controller.install(fileAt: apk, on: simulator)
        }
        #expect(runner.argumentLists.isEmpty)
    }

    @Test func launchAndUninstallCommands() async throws {
        let runner = InstallTestRunner()
        runner.stub(["simctl", "launch", simulator.id, "com.example.Demo"], CommandResult(stdout: "com.example.Demo: 4242\n"))
        runner.stub(["simctl", "uninstall", simulator.id, "com.example.Demo"], CommandResult())
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)

        try await controller.launchInstalledApp(" com.example.Demo ", on: simulator)
        try await controller.uninstallApp("com.example.Demo", on: simulator)

        #expect(runner.argumentLists == [
            ["simctl", "launch", "SIM-UDID-1", "com.example.Demo"],
            ["simctl", "uninstall", "SIM-UDID-1", "com.example.Demo"],
        ])
    }

    @Test func invalidBundleIDsAreRefused() async throws {
        let runner = InstallTestRunner()
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        await #expect(throws: CommandError.self) { try await controller.launchInstalledApp("com.x; rm", on: simulator) }
        await #expect(throws: CommandError.self) { try await controller.uninstallApp("", on: simulator) }
        #expect(runner.argumentLists.isEmpty)
    }
}

// MARK: - Android

@Suite("Install on Android")
struct InstallAndroidTests {
    private let listArgs = ["-s", "emulator-5554", "shell", "pm list packages -f -3"]

    private func installArgs(_ apk: URL) -> [String] {
        ["-s", "emulator-5554", "install", "-r", "-t", apk.path]
    }

    private let otherLine = "package:/data/app/~~Zx9==/com.other.tool-Qa1==/base.apk=com.other.tool"

    @Test func installsAnAPKAndFindsTheNewPackage() async throws {
        let scratch = try InstallScratch()
        defer { scratch.remove() }
        let apk = try scratch.file("My App's build.apk")
        let runner = InstallTestRunner()
        runner.queue(listArgs, [
            CommandResult(stdout: otherLine + "\n"),
            CommandResult(stdout: otherLine + "\npackage:/data/app/~~Ab==/com.example.app-Cd==/base.apk=com.example.app\n"),
        ])
        runner.stub(installArgs(apk), CommandResult(stdout: "Performing Streamed Install\nSuccess\n"))
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)

        let result = try await controller.install(fileAt: apk, on: emulator)

        // The path goes to adb as one argument, with its space and quote untouched.
        #expect(runner.argumentLists == [listArgs, installArgs(apk), listArgs])
        #expect(installArgs(apk).last?.hasSuffix("My App's build.apk") == true)
        #expect(result == InstallResult(kind: .apk, appIdentifier: "com.example.app"))
    }

    @Test func findsThePackageWhenAnInstallReplacesTheApp() async throws {
        let scratch = try InstallScratch()
        defer { scratch.remove() }
        let apk = try scratch.file("app-debug.apk")
        let runner = InstallTestRunner()
        runner.queue(listArgs, [
            CommandResult(stdout: "package:/data/app/~~Old==/com.example.app-X==/base.apk=com.example.app\n" + otherLine),
            CommandResult(stdout: "package:/data/app/~~New==/com.example.app-Y==/base.apk=com.example.app\n" + otherLine),
        ])
        runner.stub(installArgs(apk), CommandResult(stdout: "Success\n"))
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)

        let result = try await controller.install(fileAt: apk, on: emulator)
        #expect(result.appIdentifier == "com.example.app")
    }

    @Test func packageIsUnknownWhenTheListsCantTell() async throws {
        let scratch = try InstallScratch()
        defer { scratch.remove() }
        let apk = try scratch.file("app.apk")
        let runner = InstallTestRunner()
        runner.queue(listArgs, [CommandResult(exitCode: 1, stdout: "", stderr: "pm: not found")])
        runner.stub(installArgs(apk), CommandResult(stdout: "Success\n"))
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)

        let result = try await controller.install(fileAt: apk, on: emulator)
        #expect(result == InstallResult(kind: .apk, appIdentifier: nil))
        #expect(runner.argumentLists == [listArgs, installArgs(apk)])

        #expect(InstallAdbOutput.installedPackage(before: "", after: otherLine + "\npackage:/x/base.apk=com.b.c") == nil)
        #expect(InstallAdbOutput.installedPackage(before: otherLine, after: otherLine) == nil)
    }

    private func failure(_ stderr: String, stdout: String = "", exitCode: Int32 = 1) async throws -> String {
        let scratch = try InstallScratch()
        defer { scratch.remove() }
        let apk = try scratch.file("app.apk")
        let runner = InstallTestRunner()
        runner.stub(listArgs, CommandResult(stdout: otherLine))
        runner.stub(installArgs(apk), CommandResult(exitCode: exitCode, stdout: stdout, stderr: stderr))
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        do {
            _ = try await controller.install(fileAt: apk, on: emulator)
            Issue.record("expected the install to fail")
            return ""
        } catch {
            // No second package list after a failed install.
            #expect(runner.argumentLists == [listArgs, installArgs(apk)])
            return messageOf(error)
        }
    }

    @Test func commonFailuresAreInPlainWords() async throws {
        let incompatible = try await failure(
            "adb: failed to install app.apk: Failure [INSTALL_FAILED_UPDATE_INCOMPATIBLE: Package com.example.app signatures do not match previously installed version; ignoring!]")
        #expect(incompatible.contains("different signature"))
        #expect(incompatible.contains("Uninstall it"))

        let abi = try await failure("adb: failed to install app.apk: Failure [INSTALL_FAILED_NO_MATCHING_ABIS: Failed to extract native libraries, res=-113]")
        #expect(abi.contains("isn't built for the emulator's processor"))

        let storage = try await failure("Failure [INSTALL_FAILED_INSUFFICIENT_STORAGE]")
        #expect(storage.contains("out of storage"))

        let downgrade = try await failure("adb: failed to install app.apk: Failure [INSTALL_FAILED_VERSION_DOWNGRADE]")
        #expect(downgrade.contains("newer version"))

        let other = try await failure("Failure [INSTALL_FAILED_SOMETHING_NEW: details]")
        #expect(other == "The emulator refused to install \"app.apk\" (INSTALL_FAILED_SOMETHING_NEW).")

        let plain = try await failure("adb: device offline")
        #expect(plain == "adb: device offline")
    }

    @Test func oldAdbThatExitsZeroOnFailureStillFails() async throws {
        let message = try await failure("", stdout: "\tpkg: /data/local/tmp/app.apk\nFailure [INSTALL_FAILED_OLDER_SDK]\n", exitCode: 0)
        #expect(message.contains("newer Android version"))
    }

    @Test func failureCodeParsing() {
        #expect(InstallAdbOutput.failureCode("x Failure [INSTALL_FAILED_TEST_ONLY: installPackageLI]") == "INSTALL_FAILED_TEST_ONLY")
        #expect(InstallAdbOutput.failureCode("Failure [DELETE_FAILED_INTERNAL_ERROR]") == "DELETE_FAILED_INTERNAL_ERROR")
        #expect(InstallAdbOutput.failureCode("Success") == nil)
        #expect(InstallAdbOutput.isSuccess("Performing Streamed Install\r\nSuccess\r\n"))
        #expect(!InstallAdbOutput.isSuccess("Not a Success here"))
        #expect(InstallAdbOutput.packageName(fromLine: "package:/data/app/~~a=b==/com.x.y-c==/base.apk=com.x.y") == "com.x.y")
        #expect(InstallAdbOutput.packageName(fromLine: "package:/p=bad name") == nil)
    }

    @Test func iosFilesOnAnEmulatorAreRefused() async throws {
        let scratch = try InstallScratch()
        defer { scratch.remove() }
        let ipa = try scratch.file("Demo.ipa")
        let runner = InstallTestRunner()
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        await #expect(throws: CommandError.invalidInput(
            "This .ipa file is an iOS app, so it can't go on an Android emulator. Pick an iOS simulator.")) {
            _ = try await controller.install(fileAt: ipa, on: emulator)
        }
        #expect(runner.argumentLists.isEmpty)
    }

    @Test func launchUsesMonkeyWithAQuotedPackage() async throws {
        let runner = InstallTestRunner()
        let launch = ["-s", "emulator-5554", "shell", "monkey -p 'com.example.app' -c android.intent.category.LAUNCHER 1"]
        runner.stub(launch, CommandResult(stdout: "Events injected: 1\n"))
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)

        try await controller.launchInstalledApp("com.example.app", on: emulator)
        #expect(runner.argumentLists == [launch])

        runner.stub(launch, CommandResult(exitCode: 252, stdout: "** No activities found to run, monkey aborted.\n"))
        do {
            try await controller.launchInstalledApp("com.example.app", on: emulator)
            Issue.record("expected an error")
        } catch {
            #expect(messageOf(error) == "com.example.app isn't installed on this emulator, or it has no screen to open.")
        }
    }

    @Test func uninstallCommandAndNotInstalled() async throws {
        let runner = InstallTestRunner()
        let uninstall = ["-s", "emulator-5554", "uninstall", "com.example.app"]
        runner.queue(uninstall, [
            CommandResult(stdout: "Success\n"),
            CommandResult(exitCode: 1, stdout: "Failure [DELETE_FAILED_INTERNAL_ERROR]\n"),
        ])
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)

        try await controller.uninstallApp("com.example.app", on: emulator)
        do {
            try await controller.uninstallApp("com.example.app", on: emulator)
            Issue.record("expected an error")
        } catch {
            #expect(messageOf(error) == "com.example.app isn't installed on this emulator.")
        }
        #expect(runner.argumentLists == [uninstall, uninstall])
    }

    @Test func unsafePackageNamesNeverReachTheShell() async throws {
        let runner = InstallTestRunner()
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        await #expect(throws: CommandError.self) {
            try await controller.launchInstalledApp("com.x'; reboot; '", on: emulator)
        }
        await #expect(throws: CommandError.self) { try await controller.uninstallApp("-k", on: emulator) }
        #expect(runner.argumentLists.isEmpty)
    }
}
