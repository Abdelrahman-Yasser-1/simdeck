import Foundation

/// Parses `xcrun simctl list devices booted -j`.
public enum SimctlDeviceListParser {
    private struct Root: Decodable {
        let devices: [String: [Entry]]
    }

    private struct Entry: Decodable {
        let udid: String
        let name: String
        let state: String?
    }

    public static func parse(_ data: Data) throws -> [Device] {
        let root: Root
        do {
            root = try JSONDecoder().decode(Root.self, from: data)
        } catch {
            throw CommandError.invalidOutput("Couldn't read the simulator list from simctl.")
        }
        var devices: [Device] = []
        for (runtime, entries) in root.devices {
            let version = runtimeDisplayName(runtime)
            for entry in entries where (entry.state ?? "Booted") == "Booted" {
                devices.append(Device(id: entry.udid, name: entry.name, osVersion: version, platform: .ios))
            }
        }
        return devices.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Turns `com.apple.CoreSimulator.SimRuntime.iOS-18-2` into `iOS 18.2`.
    public static func runtimeDisplayName(_ identifier: String) -> String {
        let marker = "SimRuntime."
        let tail: Substring
        if let range = identifier.range(of: marker) {
            tail = identifier[range.upperBound...]
        } else {
            tail = Substring(identifier)
        }
        let parts = tail.split(separator: "-")
        guard let os = parts.first else { return identifier }
        let name = os == "xrOS" ? "visionOS" : String(os)
        let version = parts.dropFirst().joined(separator: ".")
        return version.isEmpty ? name : "\(name) \(version)"
    }
}
