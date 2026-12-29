import Foundation

/// One platform's way of talking to its devices.
///
/// Features add their own capability protocols in `Features/` and conform both
/// controllers to them in extensions, so each feature lives in its own files.
public protocol DeviceController: Sendable {
    var platform: DevicePlatform { get }
    func bootedDevices() async throws -> [Device]
}

/// Result of looking for devices on every platform at once.
public struct DeviceScan: Sendable, Equatable {
    public var devices: [Device]
    /// A plain-words problem per platform whose tool failed. The other platform still shows.
    public var problems: [DevicePlatform: String]

    public init(devices: [Device] = [], problems: [DevicePlatform: String] = [:]) {
        self.devices = devices
        self.problems = problems
    }
}

public enum DeviceScanner {
    /// Asks every controller for its devices. One failing platform doesn't hide the other.
    public static func scan(_ controllers: [any DeviceController]) async -> DeviceScan {
        var scan = DeviceScan()
        await withTaskGroup(of: (DevicePlatform, Result<[Device], Error>).self) { group in
            for controller in controllers {
                group.addTask {
                    do { return (controller.platform, .success(try await controller.bootedDevices())) }
                    catch { return (controller.platform, .failure(error)) }
                }
            }
            for await (platform, result) in group {
                switch result {
                case .success(let devices): scan.devices.append(contentsOf: devices)
                case .failure(let error): scan.problems[platform] = error.localizedDescription
                }
            }
        }
        scan.devices.sort { lhs, rhs in
            if lhs.platform != rhs.platform { return lhs.platform == .ios }
            if lhs.name != rhs.name { return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending }
            return lhs.id < rhs.id
        }
        return scan
    }
}
