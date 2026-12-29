import Foundation

/// Devices that can move along a route, like a phone in a car or on a walk.
public protocol LocationRouteCapable: DeviceController {
    /// Starts moving the device along `route` at the route's speed, one location update a second.
    /// Throws when the first update can't be sent. Later problems end the playback as `.failed`.
    func startRoute(_ route: LocationRoute, on device: Device, sleeper: any LocationRouteSleeper) async throws
        -> LocationRoutePlayback
}

extension LocationRouteCapable {
    public func startRoute(_ route: LocationRoute, on device: Device) async throws -> LocationRoutePlayback {
        try await startRoute(route, on: device, sleeper: LocationRouteTaskSleeper())
    }
}

/// One point of a route.
public struct LocationRoutePoint: Codable, Hashable, Sendable {
    public var latitude: Double
    public var longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    public var isValid: Bool {
        latitude.isFinite && longitude.isFinite && (-90...90).contains(latitude) && (-180...180).contains(longitude)
    }

    /// `30.044400,31.235700`, latitude first, as simctl takes it.
    public var simctlText: String {
        "\(LocationRouteFormat.coordinate(latitude)),\(LocationRouteFormat.coordinate(longitude))"
    }
}

/// A path the device follows, such as a walk around a square or a drive down a freeway.
public struct LocationRoute: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var waypoints: [LocationRoutePoint]
    public var speedMetersPerSecond: Double

    public init(
        id: UUID = UUID(), name: String, waypoints: [LocationRoutePoint],
        speedMetersPerSecond: Double = LocationRouteSpeed.car.metersPerSecond
    ) {
        self.id = id
        self.name = name
        self.waypoints = waypoints
        self.speedMetersPerSecond = speedMetersPerSecond
    }

    /// The same route at another speed.
    public func withSpeed(_ metersPerSecond: Double) -> LocationRoute {
        var copy = self
        copy.speedMetersPerSecond = metersPerSecond
        return copy
    }

    /// Length in meters along every leg.
    public var totalDistanceMeters: Double { LocationRouteMath.totalDistance(waypoints) }

    /// How long the route takes at its speed, in seconds.
    public var durationSeconds: Double {
        guard speedMetersPerSecond > 0 else { return 0 }
        return totalDistanceMeters / speedMetersPerSecond
    }

    public var isBuiltIn: Bool { LocationRoute.builtIn.contains { $0.id == id } }

    /// Throws a plain-words error when the route can't be played.
    public func validate() throws {
        guard waypoints.count >= 2 else {
            throw CommandError.invalidInput("A route needs at least two points.")
        }
        if let bad = waypoints.firstIndex(where: { !$0.isValid }) {
            throw CommandError.invalidInput(
                "Point \(bad + 1) of the route isn't a real place. Latitude goes from -90 to 90 and longitude from -180 to 180.")
        }
        guard speedMetersPerSecond.isFinite, speedMetersPerSecond > 0 else {
            throw CommandError.invalidInput("The speed must be more than 0.")
        }
        guard totalDistanceMeters > 0.5 else {
            throw CommandError.invalidInput("Every point of this route is the same place, so there's nowhere to move.")
        }
    }

    /// `~/Library/Application Support/SimDeck/routes.json`: routes the user added. Built-in ones aren't saved.
    public static var store: JSONStore<[LocationRoute]> { JSONStore(named: "routes") }

    /// Built-in routes first, then the user's own.
    public static func all(from store: JSONStore<[LocationRoute]> = LocationRoute.store) -> [LocationRoute] {
        builtIn + store.load(default: [])
    }

    private static func points(_ pairs: [(Double, Double)]) -> [LocationRoutePoint] {
        pairs.map { LocationRoutePoint(latitude: $0.0, longitude: $0.1) }
    }

    /// Routes shown out of the box. Their IDs never change, so a picked route stays picked.
    public static let builtIn: [LocationRoute] = [
        LocationRoute(
            id: UUID(uuidString: "5D3E1C10-0001-4000-8000-000000000001")!,
            name: "Walk around Tahrir Square, Cairo",
            waypoints: points([
                (30.04470, 31.23490), (30.04530, 31.23590), (30.04460, 31.23710),
                (30.04360, 31.23640), (30.04380, 31.23510), (30.04470, 31.23490),
            ]),
            speedMetersPerSecond: LocationRouteSpeed.walk.metersPerSecond),
        LocationRoute(
            id: UUID(uuidString: "5D3E1C10-0001-4000-8000-000000000002")!,
            name: "Drive along the Nile Corniche, Cairo",
            waypoints: points([
                (30.05300, 31.23200), (30.03900, 31.23100), (30.02900, 31.22850),
                (30.01300, 31.22900), (29.98500, 31.23300), (29.96500, 31.24200),
            ]),
            speedMetersPerSecond: LocationRouteSpeed.car.metersPerSecond),
        LocationRoute(
            id: UUID(uuidString: "5D3E1C10-0001-4000-8000-000000000003")!,
            name: "Loop around Apple Park",
            waypoints: points([
                (37.33770, -122.00900), (37.33690, -122.00650), (37.33490, -122.00550),
                (37.33290, -122.00650), (37.33210, -122.00900), (37.33290, -122.01150),
                (37.33490, -122.01250), (37.33690, -122.01150), (37.33770, -122.00900),
            ]),
            speedMetersPerSecond: LocationRouteSpeed.bike.metersPerSecond),
        LocationRoute(
            id: UUID(uuidString: "5D3E1C10-0001-4000-8000-000000000004")!,
            name: "Freeway drive, San Francisco to San Mateo",
            waypoints: points([
                (37.77000, -122.40500), (37.74900, -122.40450), (37.70800, -122.39400),
                (37.66300, -122.39800), (37.61000, -122.39700), (37.56500, -122.31100),
            ]),
            speedMetersPerSecond: LocationRouteSpeed.highway.metersPerSecond),
    ]
}

