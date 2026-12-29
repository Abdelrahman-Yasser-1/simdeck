import Foundation
import Testing
@testable import SimDeckCore

@Suite struct LocationTests {
    let iPhone = Device(id: "UDID-1", name: "iPhone 16", osVersion: "iOS 18.2", platform: .ios)
    let pixel = Device(id: "emulator-5554", name: "Pixel 7", osVersion: "Android 14", platform: .android, apiLevel: 34)

    // MARK: iOS

    @Test func iosSetsLatitudeThenLongitude() async throws {
        let runner = FakeCommandRunner()
        runner.stub(["simctl", "location", "UDID-1", "set", "37.334900,-122.009000"], CommandResult())
        let ios = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        try await ios.setLocation(latitude: 37.3349, longitude: -122.0090, on: iPhone)
        #expect(runner.argumentLists == [["simctl", "location", "UDID-1", "set", "37.334900,-122.009000"]])
        #expect(runner.calls.first?.executable == .fakeXcrun)
    }

    @Test func iosClears() async throws {
        let runner = FakeCommandRunner()
        runner.stub(["simctl", "location", "UDID-1", "clear"], CommandResult())
        try await IOSSimulatorController(runner: runner, xcrun: .fakeXcrun).clearLocation(on: iPhone)
        #expect(runner.argumentLists == [["simctl", "location", "UDID-1", "clear"]])
    }

    @Test func iosShowsSimctlErrors() async {
        let runner = FakeCommandRunner()
        runner.stub(where: { _ in true }, CommandResult(exitCode: 1, stdout: "", stderr: "Invalid device: UDID-1"))
        let ios = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        await #expect(throws: CommandError.self) {
            try await ios.setLocation(latitude: 1, longitude: 2, on: iPhone)
        }
    }

    // MARK: Android

    @Test func androidSendsLongitudeFirst() async throws {
        let runner = FakeCommandRunner()
        let expected = ["-s", "emulator-5554", "emu", "geo", "fix", "-122.009000", "37.334900"]
        runner.stub(expected, CommandResult(stdout: "OK\r\n"))
        let android = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        try await android.setLocation(latitude: 37.3349, longitude: -122.0090, on: pixel)
        #expect(runner.argumentLists == [expected])
        #expect(runner.calls.first?.executable == .fakeAdb)
    }

    @Test func androidKOIsAnErrorEvenWithExitCodeZero() async {
        let runner = FakeCommandRunner()
        runner.stub(where: { _ in true }, CommandResult(exitCode: 0, stdout: "KO: authentication required\r\n"))
        let android = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        do {
            try await android.setLocation(latitude: 30.0444, longitude: 31.2357, on: pixel)
            Issue.record("Expected an error")
        } catch {
            let message = error.localizedDescription
            #expect(message.contains("KO: authentication required"))
            #expect(message.contains("~/.emulator_console_auth_token"))
        }
    }

    @Test func androidKOOnStandardErrorIsCaughtToo() {
        let result = CommandResult(exitCode: 1, stdout: "", stderr: "KO: unknown command\n")
        #expect(LocationFeature.consoleRefusal(in: result) == "KO: unknown command")
        #expect(LocationFeature.consoleRefusal(in: CommandResult(stdout: "OK\n")) == nil)
    }

    @Test func androidOtherFailuresShowAdbMessage() async {
        let runner = FakeCommandRunner()
        runner.stub(where: { _ in true }, CommandResult(exitCode: 1, stdout: "", stderr: "error: device offline"))
        let android = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        await #expect(throws: CommandError.failed(
            command: "adb -s emulator-5554 emu geo fix 31.235700 30.044400", exitCode: 1, message: "error: device offline")
        ) {
            try await android.setLocation(latitude: 30.0444, longitude: 31.2357, on: pixel)
        }
    }

    @Test func androidCantClear() async {
        let runner = FakeCommandRunner()
        let android = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        await #expect(throws: CommandError.unsupported(LocationFeature.androidClearReason)) {
            try await android.clearLocation(on: pixel)
        }
        #expect(runner.calls.isEmpty)
        #expect(LocationFeature.clearUnavailableReason(on: pixel) != nil)
        #expect(LocationFeature.clearUnavailableReason(on: iPhone) == nil)
    }

    // MARK: Validation and formatting

    @Test func rejectsOutOfRangeCoordinatesWithoutRunningAnything() async {
        let runner = FakeCommandRunner()
        let ios = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        let android = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        await #expect(throws: CommandError.invalidInput("Latitude must be a number from -90 to 90.")) {
            try await ios.setLocation(latitude: 90.5, longitude: 0, on: iPhone)
        }
        await #expect(throws: CommandError.invalidInput("Longitude must be a number from -180 to 180.")) {
            try await android.setLocation(latitude: 0, longitude: -181, on: pixel)
        }
        await #expect(throws: CommandError.self) {
            try await ios.setLocation(latitude: .nan, longitude: 0, on: iPhone)
        }
        #expect(runner.calls.isEmpty)
    }

    @Test func acceptsTheEdges() throws {
        try LocationFeature.validate(latitude: -90, longitude: -180)
        try LocationFeature.validate(latitude: 90, longitude: 180)
    }

    @Test func formatsWithADotAndSixDigits() {
        #expect(LocationFeature.format(30.0444) == "30.044400")
        #expect(LocationFeature.format(-0.1276) == "-0.127600")
        #expect(LocationFeature.format(51.50721234567) == "51.507212")
        #expect(LocationFeature.format(31.2357, digits: 4) == "31.2357")
        #expect(!LocationFeature.format(1.5).contains(","))
    }

    @Test func readsTypedNumbersAndPastedPairs() {
        #expect(LocationFeature.parseNumber(" 30.0444 ") == 30.0444)
        #expect(LocationFeature.parseNumber("-122.009") == -122.009)
        #expect(LocationFeature.parseNumber("") == nil)
        #expect(LocationFeature.parseNumber("abc") == nil)
        #expect(LocationFeature.parseNumber("nan") == nil)
        let pair = LocationFeature.parsePair("30.0444, 31.2357")
        #expect(pair?.latitude == 30.0444)
        #expect(pair?.longitude == 31.2357)
        #expect(LocationFeature.parsePair("30.0444") == nil)
        #expect(LocationFeature.parsePair("95, 10") == nil)
        #expect(LocationFeature.parsePair("1, 2, 3") == nil)
    }

    // MARK: Saved places

    @Test func examplesAreTheFourStarterPlaces() {
        let names = SavedPlace.examples.map(\.name)
        #expect(names == ["Cairo, Tahrir Square", "Apple Park", "Googleplex", "London"])
        #expect(SavedPlace.examples[0].latitude == 30.0444 && SavedPlace.examples[0].longitude == 31.2357)
        #expect(SavedPlace.examples[1].longitude == -122.0090)
        #expect(SavedPlace.examples[0].coordinateText == "30.0444, 31.2357")
        #expect(Set(SavedPlace.examples.map(\.id)).count == 4)
    }

    @Test func storeRoundTripsAndStartsWithExamples() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathComponent("places.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = JSONStore<[SavedPlace]>(fileURL: url)
        #expect(SavedPlace.load(from: store) == SavedPlace.examples)
        let office = SavedPlace(name: "Office", latitude: 30.0131, longitude: 31.2089)
        try store.save([office])
        #expect(SavedPlace.load(from: store) == [office])
        #expect(SavedPlace.store.fileURL.lastPathComponent == "places.json")
    }
}
