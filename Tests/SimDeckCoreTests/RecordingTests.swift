import Foundation
import Testing
@testable import SimDeckCore

@Suite struct RecordingTests {
    let iPhone = Device(id: "ABC-123", name: "iPhone 16", osVersion: "iOS 18.2", platform: .ios)
    let pixel = Device(id: "emulator-5554", name: "Pixel 7", osVersion: "Android 14", platform: .android, apiLevel: 34)
    let output = URL(fileURLWithPath: "/tmp/Saved Videos/Recording iPhone.mp4")
    let remote = "/sdcard/simdeck-1234-ABCD.mp4"

    // MARK: iOS

    @Test func iosStartsSimctlRecordVideo() async throws {
        let runner = FakeCommandRunner()
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        _ = try await controller.startRecording(on: iPhone, to: output, fileSize: { _ in 1000 })
        #expect(runner.argumentLists == [
            ["simctl", "io", "ABC-123", "recordVideo", "--codec=h264", "--force", "/tmp/Saved Videos/Recording iPhone.mp4"],
        ])
        #expect(runner.launched.count == 1)
        #expect(runner.launched.first?.wasInterrupted == false)
    }

    @Test func iosStopInterruptsAndReturnsTheFile() async throws {
        let runner = FakeCommandRunner()
        runner.stub(where: { $0.contains("recordVideo") }, CommandResult(exitCode: 0, stdout: "", stderr: "Recording started"))
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        let session = try await controller.startRecording(on: iPhone, to: output, fileSize: { _ in 4096 })
        #expect(session.maxDuration == nil)
        #expect(session.device == iPhone)
        let saved = try await session.stop()
        #expect(saved == output)
        #expect(runner.launched.first?.wasInterrupted == true)
        // Stopping again doesn't run anything new.
        #expect(try await session.stop() == output)
        #expect(runner.calls.count == 1)
    }

    @Test func iosMissingFileIsAPlainError() async throws {
        let runner = FakeCommandRunner()
        runner.stub(where: { $0.contains("recordVideo") },
                    CommandResult(exitCode: 1, stdout: "", stderr: "Invalid device: ABC-123\n"))
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        let session = try await controller.startRecording(on: iPhone, to: output, fileSize: { _ in nil })
        do {
            _ = try await session.stop()
            Issue.record("Expected an error")
        } catch let error as CommandError {
            #expect(error.localizedDescription == "The recording wasn't saved: Invalid device: ABC-123")
        }
    }

    @Test func iosEmptyFileWithNoOutputStillExplains() async throws {
        let runner = FakeCommandRunner()
        runner.stub(where: { $0.contains("recordVideo") }, CommandResult(exitCode: 0, stdout: "", stderr: ""))
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        let session = try await controller.startRecording(on: iPhone, to: output, fileSize: { _ in 0 })
        await #expect(throws: CommandError.self) { try await session.stop() }
    }

    @Test func iosRejectsAnAndroidDevice() async {
        let controller = IOSSimulatorController(runner: FakeCommandRunner(), xcrun: .fakeXcrun)
        await #expect(throws: CommandError.self) {
            _ = try await controller.startRecording(on: pixel, to: output, fileSize: { _ in 1 })
        }
    }

    // MARK: Android

    func androidRunner(pkillExit: Int32 = 0, pullExit: Int32 = 0, rmExit: Int32 = 0) -> FakeCommandRunner {
        let runner = FakeCommandRunner()
        runner.stub(["-s", "emulator-5554", "shell", "screenrecord --time-limit 180 '\(remote)'"], CommandResult())
        runner.stub(["-s", "emulator-5554", "shell", "pkill -INT screenrecord"], CommandResult(exitCode: pkillExit))
        runner.stub(["-s", "emulator-5554", "pull", remote, output.path],
                    CommandResult(exitCode: pullExit, stdout: "", stderr: pullExit == 0 ? "" : "adb: error: failed to stat remote object"))
        runner.stub(["-s", "emulator-5554", "shell", "rm -f '\(remote)'"], CommandResult(exitCode: rmExit))
        return runner
    }

    @Test func androidStartsScreenrecordWithTheLimit() async throws {
        #expect(RecordingLimits.androidMaxSeconds == 180)
        let runner = androidRunner()
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        let session = try await controller.startRecording(on: pixel, to: output, remotePath: remote, fileSize: { _ in 1 })
        #expect(session.maxDuration == 180)
        #expect(runner.argumentLists == [
            ["-s", "emulator-5554", "shell", "screenrecord --time-limit 180 '/sdcard/simdeck-1234-ABCD.mp4'"],
        ])
        #expect(runner.launched.count == 1)
    }

    @Test func androidStopKillsOnDeviceThenPullsThenRemoves() async throws {
        let runner = androidRunner()
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        let session = try await controller.startRecording(on: pixel, to: output, remotePath: remote, fileSize: { _ in 2048 })
        let saved = try await session.stop()
        #expect(saved == output)
        #expect(runner.argumentLists == [
            ["-s", "emulator-5554", "shell", "screenrecord --time-limit 180 '\(remote)'"],
            ["-s", "emulator-5554", "shell", "pkill -INT screenrecord"],
            ["-s", "emulator-5554", "pull", remote, "/tmp/Saved Videos/Recording iPhone.mp4"],
            ["-s", "emulator-5554", "shell", "rm -f '\(remote)'"],
        ])
        // The device-side pkill did the stopping; the local adb client was left alone.
        #expect(runner.launched.first?.wasInterrupted == false)
    }

    @Test func androidStopWorksWhenTheLimitAlreadyEndedIt() async throws {
        // pkill finds nothing (exit 1) and rm fails: both are fine.
        let runner = androidRunner(pkillExit: 1, rmExit: 1)
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        let session = try await controller.startRecording(on: pixel, to: output, remotePath: remote, fileSize: { _ in 2048 })
        #expect(try await session.stop() == output)
        #expect(runner.argumentLists.count == 4)
        // With pkill failing, the local adb client is stopped as a fallback (a no-op if it already ended).
        #expect(runner.launched.first?.wasInterrupted == true)
    }

    @Test func androidPullFailureIsAPlainErrorAndStillCleansUp() async throws {
        let runner = androidRunner(pullExit: 1)
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        let session = try await controller.startRecording(on: pixel, to: output, remotePath: remote, fileSize: { _ in nil })
        do {
            _ = try await session.stop()
            Issue.record("Expected an error")
        } catch let error as CommandError {
            #expect(error.localizedDescription == "The recording wasn't saved: adb: error: failed to stat remote object")
        }
        #expect(runner.argumentLists.last == ["-s", "emulator-5554", "shell", "rm -f '\(remote)'"])
    }

    @Test func androidEmptyPulledFileIsAnError() async throws {
        let runner = androidRunner()
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        let session = try await controller.startRecording(on: pixel, to: output, remotePath: remote, fileSize: { _ in 0 })
        await #expect(throws: CommandError.self) { try await session.stop() }
    }

    @Test func androidRealStartUsesAFreshSafeRemotePath() async throws {
        let runner = FakeCommandRunner()
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        _ = try await controller.startRecording(on: pixel, to: output)
        let line = try #require(runner.argumentLists.first?.last)
        #expect(line.hasPrefix("screenrecord --time-limit 180 '/sdcard/simdeck-"))
        #expect(line.hasSuffix(".mp4'"))
    }

    // MARK: File names

    @Test func fileNamesAreReadableAndSafe() {
        let date = Date(timeIntervalSince1970: 1_767_000_000) // 2025-12-29 09:20:00 UTC
        let utc = TimeZone(identifier: "UTC")!
        #expect(RecordingFiles.fileName(deviceName: "Pixel 7", date: date, timeZone: utc)
                == "Recording Pixel 7 2025-12-29 at 09.20.00.mp4")
        #expect(RecordingFiles.fileName(deviceName: "a/b:c", date: date, timeZone: utc, fileExtension: "gif")
                == "Recording a-b-c 2025-12-29 at 09.20.00.gif")
    }

    @Test func realFileSizeReadsTheDisk() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("rec-\(UUID().uuidString).mp4")
        #expect(RecordingFiles.realFileSize(url) == nil)
        try Data(repeating: 1, count: 10).write(to: url)
        #expect(RecordingFiles.realFileSize(url) == 10)
        try? FileManager.default.removeItem(at: url)
    }
}
