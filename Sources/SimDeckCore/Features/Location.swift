import Foundation

/// Devices that can pretend to be somewhere else.
public protocol LocationCapable: DeviceController {
    func setLocation(latitude: Double, longitude: Double, on device: Device) async throws
    func clearLocation(on device: Device) async throws
}

/// A place the user keeps in the list, such as an office or a test city.
public struct SavedPlace: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var latitude: Double
    public var longitude: Double

    public init(id: UUID = UUID(), name: String, latitude: Double, longitude: Double) {
        self.id = id
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
    }

    /// Short readable coordinates, such as `30.0444, 31.2357`.
    public var coordinateText: String {
        "\(LocationFeature.format(latitude, digits: 4)), \(LocationFeature.format(longitude, digits: 4))"
    }

    /// The places shown before the user saves any of their own.
    public static let examples: [SavedPlace] = [
        SavedPlace(name: "Cairo, Tahrir Square", latitude: 30.0444, longitude: 31.2357),
        SavedPlace(name: "Apple Park", latitude: 37.3349, longitude: -122.0090),
        SavedPlace(name: "Googleplex", latitude: 37.4220, longitude: -122.0841),
        SavedPlace(name: "London", latitude: 51.5072, longitude: -0.1276),
    ]

    /// `~/Library/Application Support/SimDeck/places.json`.
    public static var store: JSONStore<[SavedPlace]> { JSONStore(named: "places") }

    /// The saved places, or the examples when nothing is saved yet.
    public static func load(from store: JSONStore<[SavedPlace]> = SavedPlace.store) -> [SavedPlace] {
        store.load(default: examples)
    }
}

/// Checks, formats and reads coordinates for the location commands.
public enum LocationFeature {
    /// Throws a plain-words error when the numbers aren't a real place on Earth.
    public static func validate(latitude: Double, longitude: Double) throws {
        guard latitude.isFinite, (-90...90).contains(latitude) else {
            throw CommandError.invalidInput("Latitude must be a number from -90 to 90.")
        }
        guard longitude.isFinite, (-180...180).contains(longitude) else {
            throw CommandError.invalidInput("Longitude must be a number from -180 to 180.")
        }
    }

    /// Formats with a dot for decimals whatever the Mac's region, such as `-122.009000`.
    public static func format(_ value: Double, digits: Int = 6) -> String {
        String(format: "%.\(digits)f", locale: Locale(identifier: "en_US_POSIX"), value)
    }

    /// Reads one typed number, such as `30.0444`. Returns nil for anything else.
    public static func parseNumber(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let value = Double(trimmed), value.isFinite else { return nil }
        return value
    }

    /// Reads a pasted pair such as `30.0444, 31.2357` (latitude first, as maps apps copy it).
    public static func parsePair(_ text: String) -> (latitude: Double, longitude: Double)? {
        let parts = text.split(separator: ",", omittingEmptySubsequences: false)
        guard parts.count == 2,
              let latitude = parseNumber(String(parts[0])),
              let longitude = parseNumber(String(parts[1])),
              (try? validate(latitude: latitude, longitude: longitude)) != nil
        else { return nil }
        return (latitude, longitude)
    }

    /// Why a device can't clear its location, or nil when it can.
    public static func clearUnavailableReason(on device: Device) -> String? {
        device.platform == .android ? androidClearReason : nil
    }

    static let androidClearReason =
        "Android emulators have no command to clear a set location. Set another place instead."

    /// The `KO: ...` line the emulator console prints when it refuses a command, if any.
    /// `adb emu` can exit with 0 even then, so the output has to be read.
    public static func consoleRefusal(in result: CommandResult) -> String? {
        for text in [result.stdoutText, result.stderrText] {
            for line in text.split(whereSeparator: \.isNewline) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("KO") { return trimmed }
            }
        }
        return nil
    }
}

extension IOSSimulatorController: LocationCapable {
    public func setLocation(latitude: Double, longitude: Double, on device: Device) async throws {
        try LocationFeature.validate(latitude: latitude, longitude: longitude)
        let point = "\(LocationFeature.format(latitude)),\(LocationFeature.format(longitude))"
        try await runner.runChecked(simctl(["location", device.id, "set", point]))
    }

    public func clearLocation(on device: Device) async throws {
        try await runner.runChecked(simctl(["location", device.id, "clear"]))
    }
}

extension AndroidEmulatorController: LocationCapable {
    public func setLocation(latitude: Double, longitude: Double, on device: Device) async throws {
        try LocationFeature.validate(latitude: latitude, longitude: longitude)
        // The emulator console takes longitude first.
        let command = emu(device.id, ["geo", "fix", LocationFeature.format(longitude), LocationFeature.format(latitude)])
        let result = try await runner.run(command)
        if let refusal = LocationFeature.consoleRefusal(in: result) {
            throw CommandError.failed(
                command: command.description,
                exitCode: result.exitCode,
                message: "The emulator refused the location (\(refusal)). If it asks for a console auth token, "
                    + "check that ~/.emulator_console_auth_token can be read, or empty that file to turn the check off.")
        }
        guard result.succeeded else {
            throw CommandError.failed(
                command: command.description,
                exitCode: result.exitCode,
                message: CommandError.bestMessage(stderr: result.stderrText, stdout: result.stdoutText))
        }
    }

    public func clearLocation(on device: Device) async throws {
        throw CommandError.unsupported(LocationFeature.androidClearReason)
    }
}
