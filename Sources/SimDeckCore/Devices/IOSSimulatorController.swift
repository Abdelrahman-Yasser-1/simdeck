import Foundation

/// Talks to iOS simulators through `xcrun simctl`.
public struct IOSSimulatorController: DeviceController {
    public let runner: any CommandRunner
    public let xcrun: URL

    public init(runner: any CommandRunner, xcrun: URL) {
        self.runner = runner
        self.xcrun = xcrun
    }

    public var platform: DevicePlatform { .ios }

    /// Builds `xcrun simctl <arguments>`.
    public func simctl(_ arguments: [String]) -> Command {
        Command(executable: xcrun, arguments: ["simctl"] + arguments)
    }

    public func bootedDevices() async throws -> [Device] {
        let result = try await runner.runChecked(simctl(["list", "devices", "booted", "-j"]))
        return try SimctlDeviceListParser.parse(result.stdout)
    }
}
