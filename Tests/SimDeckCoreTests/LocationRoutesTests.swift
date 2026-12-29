import Foundation
import Testing
@testable import SimDeckCore

/// Returns at once and remembers every wait. From call `blockFrom` on (0-based), it waits until cancelled.
final class LocationRouteFakeSleeper: LocationRouteSleeper, @unchecked Sendable {
    private let lock = NSLock()
    private var waits: [Double] = []
    private let blockFrom: Int?

    init(blockFrom: Int? = nil) { self.blockFrom = blockFrom }

    var requested: [Double] { lock.withLock { waits } }

    func sleep(seconds: Double) async throws {
        let index: Int = lock.withLock {
            waits.append(seconds)
            return waits.count - 1
        }
        if let blockFrom, index >= blockFrom {
            // Long enough that only a stop ends it.
            try await Task.sleep(nanoseconds: 60_000_000_000)
        }
    }

    /// Waits (for real, briefly) until `count` sleeps were asked for.
    func waitForSleeps(_ count: Int) async {
        for _ in 0..<500 where requested.count < count {
            try? await Task.sleep(nanoseconds: 2_000_000)
        }
    }
}

@Suite struct LocationRoutesTests {
    let iPhone = Device(id: "UDID-1", name: "iPhone 16", osVersion: "iOS 18.2", platform: .ios)
    let pixel = Device(id: "emulator-5554", name: "Pixel 8", osVersion: "Android 14", platform: .android, apiLevel: 34)

    /// Two points 1 degree of latitude apart on the same meridian: about 111,195 m.
    var meridianRoute: LocationRoute {
        LocationRoute(
            name: "North",
            waypoints: [LocationRoutePoint(latitude: 0, longitude: 10), LocationRoutePoint(latitude: 1, longitude: 10)],
            speedMetersPerSecond: 30)
    }

    /// A short straight route whose length is exactly 3.5 seconds at its speed.
    func shortRoute() -> LocationRoute {
        let a = LocationRoutePoint(latitude: 30.0, longitude: 31.0)
        let b = LocationRoutePoint(latitude: 30.001, longitude: 31.0)
        let meters = LocationRouteMath.distance(a, b)
        return LocationRoute(name: "Short", waypoints: [a, b], speedMetersPerSecond: meters / 3.5)
    }

    // MARK: Math

    @Test func haversineMatchesKnownDistances() {
        let d = LocationRouteMath.distance(
            LocationRoutePoint(latitude: 0, longitude: 10), LocationRoutePoint(latitude: 1, longitude: 10))
        #expect(abs(d - 111_194.93) < 1)
        // Cairo (Tahrir) to Alexandria is about 180 km in a straight line.
        let cairoToAlex = LocationRouteMath.distance(
            LocationRoutePoint(latitude: 30.0444, longitude: 31.2357),
            LocationRoutePoint(latitude: 31.2001, longitude: 29.9187))
        #expect((175_000...185_000).contains(cairoToAlex))
        #expect(LocationRouteMath.distance(LocationRoutePoint(latitude: 5, longitude: 5), LocationRoutePoint(latitude: 5, longitude: 5)) == 0)
    }

    @Test func totalDistanceAndDuration() {
        let route = meridianRoute
        #expect(abs(route.totalDistanceMeters - 111_194.93) < 1)
        #expect(abs(route.durationSeconds - 111_194.93 / 30) < 0.1)
        #expect(route.withSpeed(0).durationSeconds == 0)
    }

    @Test func pointsAlongTheRoute() {
        let points = [
            LocationRoutePoint(latitude: 0, longitude: 0),
            LocationRoutePoint(latitude: 1, longitude: 0),
            LocationRoutePoint(latitude: 1, longitude: 1),
        ]
        let leg = LocationRouteMath.distance(points[0], points[1])
        let half = LocationRouteMath.point(along: points, atDistance: leg / 2)
        #expect(abs(half.latitude - 0.5) < 1e-9)
        #expect(half.longitude == 0)
        let second = LocationRouteMath.point(along: points, atDistance: leg + 1)
        #expect(second.latitude == 1)
        #expect(second.longitude > 0 && second.longitude < 0.001)
        #expect(LocationRouteMath.point(along: points, atDistance: -5) == points[0])
        #expect(LocationRouteMath.point(along: points, atDistance: 10_000_000) == points[2])
    }