/// Speeds the card offers.
public enum LocationRouteSpeed: String, CaseIterable, Identifiable, Sendable {
    case walk, bike, car, highway

    public var id: String { rawValue }

    public var metersPerSecond: Double {
        switch self {
        case .walk: return 1.4
        case .bike: return 5
        case .car: return 14
        case .highway: return 30
        }
    }

    public var label: String {
        switch self {
        case .walk: return "Walk (5 km/h)"
        case .bike: return "Bike (18 km/h)"
        case .car: return "Car (50 km/h)"
        case .highway: return "Highway (108 km/h)"
        }
    }

    /// The listed speed closest to `metersPerSecond`.
    public static func closest(to metersPerSecond: Double) -> LocationRouteSpeed {
        allCases.min { abs($0.metersPerSecond - metersPerSecond) < abs($1.metersPerSecond - metersPerSecond) } ?? .car
    }
}

/// Where the device is at one moment of the playback.
public struct LocationRouteSample: Equatable, Sendable {
    /// Seconds since the start.
    public var time: Double
    public var point: LocationRoutePoint
}

/// Distances and positions along a route.
public enum LocationRouteMath {
    /// Mean Earth radius in meters.
    public static let earthRadius = 6_371_000.0

    /// Great-circle distance in meters (haversine formula).
    public static func distance(_ a: LocationRoutePoint, _ b: LocationRoutePoint) -> Double {
        let lat1 = a.latitude * .pi / 180
        let lat2 = b.latitude * .pi / 180
        let dLat = lat2 - lat1
        let dLon = (b.longitude - a.longitude) * .pi / 180
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * earthRadius * asin(min(1, sqrt(h)))
    }

    public static func totalDistance(_ points: [LocationRoutePoint]) -> Double {
        zip(points, points.dropFirst()).reduce(0) { $0 + distance($1.0, $1.1) }
    }

