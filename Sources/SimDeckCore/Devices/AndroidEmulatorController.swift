import Foundation

/// Talks to Android emulators through `adb`.
public struct AndroidEmulatorController: DeviceController {
    public let runner: any CommandRunner
    public let adb: URL
    private let cache: AndroidDetailsCache

    public init(runner: any CommandRunner, adb: URL) {
        self.runner = runner
        self.adb = adb
        self.cache = AndroidDetailsCache()
    }

    public var platform: DevicePlatform { .android }

    /// Builds `adb -s <serial> <arguments>`.
    public func adb(_ serial: String, _ arguments: [String]) -> Command {
        Command(executable: adb, arguments: ["-s", serial] + arguments)
    }

    /// Builds `adb -s <serial> shell <commandLine>`. The device's shell parses
    /// `commandLine`, so quote every value with `AndroidShell.quote`.
    public func shell(_ serial: String, _ commandLine: String) -> Command {
        adb(serial, ["shell", commandLine])
    }

    /// Builds `adb -s <serial> emu <arguments>`, which sends an emulator console command.
    public func emu(_ serial: String, _ arguments: [String]) -> Command {
        adb(serial, ["emu"] + arguments)
    }

    public func bootedDevices() async throws -> [Device] {
        let result = try await runner.runChecked(Command(executable: adb, arguments: ["devices", "-l"]))
        let entries = AdbDeviceListParser.parse(result.stdoutText).filter { $0.isEmulator && $0.isReady }
        var devices: [Device] = []
        for entry in entries {
            devices.append(await details(for: entry))
        }
        return devices
    }

    private func details(for entry: AdbDeviceEntry) async -> Device {
        if let cached = await cache.device(for: entry.serial) { return cached }
        let fallbackName = entry.properties["model"].map(AdbDeviceListParser.displayName(forAVD:)) ?? entry.serial
        var name = fallbackName
        if let avd = try? await runner.run(emu(entry.serial, ["avd", "name"])), avd.succeeded,
           let parsed = AdbDeviceListParser.parseAVDName(avd.stdoutText) {
            name = AdbDeviceListParser.displayName(forAVD: parsed)
        }
        var release: String?
        var apiLevel: Int?
        if let props = try? await runner.run(shell(entry.serial, "getprop ro.build.version.release; getprop ro.build.version.sdk")),
           props.succeeded {
            let lines = props.stdoutText.split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            release = lines.first.flatMap { $0.isEmpty ? nil : $0 }
            apiLevel = lines.dropFirst().first.flatMap { Int($0) }
        }
        let version = release.map { "Android \($0)" } ?? "Android"
        let device = Device(id: entry.serial, name: name, osVersion: version, platform: .android, apiLevel: apiLevel)
        // Only remember complete answers, so a still-booting emulator is asked again.
        if release != nil { await cache.store(device) }
        return device
    }
}

/// Remembers emulator names and versions so polling doesn't ask every few seconds.
actor AndroidDetailsCache {
    private var devices: [String: Device] = [:]
    func device(for serial: String) -> Device? { devices[serial] }
    func store(_ device: Device) { devices[device.id] = device }
}