    @Test func interpolationTakesTheShortWayAcross180() {
        let p = LocationRouteMath.interpolate(
            LocationRoutePoint(latitude: 0, longitude: 179), LocationRoutePoint(latitude: 0, longitude: -179), fraction: 0.75)
        #expect(abs(p.longitude - -179.5) < 1e-9)
    }

    @Test func timelineHasOneUpdateASecondAndEndsOnTheLastPoint() {
        let route = shortRoute()
        let timeline = LocationRouteMath.timeline(for: route)
        #expect(timeline.map(\.time).count == 5)
        #expect(Array(timeline.map(\.time).prefix(4)) == [0, 1, 2, 3])
        #expect(abs(timeline[4].time - 3.5) < 1e-9)
        #expect(timeline.first?.point == route.waypoints.first)
        #expect(timeline.last?.point == route.waypoints.last)
        // Evenly spaced: each second moves the same distance.
        let d1 = LocationRouteMath.distance(timeline[0].point, timeline[1].point)
        let d2 = LocationRouteMath.distance(timeline[1].point, timeline[2].point)
        #expect(abs(d1 - route.speedMetersPerSecond) < 0.01)
        #expect(abs(d1 - d2) < 0.01)
    }

    @Test func timelineForAWholeNumberOfSecondsHasNoDuplicateEnd() {
        let a = LocationRoutePoint(latitude: 30.0, longitude: 31.0)
        let b = LocationRoutePoint(latitude: 30.001, longitude: 31.0)
        let route = LocationRoute(name: "x", waypoints: [a, b], speedMetersPerSecond: LocationRouteMath.distance(a, b) / 3)
        let times = LocationRouteMath.timeline(for: route).map(\.time)
        #expect(times.count == 4)
        #expect(abs(times[3] - 3) < 1e-9)
    }

    @Test func formatsNumbersTheSameInEveryRegion() {
        #expect(LocationRouteFormat.coordinate(-122.009) == "-122.009000")
        #expect(LocationRouteFormat.coordinate(30.0444) == "30.044400")
        #expect(LocationRouteFormat.speed(1.4) == "1.4")
        #expect(LocationRouteFormat.speed(14) == "14")
        #expect(LocationRouteFormat.speed(2.345) == "2.35" || LocationRouteFormat.speed(2.345) == "2.34")
        #expect(LocationRouteFormat.clock(7) == "0:07")
        #expect(LocationRouteFormat.clock(754) == "12:34")
        #expect(LocationRouteFormat.clock(3723) == "1:02:03")
        #expect(LocationRouteFormat.distance(850.4) == "850 m")
        #expect(LocationRouteFormat.distance(12_345) == "12.3 km")
    }

    @Test func speedsMatchTheCard() {
        #expect(LocationRouteSpeed.allCases.map(\.metersPerSecond) == [1.4, 5, 14, 30])
        #expect(LocationRouteSpeed.closest(to: 13) == .car)
        #expect(LocationRouteSpeed.closest(to: 1) == .walk)
    }

    @Test func builtInRoutesArePlayable() throws {
        #expect(LocationRoute.builtIn.count == 4)
        #expect(Set(LocationRoute.builtIn.map(\.id)).count == 4)
        for route in LocationRoute.builtIn {
            try route.validate()
            #expect(route.isBuiltIn)
            // A handful of points, and no leg longer than 15 km.
            #expect((4...12).contains(route.waypoints.count))
            for (a, b) in zip(route.waypoints, route.waypoints.dropFirst()) {
                #expect(LocationRouteMath.distance(a, b) < 15_000)
            }
        }
        let tahrir = LocationRoute.builtIn[0]
        #expect(tahrir.waypoints.first == tahrir.waypoints.last)
        #expect(tahrir.totalDistanceMeters > 300 && tahrir.totalDistanceMeters < 2_000)
    }

