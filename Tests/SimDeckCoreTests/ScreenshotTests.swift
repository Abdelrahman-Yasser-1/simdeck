import Foundation
import Testing
@testable import SimDeckCore

@Suite struct ScreenshotTests {
    let iPhone = Device(id: "A1B2-C3D4", name: "iPhone 16 Pro", osVersion: "iOS 18.2", platform: .ios)
    let pixel = Device(id: "emulator-5554", name: "Pixel 8", osVersion: "Android 14", platform: .android, apiLevel: 34)
    let pngBytes = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52])

    func tempFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("simdeck-shot-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    // MARK: iOS

    @Test func iosSendsSimctlScreenshotCommand() async throws {
        let runner = FakeCommandRunner()
        let url = URL(fileURLWithPath: "/tmp/Sim Deck/shot 1.png")
        runner.stub(["simctl", "io", "A1B2-C3D4", "screenshot", "--type=png", "/tmp/Sim Deck/shot 1.png"], CommandResult())
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        try await controller.takeScreenshot(on: iPhone, to: url)
        #expect(runner.argumentLists == [["simctl", "io", "A1B2-C3D4", "screenshot", "--type=png", "/tmp/Sim Deck/shot 1.png"]])
        #expect(runner.calls.first?.executable == .fakeXcrun)
    }

    @Test func iosFailureShowsSimctlMessage() async throws {
        let runner = FakeCommandRunner()
        runner.stub(where: { $0.first == "simctl" }, CommandResult(exitCode: 1, stdout: "", stderr: "Invalid device: A1B2-C3D4"))
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        do {
            try await controller.takeScreenshot(on: iPhone, to: URL(fileURLWithPath: "/tmp/x.png"))
            Issue.record("expected an error")
        } catch {
            #expect(error.localizedDescription == "Invalid device: A1B2-C3D4")
        }
    }

    // MARK: Android

    @Test func androidSendsScreencapAndWritesPNG() async throws {
        let folder = try tempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("shot.png")
        let runner = FakeCommandRunner()
        runner.stub(["-s", "emulator-5554", "exec-out", "screencap", "-p"], CommandResult(stdout: pngBytes))
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        try await controller.takeScreenshot(on: pixel, to: url)
        #expect(runner.argumentLists == [["-s", "emulator-5554", "exec-out", "screencap", "-p"]])
        #expect(runner.calls.first?.executable == .fakeAdb)
        #expect(try Data(contentsOf: url) == pngBytes)
    }

    @Test func androidReplacesAnExistingFile() async throws {
        let folder = try tempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("shot.png")
        try Data("old".utf8).write(to: url)
        let runner = FakeCommandRunner()
        runner.stub(["-s", "emulator-5554", "exec-out", "screencap", "-p"], CommandResult(stdout: pngBytes))
        try await AndroidEmulatorController(runner: runner, adb: .fakeAdb).takeScreenshot(on: pixel, to: url)
        #expect(try Data(contentsOf: url) == pngBytes)
    }

    @Test func androidEmptyOutputThrowsAndWritesNothing() async throws {
        let folder = try tempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("shot.png")
        let runner = FakeCommandRunner()
        runner.stub(["-s", "emulator-5554", "exec-out", "screencap", "-p"], CommandResult(stdout: Data()))
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        await #expect(throws: CommandError.invalidOutput(
            "The emulator sent back an empty screenshot. Make sure it has finished starting up, then try again.")) {
            try await controller.takeScreenshot(on: pixel, to: url)
        }
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func androidGarbageOutputThrowsAndWritesNothing() async throws {
        let folder = try tempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("shot.png")
        let runner = FakeCommandRunner()
        runner.stub(["-s", "emulator-5554", "exec-out", "screencap", "-p"],
                    CommandResult(stdout: "/system/bin/sh: screencap: not found"))
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        await #expect(throws: CommandError.invalidOutput(
            "The emulator didn't send back a PNG picture, so the screenshot wasn't saved. Try again.")) {
            try await controller.takeScreenshot(on: pixel, to: url)
        }
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func androidCommandFailureShowsAdbMessage() async throws {
        let runner = FakeCommandRunner()
        runner.stub(["-s", "emulator-5554", "exec-out", "screencap", "-p"],
                    CommandResult(exitCode: 1, stdout: "", stderr: "error: device 'emulator-5554' not found"))
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        do {
            try await controller.takeScreenshot(on: pixel, to: URL(fileURLWithPath: "/tmp/never.png"))
            Issue.record("expected an error")
        } catch {
            #expect(error.localizedDescription == "error: device 'emulator-5554' not found")
        }
    }

    @Test func pngSignatureCheck() {
        #expect(ScreenshotPNG.isPNG(pngBytes))
        #expect(!ScreenshotPNG.isPNG(Data(pngBytes.prefix(8))))  // signature alone, no picture
        #expect(!ScreenshotPNG.isPNG(Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0D, 0x0A, 0x1A, 0x0A, 0x00])))  // \n turned into \r\n
        #expect(!ScreenshotPNG.isPNG(Data()))
    }

    // MARK: Naming

    @Test func fileNameUsesDeviceAndTime() throws {
        let utc = try #require(TimeZone(identifier: "UTC"))
        let date = Date(timeIntervalSince1970: 1_798_540_865)  // 2026-12-29 10:41:05 UTC
        #expect(ScreenshotNaming.fileName(deviceName: "iPhone 16 Pro", date: date, timeZone: utc)
                == "SimDeck iPhone 16 Pro 2026-12-29 at 10.41.05.png")
        let cairo = try #require(TimeZone(identifier: "Africa/Cairo"))
        #expect(ScreenshotNaming.fileName(deviceName: "Pixel 8", date: date, timeZone: cairo)
                == "SimDeck Pixel 8 2026-12-29 at 12.41.05.png")
    }

    @Test func fileNameStripsBadCharacters() throws {
        let utc = try #require(TimeZone(identifier: "UTC"))
        let date = Date(timeIntervalSince1970: 1_798_540_865)
        #expect(ScreenshotNaming.fileName(deviceName: "iPad Pro 11\" / M4: Wi-Fi", date: date, timeZone: utc)
                == "SimDeck iPad Pro 11 M4 Wi-Fi 2026-12-29 at 10.41.05.png")
        #expect(ScreenshotNaming.fileName(deviceName: "../evil\nname", date: date, timeZone: utc)
                == "SimDeck evil name 2026-12-29 at 10.41.05.png")
        #expect(ScreenshotNaming.fileName(deviceName: " / ", date: date, timeZone: utc)
                == "SimDeck 2026-12-29 at 10.41.05.png")
    }

    @Test func uniqueURLAddsANumberWhenTheNameIsTaken() throws {
        let folder = try tempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let name = "SimDeck Pixel 8 2026-12-29 at 10.41.05.png"
        #expect(ScreenshotNaming.uniqueURL(in: folder, fileName: name).lastPathComponent == name)
        try Data().write(to: folder.appendingPathComponent(name))
        #expect(ScreenshotNaming.uniqueURL(in: folder, fileName: name).lastPathComponent
                == "SimDeck Pixel 8 2026-12-29 at 10.41.05 2.png")
        try Data().write(to: folder.appendingPathComponent("SimDeck Pixel 8 2026-12-29 at 10.41.05 2.png"))
        #expect(ScreenshotNaming.uniqueURL(in: folder, fileName: name).lastPathComponent
                == "SimDeck Pixel 8 2026-12-29 at 10.41.05 3.png")
    }
}