    /// The point `meters` along the route. Clamped to the first and last points.
    public static func point(along points: [LocationRoutePoint], atDistance meters: Double) -> LocationRoutePoint {
        guard let first = points.first else { return LocationRoutePoint(latitude: 0, longitude: 0) }
        guard meters > 0 else { return first }
        var remaining = meters
        for (a, b) in zip(points, points.dropFirst()) {
            let leg = distance(a, b)
            if remaining <= leg, leg > 0 {
                return interpolate(a, b, fraction: remaining / leg)
            }
            remaining -= leg
        }
        return points[points.count - 1]
    }

    /// A straight blend between two nearby points. Crossing the 180° meridian takes the short way.
    public static func interpolate(_ a: LocationRoutePoint, _ b: LocationRoutePoint, fraction: Double) -> LocationRoutePoint {
        let t = min(max(fraction, 0), 1)
        var dLon = b.longitude - a.longitude
        if dLon > 180 { dLon -= 360 } else if dLon < -180 { dLon += 360 }
        var longitude = a.longitude + dLon * t
        if longitude > 180 { longitude -= 360 } else if longitude < -180 { longitude += 360 }
        return LocationRoutePoint(latitude: a.latitude + (b.latitude - a.latitude) * t, longitude: longitude)
    }

    /// Every update the playback sends: one per `interval` seconds, then the last point at the end.
    public static func timeline(for route: LocationRoute, interval: Double = 1) -> [LocationRouteSample] {
        let points = route.waypoints
        guard let first = points.first else { return [] }
        let total = route.durationSeconds
        guard total > 0, interval > 0, route.speedMetersPerSecond > 0 else {
            return [LocationRouteSample(time: 0, point: first)]
        }
        var samples: [LocationRouteSample] = []
        var step = 0
        while true {
            let time = Double(step) * interval
            // Leave out a tick that falls a hair before the end; the last point follows anyway.
            guard time < total - 1e-9 else { break }
            samples.append(LocationRouteSample(
                time: time, point: point(along: points, atDistance: time * route.speedMetersPerSecond)))
            step += 1
        }
        samples.append(LocationRouteSample(time: total, point: points[points.count - 1]))
        return samples
    }
}

/// Number formats for commands and for the card.
public enum LocationRouteFormat {
    private static let posix = Locale(identifier: "en_US_POSIX")

    /// Six decimals with a dot whatever the Mac's region, such as `-122.009000`.
    public static func coordinate(_ value: Double) -> String {
        String(format: "%.6f", locale: posix, value)
    }

    /// Up to two decimals without trailing zeros, such as `1.4` or `14`.
    public static func speed(_ value: Double) -> String {
        var text = String(format: "%.2f", locale: posix, value)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }

    /// `0:07`, `12:34` or `1:02:03`.
    public static func clock(_ seconds: Double) -> String {
        let whole = seconds.isFinite ? max(0, Int(seconds.rounded())) : 0
        let h = whole / 3600, m = (whole % 3600) / 60, s = whole % 60
        let two = { (n: Int) in n < 10 ? "0\(n)" : "\(n)" }
        return h > 0 ? "\(h):\(two(m)):\(two(s))" : "\(m):\(two(s))"
    }

    /// `850 m` or `12.3 km`.
    public static func distance(_ meters: Double) -> String {
        meters < 1000
            ? "\(Int(meters.rounded())) m"
            : String(format: "%.1f km", locale: posix, meters / 1000)
    }
}

/// Reads the emulator console's answers.
public enum LocationRouteConsole {
    /// The `KO...` line the emulator console prints when it refuses a command, if any.
    /// `adb emu` can exit with 0 even then, so the output has to be read.
    public static func refusal(in result: CommandResult) -> String? {
        for text in [result.stdoutText, result.stderrText] {
            for line in text.split(whereSeparator: \.isNewline) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed == "KO" || trimmed.hasPrefix("KO:") || trimmed.hasPrefix("KO ") { return trimmed }
            }
        }
        return nil
    }

    static let tokenHint = "If it asks for a console auth token, check that ~/.emulator_console_auth_token can be read, "
        + "or empty that file to turn the check off."
}