    @Test func validationExplainsProblems() {
        let one = LocationRoute(name: "x", waypoints: [LocationRoutePoint(latitude: 1, longitude: 1)])
        #expect(throws: CommandError.invalidInput("A route needs at least two points.")) { try one.validate() }
        let same = LocationRoute(name: "x", waypoints: [LocationRoutePoint(latitude: 1, longitude: 1), LocationRoutePoint(latitude: 1, longitude: 1)])
        #expect(throws: CommandError.self) { try same.validate() }
        #expect(throws: CommandError.invalidInput("The speed must be more than 0.")) { try meridianRoute.withSpeed(0).validate() }
        let bad = LocationRoute(name: "x", waypoints: [LocationRoutePoint(latitude: 1, longitude: 1), LocationRoutePoint(latitude: 95, longitude: 1)])
        #expect(throws: CommandError.self) { try bad.validate() }
    }

    @Test func storeRoundTripsAndKeepsBuiltInsFirst() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathComponent("routes.json")
        let store = JSONStore<[LocationRoute]>(fileURL: url)
        #expect(LocationRoute.all(from: store) == LocationRoute.builtIn)
        let saved = meridianRoute
        try store.save([saved])
        let all = LocationRoute.all(from: store)
        #expect(all.count == 5)
        #expect(all.last == saved)
        #expect(!saved.isBuiltIn)
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }

    // MARK: Import

    @Test func readsGPXTrackPoints() throws {
        let gpx = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="Test">
          <wpt lat="1.0" lon="1.0"><name>Start pin</name></wpt>
          <trk><name>Morning &amp; ride</name><trkseg>
            <trkpt lat="30.0444" lon="31.2357"><ele>20</ele></trkpt>
            <trkpt lon='31.2400' lat='30.0460'/>
            <trkpt  lat = "30.0480"  lon = "31.2420" ></trkpt>
          </trkseg></trk>
        </gpx>
        """
        let parsed = try LocationRouteImport.parseGPX(gpx)
        // Track points win over the lone waypoint.
        #expect(parsed.points == [
            LocationRoutePoint(latitude: 30.0444, longitude: 31.2357),
            LocationRoutePoint(latitude: 30.0460, longitude: 31.2400),
            LocationRoutePoint(latitude: 30.0480, longitude: 31.2420),
        ])
        // The track's name, not the waypoint's own.
        #expect(parsed.name == "Morning & ride")
        let route = try LocationRouteImport.route(from: gpx, fallbackName: "ride.gpx", speedMetersPerSecond: 5)
        #expect(route.name == "Morning & ride")
        #expect(route.speedMetersPerSecond == 5)
    }

    @Test func takesTheTrackNameWhenItComesFirst() throws {
        let gpx = """
        <gpx><metadata><name>Nile &lt;loop&gt;</name></metadata>
        <rte><rtept lat="30.05" lon="31.23"/><rtept lat="30.04" lon="31.23"/></rte></gpx>
        """
        let parsed = try LocationRouteImport.parseGPX(gpx)
        #expect(parsed.name == "Nile <loop>")
        #expect(parsed.points.count == 2)
    }

    @Test func readsXcodeStyleWaypoints() throws {
        let gpx = """
        <?xml version="1.0"?>
        <gpx version="1.1" creator="Xcode">
            <wpt lat="37.331705" lon="-122.030237"><name>Cupertino</name><time>2014-09-24T14:55:37Z</time></wpt>
            <wpt lat="37.331800" lon="-122.029000"></wpt>
            <wpt lat="37.332000" lon="-122.028000"/>
        </gpx>
        """
        let route = try LocationRouteImport.route(from: gpx, fallbackName: "Xcode")
        #expect(route.waypoints.count == 3)
        #expect(route.waypoints[0] == LocationRoutePoint(latitude: 37.331705, longitude: -122.030237))
        #expect(route.name == "Xcode")
    }

    @Test func gpxProblemsAreExplained() {
        #expect(throws: CommandError.self) { try LocationRouteImport.parseGPX("<gpx></gpx>") }
        #expect(throws: CommandError.self) { try LocationRouteImport.parseGPX(#"<gpx><trkpt lat="abc" lon="1"/></gpx>"#) }
        #expect(throws: CommandError.self) { try LocationRouteImport.parseGPX(#"<gpx><trkpt lat="91" lon="1"/></gpx>"#) }
        #expect(throws: CommandError.self) { try LocationRouteImport.parseGPX("<gpx><trkpt></trkpt></gpx>") }
        // A lone point isn't a route.
        #expect(throws: CommandError.self) {
            try LocationRouteImport.route(from: #"<gpx><trkpt lat="1" lon="1"/></gpx>"#, fallbackName: "x")
        }
    }

    @Test func readsAPastedList() throws {
        let text = """
        # Downtown
        30.0444, 31.2357

        30.0460,31.2400
          30.0480 , 31.2420
        """
        let route = try LocationRouteImport.route(from: text, fallbackName: "Pasted")
        #expect(route.name == "Pasted")
        #expect(route.waypoints == [
            LocationRoutePoint(latitude: 30.0444, longitude: 31.2357),
            LocationRoutePoint(latitude: 30.0460, longitude: 31.2400),
            LocationRoutePoint(latitude: 30.0480, longitude: 31.2420),
        ])
        #expect(throws: CommandError.invalidInput("Line 2 should be \"latitude, longitude\", such as 30.0444, 31.2357.")) {
            try LocationRouteImport.parsePlainList("30,31\nhello\n")
        }
        #expect(throws: CommandError.self) { try LocationRouteImport.parsePlainList("30,31,5") }
        #expect(throws: CommandError.self) { try LocationRouteImport.parsePlainList("30,200") }
    }

    @Test func thinsLongTracks() {
        let points = (0..<5000).map { LocationRoutePoint(latitude: Double($0) / 10000, longitude: 0) }
        let thin = LocationRouteImport.thinned(points)
        #expect(thin.count == LocationRouteImport.maxPoints)
        #expect(thin.first == points.first)
        #expect(thin.last == points.last)
        #expect(LocationRouteImport.thinned(Array(points.prefix(10))).count == 10)
    }

    // MARK: iOS

    @Test func iosSendsOneStartCommandWithEveryPoint() async throws {
        let runner = FakeCommandRunner()
        let route = LocationRoute(
            name: "Two",
            waypoints: [LocationRoutePoint(latitude: 30.0444, longitude: 31.2357), LocationRoutePoint(latitude: 30.045, longitude: 31.2363)],
            speedMetersPerSecond: 1.4)
        let start = ["simctl", "location", "UDID-1", "start", "--speed=1.4", "30.044400,31.235700", "30.045000,31.236300"]
        runner.stub(start, CommandResult(stdout: ""))
        let sleeper = LocationRouteFakeSleeper()
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        let playback = try await controller.startRoute(route, on: iPhone, sleeper: sleeper)
        let done = await playback.waitUntilDone()
        #expect(runner.argumentLists == [start])
        #expect(done.state == .finished)
        #expect(done.fraction == 1)
        #expect(done.point == route.waypoints.last)
        // The clock follows the route one second at a time.
        #expect(sleeper.requested.count == LocationRouteMath.timeline(for: route).count - 1)
        #expect(sleeper.requested.dropLast().allSatisfy { $0 == 1 })
        // Stopping a finished route doesn't touch the simulator.
        try await playback.stop()
        #expect(runner.argumentLists == [start])
    }

    @Test func iosStopClearsTheSimulatorLocation() async throws {
        let runner = FakeCommandRunner()
        let route = LocationRoute.builtIn[0]
        runner.stub(where: { Array($0.prefix(4)) == ["simctl", "location", "UDID-1", "start"] }, CommandResult(stdout: ""))
        runner.stub(["simctl", "location", "UDID-1", "clear"], CommandResult(stdout: ""))
        let sleeper = LocationRouteFakeSleeper(blockFrom: 3)
        let playback = try await IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
            .startRoute(route, on: iPhone, sleeper: sleeper)
        await sleeper.waitForSleeps(4)
        #expect(playback.progress.state == .playing)
        #expect(playback.progress.elapsedSeconds == 3)
        try await playback.stop()
        #expect(playback.progress.state == .stopped)
        #expect(runner.argumentLists.count == 2)
        #expect(runner.argumentLists[0] == ["simctl", "location", "UDID-1", "start", "--speed=1.4"] + route.waypoints.map(\.simctlText))
        #expect(runner.argumentLists[1] == ["simctl", "location", "UDID-1", "clear"])
    }

    @Test func iosFailureMentionsXcodeVersion() async {
        let runner = FakeCommandRunner()
        runner.stub(where: { _ in true }, CommandResult(exitCode: 64, stdout: "", stderr: "Unrecognized subcommand: start"))
        await #expect(throws: CommandError.failed(
            command: "xcrun simctl location UDID-1 start --speed=30 0.000000,10.000000 1.000000,10.000000", exitCode: 64,
            message: "The simulator couldn't start the route: Unrecognized subcommand: start. Moving routes need Xcode 14 or later.")) {
            _ = try await IOSSimulatorController(runner: runner, xcrun: .fakeXcrun).startRoute(meridianRoute, on: iPhone)
        }
    }

    @Test func invalidRouteSendsNothing() async {
        let runner = FakeCommandRunner()
        let one = LocationRoute(name: "x", waypoints: [LocationRoutePoint(latitude: 1, longitude: 1)])
        await #expect(throws: CommandError.self) {
            _ = try await IOSSimulatorController(runner: runner, xcrun: .fakeXcrun).startRoute(one, on: iPhone)
        }
        await #expect(throws: CommandError.self) {
            _ = try await AndroidEmulatorController(runner: runner, adb: .fakeAdb).startRoute(one, on: pixel)
        }
        #expect(runner.argumentLists.isEmpty)
    }

    // MARK: Android

    @Test func androidSendsAGeoFixEverySecondLongitudeFirst() async throws {
        let runner = FakeCommandRunner()
        runner.stub(where: { Array($0.prefix(5)) == ["-s", "emulator-5554", "emu", "geo", "fix"] }, CommandResult(stdout: "OK\n"))
        let route = shortRoute()
        let sleeper = LocationRouteFakeSleeper()
        let playback = try await AndroidEmulatorController(runner: runner, adb: .fakeAdb)
            .startRoute(route, on: pixel, sleeper: sleeper)
        let done = await playback.waitUntilDone()
        #expect(done.state == .finished)
        let timeline = LocationRouteMath.timeline(for: route)
        let expected = timeline.map { sample in
            ["-s", "emulator-5554", "emu", "geo", "fix",
             LocationRouteFormat.coordinate(sample.point.longitude), LocationRouteFormat.coordinate(sample.point.latitude)]
        }
        #expect(runner.argumentLists == expected)
        #expect(runner.argumentLists.first == ["-s", "emulator-5554", "emu", "geo", "fix", "31.000000", "30.000000"])
        #expect(runner.argumentLists.last == ["-s", "emulator-5554", "emu", "geo", "fix", "31.000000", "30.001000"])
        #expect(sleeper.requested.count == 4)
        #expect(Array(sleeper.requested.prefix(3)) == [1, 1, 1])
        #expect(abs(sleeper.requested[3] - 0.5) < 1e-9)
    }

    @Test func androidProgressStreamEndsWhenFinished() async throws {
        let runner = FakeCommandRunner()
        runner.stub(where: { _ in true }, CommandResult(stdout: "OK\n"))
        let playback = try await AndroidEmulatorController(runner: runner, adb: .fakeAdb)
            .startRoute(shortRoute(), on: pixel, sleeper: LocationRouteFakeSleeper())
        var seen: [LocationRouteProgress] = []
        for await update in playback.updates { seen.append(update) }
        #expect(seen.first?.state == .playing)
        #expect(seen.last?.state == .finished)
        #expect(seen.last?.fraction == 1)
        let fractions = seen.map(\.fraction)
        #expect(fractions == fractions.sorted())
    }

    @Test func androidStopCancelsTheLoop() async throws {
        let runner = FakeCommandRunner()
        runner.stub(where: { _ in true }, CommandResult(stdout: "OK\n"))
        let sleeper = LocationRouteFakeSleeper(blockFrom: 2)
        let playback = try await AndroidEmulatorController(runner: runner, adb: .fakeAdb)
            .startRoute(LocationRoute.builtIn[1], on: pixel, sleeper: sleeper)
        await sleeper.waitForSleeps(3)
        try await playback.stop()
        #expect(playback.progress.state == .stopped)
        // The first fix, then one after each of the two quick waits; nothing after the stop.
        #expect(runner.argumentLists.count == 3)
        #expect(runner.argumentLists.allSatisfy { $0.contains("geo") })
        try await Task.sleep(nanoseconds: 20_000_000)
        #expect(runner.argumentLists.count == 3)
        // Stopping twice is fine.
        try await playback.stop()
        #expect(playback.progress.state == .stopped)
    }

    @Test func androidRefusedConsoleFailsStraightAway() async {
        let runner = FakeCommandRunner()
        runner.stub(where: { _ in true }, CommandResult(exitCode: 0, stdout: "KO: authentication required\n"))
        await #expect {
            _ = try await AndroidEmulatorController(runner: runner, adb: .fakeAdb)
                .startRoute(shortRoute(), on: pixel, sleeper: LocationRouteFakeSleeper())
        } throws: { error in
            let text = (error as? CommandError)?.errorDescription ?? ""
            return text.contains("KO: authentication required") && text.contains("~/.emulator_console_auth_token")
        }
        #expect(runner.argumentLists.count == 1)
    }

    @Test func androidRefusalMidRouteEndsThePlayback() async throws {
        let runner = FakeCommandRunner()
        let route = shortRoute()
        let timeline = LocationRouteMath.timeline(for: route)
        runner.stub(where: { _ in true }, CommandResult(stdout: "OK\n"))
        // The third update is refused.
        let third = LocationRouteFormat.coordinate(timeline[2].point.latitude)
        runner.stub(where: { $0.last == third }, CommandResult(exitCode: 0, stdout: "KO: bad\n"))
        let playback = try await AndroidEmulatorController(runner: runner, adb: .fakeAdb)
            .startRoute(route, on: pixel, sleeper: LocationRouteFakeSleeper())
        let done = await playback.waitUntilDone()
        guard case .failed(let message) = done.state else {
            Issue.record("expected a failure, got \(done.state)")
            return
        }
        #expect(message.contains("KO: bad"))
        #expect(message.contains("~/.emulator_console_auth_token"))
        #expect(runner.argumentLists.count == 3)
        #expect(done.elapsedSeconds == 1)
    }

    @Test func androidAdbErrorIsShown() async {
        let runner = FakeCommandRunner()
        runner.stub(where: { _ in true }, CommandResult(exitCode: 1, stdout: "", stderr: "error: device offline"))
        await #expect(throws: CommandError.failed(
            command: "adb -s emulator-5554 emu geo fix 10.000000 0.000000", exitCode: 1, message: "error: device offline")) {
            _ = try await AndroidEmulatorController(runner: runner, adb: .fakeAdb).startRoute(meridianRoute, on: pixel)
        }
    }

    @Test func consoleRefusalIsReadFromEitherStream() {
        #expect(LocationRouteConsole.refusal(in: CommandResult(stdout: "OK\n")) == nil)
        #expect(LocationRouteConsole.refusal(in: CommandResult(stdout: "", stderr: "KO: nope")) == "KO: nope")
        #expect(LocationRouteConsole.refusal(in: CommandResult(stdout: "KO\n")) == "KO")
        #expect(LocationRouteConsole.refusal(in: CommandResult(stdout: "KOALA\n")) == nil)
    }
}
