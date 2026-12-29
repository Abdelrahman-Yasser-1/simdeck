import Foundation
import SimDeckCore

/// Everything outside the command line that a run needs. Tests swap in a fake runner.
public struct CLIEnvironment: Sendable {
    public var runner: any CommandRunner
    public var locator: ToolLocator
    /// Where relative paths (such as a screenshot path) start from.
    public var currentDirectory: URL
    public var now: @Sendable () -> Date
    public var timeZone: TimeZone

    public init(
        runner: any CommandRunner,
        locator: ToolLocator = ToolLocator(),
        currentDirectory: URL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true),
        now: @escaping @Sendable () -> Date = { Date() },
        timeZone: TimeZone = .current
    ) {
        self.runner = runner
        self.locator = locator
        self.currentDirectory = currentDirectory
        self.now = now
        self.timeZone = timeZone
    }

    /// The real thing: runs processes, looks for tools in the usual places.
    public static func live() -> CLIEnvironment {
        CLIEnvironment(runner: ProcessCommandRunner())
    }
}

/// A device picked for a command, with the controller that talks to it.
public struct CLIResolvedDevice: Sendable {
    public var device: Device
    public var controller: any DeviceController
}

/// What a command gets to work with: the shared options and the environment.
public struct CLIContext: Sendable {
    public var options: CLIGlobalOptions
    public var environment: CLIEnvironment

    public init(options: CLIGlobalOptions, environment: CLIEnvironment) {
        self.options = options
        self.environment = environment
    }

    /// The iOS and Android controllers for the tools that were found, and a note per tool that wasn't.
    public func controllers() throws -> (controllers: [any DeviceController], missing: [String]) {
        let locator = environment.locator
        let runner = environment.runner
        var controllers: [any DeviceController] = []
        var missing: [String] = []

        if let xcrun = locator.locateXcrun(override: options.xcrunPath) {
            controllers.append(IOSSimulatorController(runner: runner, xcrun: xcrun))
        } else if let path = options.xcrunPath {
            throw CLIError.failure("There's no program to run at \(path) (from --xcrun).")
        } else {
            missing.append("xcrun wasn't found, so iOS simulators aren't listed. Install Xcode, or pass --xcrun <path>.")
        }

        if let adb = locator.locateAdb(override: options.adbPath) {
            controllers.append(AndroidEmulatorController(runner: runner, adb: adb))
        } else if let path = options.adbPath {
            throw CLIError.failure("There's no program to run at \(path) (from --adb).")
        } else {
            missing.append(
                "adb wasn't found, so Android emulators aren't listed. Install Android Studio's platform tools, "
                    + "set ANDROID_HOME, or pass --adb <path>.")
        }
        return (controllers, missing)
    }

    /// Lists booted devices on every platform whose tool was found.
    public func scan() async throws -> (scan: DeviceScan, controllers: [any DeviceController], missing: [String]) {
        let (controllers, missing) = try controllers()
        let scan = await DeviceScanner.scan(controllers)
        return (scan, controllers, missing)
    }

    /// The device the command acts on, following `CLIDeviceResolver`'s rules.
    public func resolveDevice() async throws -> CLIResolvedDevice {
        let (scan, controllers, missing) = try await scan()
        let device = try CLIDeviceResolver.resolve(options.device, in: scan, notes: missing)
        guard let controller = controllers.first(where: { $0.platform == device.platform }) else {
            throw CLIError.failure("SimDeck can't talk to \(device.name).")
        }
        return CLIResolvedDevice(device: device, controller: controller)
    }

    /// The device plus its controller cast to a feature's capability, or a plain-words reason.
    public func resolve<Capability>(
        _ capability: Capability.Type,
        unsupported: (Device) -> String
    ) async throws -> (device: Device, controller: Capability) {
        let resolved = try await resolveDevice()
        guard let controller = resolved.controller as? Capability else {
            throw CommandError.unsupported(unsupported(resolved.device))
        }
        return (resolved.device, controller)
    }
}

/// Picks the device a command acts on.
///
/// - With `--device`: a UDID or serial (any case) wins; otherwise a name, compared without regard to case.
///   A name that fits several devices is an error that lists them.
/// - Without `--device`: the one booted device, or an error listing them when there are several.
public enum CLIDeviceResolver {
    public static func resolve(_ query: String?, in scan: DeviceScan, notes: [String] = []) throws -> Device {
        let devices = scan.devices
        guard let raw = query?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            switch devices.count {
            case 0:
                throw CLIError.failure(noDevicesMessage(scan: scan, notes: notes))
            case 1:
                return devices[0]
            default:
                throw CLIError.failure(
                    "\(devices.count) devices are booted. Pick one with --device <udid|serial|name>:\n"
                        + list(devices))
            }
        }
        if let byID = devices.first(where: { $0.id.caseInsensitiveCompare(raw) == .orderedSame }) {
            return byID
        }
        let byName = devices.filter { $0.name.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(raw) == .orderedSame }
        switch byName.count {
        case 1:
            return byName[0]
        case 0:
            if devices.isEmpty {
                throw CLIError.failure("No booted device matches \"\(raw)\". " + noDevicesMessage(scan: scan, notes: notes))
            }
            throw CLIError.failure("No booted device matches \"\(raw)\". Booted devices:\n" + list(devices))
        default:
            throw CLIError.failure(
                "\"\(raw)\" matches \(byName.count) booted devices. Use the UDID or serial instead:\n" + list(byName))
        }
    }

    /// One indented line per device: name, OS and id.
    public static func list(_ devices: [Device]) -> String {
        devices.map { "  \($0.name) (\($0.osVersion))  \($0.id)" }.joined(separator: "\n")
    }

    static func noDevicesMessage(scan: DeviceScan, notes: [String]) -> String {
        var lines = ["No booted iOS simulator or Android emulator was found. Boot one and try again."]
        for platform in DevicePlatform.allCases {
            if let problem = scan.problems[platform] {
                lines.append("\(platform.displayName): \(problem)")
            }
        }
        lines.append(contentsOf: notes)
        return lines.joined(separator: "\n")
    }
}