extension IOSSimulatorController: LocationRouteCapable {
    /// `simctl location <udid> start --speed=<m/s> <lat>,<lon> ...` (Xcode 14 or later). The simulator moves
    /// by itself, one update a second; SimDeck only follows the clock to show progress.
    public func startRoute(_ route: LocationRoute, on device: Device, sleeper: any LocationRouteSleeper) async throws
        -> LocationRoutePlayback
    {
        try route.validate()
        let arguments = ["location", device.id, "start", "--speed=\(LocationRouteFormat.speed(route.speedMetersPerSecond))"]
            + route.waypoints.map(\.simctlText)
        let command = simctl(arguments)
        let result = try await runner.run(command)
        guard result.succeeded else {
            let detail = CommandError.bestMessage(stderr: result.stderrText, stdout: result.stdoutText)
            throw CommandError.failed(
                command: command.description, exitCode: result.exitCode,
                message: "The simulator couldn't start the route\(detail.isEmpty ? "" : ": \(detail)"). "
                    + "Moving routes need Xcode 14 or later.")
        }
        let clear = simctl(["location", device.id, "clear"])
        let runner = self.runner
        let playback = LocationRoutePlayback(route: route, deviceName: device.name) {
            try await runner.runChecked(clear)
        }
        let timeline = LocationRouteMath.timeline(for: route)
        playback.play { playback in
            var previous = 0.0
            for sample in timeline.dropFirst() {
                try await sleeper.sleep(seconds: sample.time - previous)
                try Task.checkCancellation()
                previous = sample.time
                playback.report(sample)
            }
        }
        return playback
    }
}

extension AndroidEmulatorController: LocationRouteCapable {
    /// Emulators have no route command, so SimDeck sends `adb emu geo fix <lon> <lat>` every second.
    public func startRoute(_ route: LocationRoute, on device: Device, sleeper: any LocationRouteSleeper) async throws
        -> LocationRoutePlayback
    {
        try route.validate()
        let timeline = LocationRouteMath.timeline(for: route)
        // Send the first point now, so a refused console shows up as an error straight away.
        try await sendRouteFix(timeline[0].point, to: device.id)
        let playback = LocationRoutePlayback(route: route, deviceName: device.name) {
            // Emulators have no "clear": the device stays at its last point.
        }
        let serial = device.id
        playback.play { playback in
            var previous = 0.0
            for sample in timeline.dropFirst() {
                try await sleeper.sleep(seconds: sample.time - previous)
                try Task.checkCancellation()
                try await self.sendRouteFix(sample.point, to: serial)
                previous = sample.time
                playback.report(sample)
            }
        }
        return playback
    }

    func sendRouteFix(_ point: LocationRoutePoint, to serial: String) async throws {
        // The emulator console takes longitude first.
        let command = emu(serial, [
            "geo", "fix", LocationRouteFormat.coordinate(point.longitude), LocationRouteFormat.coordinate(point.latitude),
        ])
        let result = try await runner.run(command)
        if let refusal = LocationRouteConsole.refusal(in: result) {
            throw CommandError.failed(
                command: command.description, exitCode: result.exitCode,
                message: "The emulator refused the location (\(refusal)). \(LocationRouteConsole.tokenHint)")
        }
        guard result.succeeded else {
            let detail = CommandError.bestMessage(stderr: result.stderrText, stdout: result.stdoutText)
            throw CommandError.failed(
                command: command.description, exitCode: result.exitCode,
                message: detail.isEmpty ? "Couldn't send the location to the emulator (exit code \(result.exitCode))." : detail)
        }
    }
}
