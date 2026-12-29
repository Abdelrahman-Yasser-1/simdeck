import Foundation
import Testing
@testable import SimDeckCore

/// Makes a throwaway folder for one test and removes it afterwards.
private final class AppDataTempFolder {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("AppDataTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: url) }

    @discardableResult
    func write(_ relativePath: String, bytes: Int) throws -> URL {
        let file = url.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 7, count: bytes).write(to: file)
        return file
    }

    func exists(_ relativePath: String) -> Bool {
        FileManager.default.fileExists(atPath: url.appendingPathComponent(relativePath).path)
    }

    func contents(_ relativePath: String) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: url.appendingPathComponent(relativePath).path)) ?? []
    }
}

/// Uses the real file system but remembers the temporary folders it hands out.
private final class AppDataRecordingFileSystem: AppDataFileSystem, @unchecked Sendable {
    private let base = AppDataLocalFileSystem()
    private let lock = NSLock()
    private var temps: [URL] = []
    var failCopy = false

    var temporaryFolders: [URL] { lock.withLock { temps } }

    func isRealDirectory(at url: URL) -> Bool { base.isRealDirectory(at: url) }
    func contentsOfDirectory(at url: URL) throws -> [URL] { try base.contentsOfDirectory(at: url) }
    func removeItem(at url: URL) throws { try base.removeItem(at: url) }
    func sizeOfItem(at url: URL) -> Int64 { base.sizeOfItem(at: url) }
    func copyItem(at source: URL, to destination: URL) throws {
        if failCopy { throw CocoaError(.fileWriteNoPermission) }
        try base.copyItem(at: source, to: destination)
    }
    func makeTemporaryDirectory() throws -> URL {
        let url = try base.makeTemporaryDirectory()
        lock.withLock { temps.append(url) }
        return url
    }
}

@Suite struct AppDataTests {
    let udid = "1111-2222"
    let bundle = "com.example.App"
    let serial = "emulator-5554"
    let package = "com.example.app"

    var iPhone: Device { Device(id: udid, name: "iPhone 16", osVersion: "iOS 18.2", platform: .ios) }
    var pixel: Device { Device(id: serial, name: "Pixel 7", osVersion: "Android 14", platform: .android, apiLevel: 34) }

    func ios(_ runner: FakeCommandRunner) -> IOSSimulatorController {
        IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
    }

    func android(_ runner: FakeCommandRunner) -> AndroidEmulatorController {
        AndroidEmulatorController(runner: runner, adb: .fakeAdb)
    }

    // MARK: iOS cache

