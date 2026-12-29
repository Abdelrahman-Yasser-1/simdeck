import Foundation

/// One line of `adb devices -l`.
public struct AdbDeviceEntry: Sendable, Equatable {
    public var serial: String
    /// `device`, `offline`, `unauthorized`, ...
    public var state: String
    /// Key/value pairs such as `model`, `product`, `transport_id`.
    public var properties: [String: String]

    public var isEmulator: Bool { serial.hasPrefix("emulator-") }
    public var isReady: Bool { state == "device" }
}

/// Parses `adb devices -l`.
public enum AdbDeviceListParser {
    public static func parse(_ text: String) -> [AdbDeviceEntry] {
        var entries: [AdbDeviceEntry] = []
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("List of devices") || line.hasPrefix("*") { continue }
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard parts.count >= 2 else { continue }
            var properties: [String: String] = [:]
            for part in parts.dropFirst(2) {
                guard let colon = part.firstIndex(of: ":") else { continue }
                properties[String(part[..<colon])] = String(part[part.index(after: colon)...])
            }
            entries.append(AdbDeviceEntry(serial: parts[0], state: parts[1], properties: properties))
        }
        return entries
    }

    /// Reads the AVD name from `adb -s <serial> emu avd name`, which prints the name then `OK`.
    public static func parseAVDName(_ text: String) -> String? {
        let lines = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && $0 != "OK" && !$0.hasPrefix("KO") }
        return lines.first
    }

    /// Makes an AVD name readable: `Pixel_7_API_34` becomes `Pixel 7 API 34`.
    public static func displayName(forAVD name: String) -> String {
        name.replacingOccurrences(of: "_", with: " ")
    }
}
