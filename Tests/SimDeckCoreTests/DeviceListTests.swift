import Foundation
import Testing
@testable import SimDeckCore

@Suite struct SimctlParserTests {
    static let json = """
    {
      "devices" : {
        "com.apple.CoreSimulator.SimRuntime.iOS-18-2" : [
          { "udid" : "B2C1", "name" : "iPhone 16 Pro", "state" : "Booted", "isAvailable" : true },
          { "udid" : "A111", "name" : "iPad Air", "state" : "Booted", "isAvailable" : true }
        ],
        "com.apple.CoreSimulator.SimRuntime.watchOS-11-0" : [],
        "com.apple.CoreSimulator.SimRuntime.iOS-17-5" : [
          { "udid" : "OLD1", "name" : "iPhone 15", "state" : "Shutdown", "isAvailable" : true }
        ]
      }
    }
    """

    @Test func readsBootedSimulators() throws {
        let devices = try SimctlDeviceListParser.parse(Data(Self.json.utf8))
        #expect(devices.map(\.id) == ["A111", "B2C1"])
        #expect(devices.first?.osVersion == "iOS 18.2")
        #expect(devices.allSatisfy { $0.platform == .ios })
    }

    @Test func namesRuntimes() {
        #expect(SimctlDeviceListParser.runtimeDisplayName("com.apple.CoreSimulator.SimRuntime.iOS-18-2") == "iOS 18.2")
        #expect(SimctlDeviceListParser.runtimeDisplayName("com.apple.CoreSimulator.SimRuntime.xrOS-2-0") == "visionOS 2.0")
        #expect(SimctlDeviceListParser.runtimeDisplayName("com.apple.CoreSimulator.SimRuntime.tvOS-18-0") == "tvOS 18.0")
    }

    @Test func rejectsGarbage() {
        #expect(throws: CommandError.self) { try SimctlDeviceListParser.parse(Data("nope".utf8)) }
    }
}

@Suite struct AdbParserTests {
    static let output = """
    * daemon not running; starting now at tcp:5037
    * daemon started successfully
    List of devices attached
    emulator-5554          device product:sdk_gphone64_arm64 model:sdk_gphone64_arm64 device:emu64a transport_id:1
    emulator-5556          offline transport_id:2
    R58N123ABC             device usb:1-1 product:a52 model:SM_A525F device:a52q transport_id:3

    """

    @Test func readsEveryLine() {
        let entries = AdbDeviceListParser.parse(Self.output)
        #expect(entries.map(\.serial) == ["emulator-5554", "emulator-5556", "R58N123ABC"])
        #expect(entries[0].properties["model"] == "sdk_gphone64_arm64")
        #expect(entries[0].isEmulator && entries[0].isReady)
        #expect(!entries[1].isReady)
        #expect(!entries[2].isEmulator)
    }

    @Test func readsAVDName() {
        #expect(AdbDeviceListParser.parseAVDName("Pixel_7_API_34\r\nOK\r\n") == "Pixel_7_API_34")
        #expect(AdbDeviceListParser.parseAVDName("OK\n") == nil)
        #expect(AdbDeviceListParser.displayName(forAVD: "Pixel_7_API_34") == "Pixel 7 API 34")
    }
}

@Suite struct ControllerDeviceListTests {
    @Test func iosControllerAsksSimctl() async throws {
        let runner = FakeCommandRunner()
        runner.stub(["simctl", "list", "devices", "booted", "-j"], CommandResult(stdout: SimctlParserTests.json))
        let devices = try await IOSSimulatorController(runner: runner, xcrun: .fakeXcrun).bootedDevices()
        #expect(devices.count == 2)
        #expect(runner.calls.first?.executable == .fakeXcrun)
    }

    @Test func androidControllerListsOnlyReadyEmulators() async throws {
        let runner = FakeCommandRunner()
        runner.stub(["devices", "-l"], CommandResult(stdout: AdbParserTests.output))
        runner.stub(["-s", "emulator-5554", "emu", "avd", "name"], CommandResult(stdout: "Pixel_7_API_34\r\nOK\r\n"))
        runner.stub(
            ["-s", "emulator-5554", "shell", "getprop ro.build.version.release; getprop ro.build.version.sdk"],
            CommandResult(stdout: "14\n34\n"))
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        let devices = try await controller.bootedDevices()
        #expect(devices == [Device(id: "emulator-5554", name: "Pixel 7 API 34", osVersion: "Android 14", platform: .android, apiLevel: 34)])

        // A second poll reuses the cached details.
        _ = try await controller.bootedDevices()
        let detailCalls = runner.argumentLists.filter { $0.contains("avd") }
        #expect(detailCalls.count == 1)
    }

    @Test func androidFallsBackToModelName() async throws {
        let runner = FakeCommandRunner()
        runner.stub(["devices", "-l"], CommandResult(stdout: "List of devices attached\nemulator-5554 device model:sdk_gphone64_arm64\n"))
        let devices = try await AndroidEmulatorController(runner: runner, adb: .fakeAdb).bootedDevices()
        #expect(devices.first?.name == "sdk gphone64 arm64")
        #expect(devices.first?.osVersion == "Android")
    }

    @Test func adbFailureBecomesAReadableError() async {
        let runner = FakeCommandRunner()
        runner.stub(["devices", "-l"], CommandResult(exitCode: 1, stdout: "", stderr: "adb: cannot connect to daemon\n"))
        await #expect(throws: CommandError.failed(command: "adb devices -l", exitCode: 1, message: "adb: cannot connect to daemon")) {
            try await AndroidEmulatorController(runner: runner, adb: .fakeAdb).bootedDevices()
        }
    }
}

@Suite struct DeviceScannerTests {
    @Test func oneBrokenPlatformDoesNotHideTheOther() async {
        let runner = FakeCommandRunner()
        runner.stub(["simctl", "list", "devices", "booted", "-j"], CommandResult(stdout: SimctlParserTests.json))
        runner.stub(["devices", "-l"], CommandResult(exitCode: 1, stdout: "", stderr: "boom"))
        let scan = await DeviceScanner.scan([
            AndroidEmulatorController(runner: runner, adb: .fakeAdb),
            IOSSimulatorController(runner: runner, xcrun: .fakeXcrun),
        ])
        #expect(scan.devices.count == 2)
        #expect(scan.problems[.android] == "boom")
        #expect(scan.problems[.ios] == nil)
    }

    @Test func sortsIOSFirstThenByName() async {
        let runner = FakeCommandRunner()
        runner.stub(["simctl", "list", "devices", "booted", "-j"], CommandResult(stdout: SimctlParserTests.json))
        runner.stub(["devices", "-l"], CommandResult(stdout: "List of devices attached\nemulator-5554 device model:Alpha\n"))
        let scan = await DeviceScanner.scan([
            AndroidEmulatorController(runner: runner, adb: .fakeAdb),
            IOSSimulatorController(runner: runner, xcrun: .fakeXcrun),
        ])
        #expect(scan.devices.map(\.platform) == [.ios, .ios, .android])
    }
}