    @Test func iosCacheEmptiesCachesAndTmpButKeepsTheFolders() async throws {
        let temp = try AppDataTempFolder()
        try temp.write("Data/Library/Caches/images/a.bin", bytes: 1000)
        try temp.write("Data/Library/Caches/b.bin", bytes: 200)
        try temp.write("Data/Library/Caches/.hidden", bytes: 30)
        try temp.write("Data/tmp/upload.part", bytes: 4)
        try temp.write("Data/Documents/keep.db", bytes: 50)
        try temp.write("Data/Library/Preferences/keep.plist", bytes: 9)
        let container = temp.url.appendingPathComponent("Data").path

        let runner = FakeCommandRunner()
        runner.stub(["simctl", "get_app_container", udid, bundle, "data"], CommandResult(stdout: container + "\n"))
        runner.stub(["simctl", "terminate", udid, bundle], CommandResult(stdout: ""))

        let report = try await ios(runner).clearAppCache(app: bundle, on: iPhone)

        #expect(runner.argumentLists == [
            ["simctl", "get_app_container", udid, bundle, "data"],
            ["simctl", "terminate", udid, bundle],
        ])
        #expect(report == AppDataCacheReport(
            app: bundle, bytesFreed: 1234, itemsRemoved: 4, clearedAreas: ["Library/Caches", "tmp"]))
        #expect(temp.exists("Data/Library/Caches"))
        #expect(temp.exists("Data/tmp"))
        #expect(temp.contents("Data/Library/Caches").isEmpty)
        #expect(temp.contents("Data/tmp").isEmpty)
        #expect(temp.exists("Data/Documents/keep.db"))
        #expect(temp.exists("Data/Library/Preferences/keep.plist"))
    }

    @Test func iosCacheIgnoresMissingFoldersAndAnAppThatIsNotRunning() async throws {
        let temp = try AppDataTempFolder()
        try temp.write("Data/tmp/x", bytes: 10)
        let runner = FakeCommandRunner()
        runner.stub(["simctl", "get_app_container", udid, bundle, "data"],
                    CommandResult(stdout: temp.url.appendingPathComponent("Data").path))
        runner.stub(["simctl", "terminate", udid, bundle],
                    CommandResult(exitCode: 3, stdout: "", stderr: "found nothing to terminate"))

        let report = try await ios(runner).clearAppCache(app: " \(bundle) ", on: iPhone)

        #expect(report == AppDataCacheReport(app: bundle, bytesFreed: 10, itemsRemoved: 1, clearedAreas: ["tmp"]))
    }

    @Test func iosCacheExplainsAnAppThatIsNotInstalled() async throws {
        let runner = FakeCommandRunner()
        runner.stub(["simctl", "get_app_container", udid, bundle, "data"],
                    CommandResult(exitCode: 2, stdout: "", stderr: "No such file or directory"))
        do {
            _ = try await ios(runner).clearAppCache(app: bundle, on: iPhone)
            Issue.record("expected an error")
        } catch let error as CommandError {
            #expect(error.localizedDescription
                == "Couldn't find com.example.App on iPhone 16. Is it installed? (No such file or directory)")
        }
        #expect(runner.argumentLists.count == 1)
    }

    @Test func iosCacheRefusesAStrangeContainerPath() async throws {
        let runner = FakeCommandRunner()
        runner.stub(["simctl", "get_app_container", udid, bundle, "data"], CommandResult(stdout: "/\n"))
        await #expect(throws: CommandError.invalidOutput("simctl gave an unexpected folder for com.example.App: \"/\".")) {
            _ = try await ios(runner).clearAppCache(app: bundle, on: iPhone)
        }
        #expect(runner.argumentLists.count == 1)
    }

    // MARK: iOS all data

    @Test func iosDeleteAllDataReinstallsACopyInOrderAndCleansUp() async throws {
        let temp = try AppDataTempFolder()
        try temp.write("Bundle/App.app/Info.plist", bytes: 20)
        try temp.write("Bundle/App.app/App", bytes: 100)
        let appPath = temp.url.appendingPathComponent("Bundle/App.app").path

        let runner = FakeCommandRunner()
        runner.stub(["simctl", "get_app_container", udid, bundle, "app"], CommandResult(stdout: appPath + "\n"))
        runner.stub(["simctl", "terminate", udid, bundle], CommandResult(exitCode: 3, stdout: "", stderr: "not running"))
        runner.stub(["simctl", "uninstall", udid, bundle], CommandResult(stdout: ""))
        // Only answers when the copy really exists at install time.
        runner.stub(where: { args in
            args.count == 4 && Array(args[0...2]) == ["simctl", "install", "1111-2222"]
                && FileManager.default.fileExists(atPath: args[3] + "/Info.plist")
                && FileManager.default.fileExists(atPath: args[3] + "/App")
        }, CommandResult(stdout: ""))

        let fileSystem = AppDataRecordingFileSystem()
        try await ios(runner).deleteAllAppData(app: bundle, on: iPhone, fileSystem: fileSystem)

        let tempFolder = try #require(fileSystem.temporaryFolders.first)
        #expect(runner.argumentLists == [
            ["simctl", "get_app_container", udid, bundle, "app"],
            ["simctl", "terminate", udid, bundle],
            ["simctl", "uninstall", udid, bundle],
            ["simctl", "install", udid, tempFolder.appendingPathComponent("App.app").path],
        ])
        #expect(!FileManager.default.fileExists(atPath: tempFolder.path))
        #expect(temp.exists("Bundle/App.app/Info.plist"))
    }

    @Test func iosDeleteAllDataSaysWhenReinstallFailsAndStillCleansUp() async throws {
        let temp = try AppDataTempFolder()
        try temp.write("Bundle/App.app/Info.plist", bytes: 20)
        let runner = FakeCommandRunner()
        runner.stub(["simctl", "get_app_container", udid, bundle, "app"],
                    CommandResult(stdout: temp.url.appendingPathComponent("Bundle/App.app").path))
        runner.stub(["simctl", "terminate", udid, bundle], CommandResult(stdout: ""))
        runner.stub(["simctl", "uninstall", udid, bundle], CommandResult(stdout: ""))
        runner.stub(where: { $0.count == 4 && $0[1] == "install" },
                    CommandResult(exitCode: 1, stdout: "", stderr: "Install failed"))

        let fileSystem = AppDataRecordingFileSystem()
        do {
            try await ios(runner).deleteAllAppData(app: bundle, on: iPhone, fileSystem: fileSystem)
            Issue.record("expected an error")
        } catch let error as CommandError {
            #expect(error.localizedDescription == "The app's data was deleted, but putting com.example.App back failed."
                + " Install it again from Xcode. (Install failed)")
        }
        let tempFolder = try #require(fileSystem.temporaryFolders.first)
        #expect(!FileManager.default.fileExists(atPath: tempFolder.path))
    }

    @Test func iosDeleteAllDataStopsBeforeUninstallingWhenUninstallFailsOrCopyFails() async throws {
        let temp = try AppDataTempFolder()
        try temp.write("Bundle/App.app/Info.plist", bytes: 20)
        let appPath = temp.url.appendingPathComponent("Bundle/App.app").path

        // Uninstall fails: no install, temp copy removed.
        let runner = FakeCommandRunner()
        runner.stub(["simctl", "get_app_container", udid, bundle, "app"], CommandResult(stdout: appPath))
        runner.stub(["simctl", "terminate", udid, bundle], CommandResult(stdout: ""))
        runner.stub(["simctl", "uninstall", udid, bundle], CommandResult(exitCode: 1, stdout: "", stderr: "busy"))
        let fileSystem = AppDataRecordingFileSystem()
        await #expect(throws: CommandError.self) {
            try await ios(runner).deleteAllAppData(app: bundle, on: iPhone, fileSystem: fileSystem)
        }
        #expect(!runner.argumentLists.contains { $0.contains("install") })
        let tempFolder = try #require(fileSystem.temporaryFolders.first)
        #expect(!FileManager.default.fileExists(atPath: tempFolder.path))

        // Copy fails: nothing is stopped or uninstalled.
        let runner2 = FakeCommandRunner()
        runner2.stub(["simctl", "get_app_container", udid, bundle, "app"], CommandResult(stdout: appPath))
        let failing = AppDataRecordingFileSystem()
        failing.failCopy = true
        await #expect(throws: CommandError.self) {
            try await ios(runner2).deleteAllAppData(app: bundle, on: iPhone, fileSystem: failing)
        }
        #expect(runner2.argumentLists == [["simctl", "get_app_container", udid, bundle, "app"]])
        let tempFolder2 = try #require(failing.temporaryFolders.first)
        #expect(!FileManager.default.fileExists(atPath: tempFolder2.path))
    }

    // MARK: Android cache

    var forceStop: [String] { ["-s", serial, "shell", "am force-stop 'com.example.app'"] }
    var runAs: [String] { ["-s", serial, "shell", "run-as 'com.example.app' sh -c 'rm -rf cache/* code_cache/*'"] }
    var external: [String] { ["-s", serial, "shell", "rm -rf /sdcard/Android/data/com.example.app/cache/*"] }
    var idCheck: [String] { ["-s", serial, "shell", "id -u"] }
    var rootClear: [String] {
        ["-s", serial, "shell", "rm -rf /data/data/com.example.app/cache/* /data/data/com.example.app/code_cache/*"]
    }

    @Test func androidCacheClearsWithRunAsForDebugBuilds() async throws {
        let runner = FakeCommandRunner()
        runner.stub(forceStop, CommandResult(stdout: ""))
        runner.stub(runAs, CommandResult(stdout: ""))
        runner.stub(external, CommandResult(stdout: ""))

        let report = try await android(runner).clearAppCache(app: package, on: pixel)

        #expect(runner.argumentLists == [forceStop, runAs, external])
        #expect(report == AppDataCacheReport(app: package, clearedAreas: ["cache", "code_cache", "shared storage cache"]))
    }

    @Test func androidCacheFallsBackToRootWhenRunAsFails() async throws {
        let runner = FakeCommandRunner()
        runner.stub(forceStop, CommandResult(stdout: ""))
        runner.stub(runAs, CommandResult(exitCode: 1, stdout: "", stderr: "run-as: package not debuggable: com.example.app"))
        runner.stub(idCheck, CommandResult(stdout: "0\n"))
        runner.stub(rootClear, CommandResult(stdout: ""))
        runner.stub(external, CommandResult(exitCode: 1, stdout: "", stderr: "No such file or directory"))

        let report = try await android(runner).clearAppCache(app: package, on: pixel)

        #expect(runner.argumentLists == [forceStop, runAs, idCheck, rootClear, external])
        #expect(report == AppDataCacheReport(app: package, clearedAreas: ["cache", "code_cache"]))
    }

    @Test func androidCacheSpotsRunAsErrorsEvenWithExitCodeZero() async throws {
        // Old adb shells always exit 0, so the error text is what counts.
        let runner = FakeCommandRunner()
        runner.stub(forceStop, CommandResult(stdout: ""))
        runner.stub(runAs, CommandResult(stdout: "run-as: unknown package: com.example.app\n"))
        runner.stub(idCheck, CommandResult(stdout: "0"))
        runner.stub(rootClear, CommandResult(stdout: ""))
        runner.stub(external, CommandResult(stdout: ""))

        _ = try await android(runner).clearAppCache(app: package, on: pixel)

        #expect(runner.argumentLists == [forceStop, runAs, idCheck, rootClear, external])
    }

    @Test func androidCacheWithoutRootExplainsWhatToDo() async throws {
        let runner = FakeCommandRunner()
        runner.stub(forceStop, CommandResult(stdout: ""))
        runner.stub(runAs, CommandResult(exitCode: 1, stdout: "", stderr: "run-as: package not debuggable: com.example.app"))
        runner.stub(idCheck, CommandResult(stdout: "2000\n"))

        await #expect(throws: CommandError.unsupported(
            "Couldn't clear the cache of com.example.app: only debug builds can have their cache cleared on their own"
                + " (run-as: package not debuggable: com.example.app)."
                + " On emulator images without Google Play you can run \"adb root\" first and try again."
                + " Or use \"Delete all app data\", which removes everything the app saved.")) {
            _ = try await android(runner).clearAppCache(app: package, on: pixel)
        }
        #expect(runner.argumentLists == [forceStop, runAs, idCheck])
        #expect(!runner.argumentLists.contains { $0.contains("root") })
    }

    // MARK: Android all data

    @Test func androidDeleteAllDataUsesPmClear() async throws {
        let runner = FakeCommandRunner()
        runner.stub(["-s", serial, "shell", "pm clear 'com.example.app'"], CommandResult(stdout: "Success\n"))
        try await android(runner).deleteAllAppData(app: package, on: pixel)
        #expect(runner.argumentLists == [["-s", serial, "shell", "pm clear 'com.example.app'"]])
    }

    @Test func androidDeleteAllDataReportsPmClearFailures() async throws {
        let runner = FakeCommandRunner()
        runner.stub(["-s", serial, "shell", "pm clear 'com.example.app'"], CommandResult(stdout: "Failed\n"))
        do {
            try await android(runner).deleteAllAppData(app: package, on: pixel)
            Issue.record("expected an error")
        } catch let error as CommandError {
            #expect(error.localizedDescription == "Couldn't delete the data of com.example.app: Failed")
        }

        let failing = FakeCommandRunner()
        failing.stub(["-s", serial, "shell", "pm clear 'com.example.app'"],
                     CommandResult(exitCode: 1, stdout: "", stderr: "Security exception: Shell cannot clear data"))
        await #expect(throws: CommandError.self) {
            try await android(failing).deleteAllAppData(app: package, on: pixel)
        }
    }

    // MARK: Validation

    @Test func invalidOrMissingIdentifiersRunNothing() async throws {
        let runner = FakeCommandRunner()
        let iosController = ios(runner)
        let androidController = android(runner)

        await #expect(throws: CommandError.invalidInput("\"com.x;rm -rf ~\" doesn't look like a valid iOS app identifier.")) {
            _ = try await iosController.clearAppCache(app: "com.x;rm -rf ~", on: iPhone)
        }
        await #expect(throws: CommandError.invalidInput("Enter the app's iOS bundle ID first.")) {
            try await iosController.deleteAllAppData(app: "  ", on: iPhone)
        }
        await #expect(throws: CommandError.invalidInput("\"com.x' && reboot\" doesn't look like a valid Android app identifier.")) {
            _ = try await androidController.clearAppCache(app: "com.x' && reboot", on: pixel)
        }
        await #expect(throws: CommandError.invalidInput("\"com.x/../y\" doesn't look like a valid Android app identifier.")) {
            try await androidController.deleteAllAppData(app: "com.x/../y", on: pixel)
        }
        await #expect(throws: CommandError.invalidInput("Enter the app's Android package name first.")) {
            try await androidController.deleteAllAppData(app: "", on: pixel)
        }
        // The wrong kind of device is refused too.
        await #expect(throws: CommandError.invalidInput("Pixel 7 isn't an iOS simulator.")) {
            _ = try await iosController.clearAppCache(app: bundle, on: pixel)
        }
        await #expect(throws: CommandError.invalidInput("iPhone 16 isn't an Android emulator.")) {
            try await androidController.deleteAllAppData(app: package, on: iPhone)
        }
        #expect(runner.argumentLists.isEmpty)
    }

    @Test func localFileSystemMeasuresFoldersWithoutFollowingLinks() throws {
        let temp = try AppDataTempFolder()
        try temp.write("outside/big.bin", bytes: 5000)
        try temp.write("folder/a.bin", bytes: 10)
        try temp.write("folder/sub/b.bin", bytes: 15)
        let link = temp.url.appendingPathComponent("folder/link")
        try FileManager.default.createSymbolicLink(
            at: link, withDestinationURL: temp.url.appendingPathComponent("outside"))

        let fs = AppDataLocalFileSystem()
        #expect(fs.sizeOfItem(at: temp.url.appendingPathComponent("folder")) == 25)
        try fs.removeItem(at: link)
        #expect(temp.exists("outside/big.bin"))
        #expect(fs.sizeOfItem(at: temp.url.appendingPathComponent("missing")) == 0)
        #expect(fs.isRealDirectory(at: temp.url.appendingPathComponent("folder")))
        #expect(!fs.isRealDirectory(at: temp.url.appendingPathComponent("folder/a.bin")))
        #expect(!fs.isRealDirectory(at: temp.url.appendingPathComponent("missing")))
        let dirLink = temp.url.appendingPathComponent("dirlink")
        try FileManager.default.createSymbolicLink(at: dirLink, withDestinationURL: temp.url.appendingPathComponent("outside"))
        #expect(!fs.isRealDirectory(at: dirLink))
    }
}
