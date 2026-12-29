import Foundation

/// Sets the status bar to the clean look app stores expect: 9:41, full signal, full battery.
public protocol StatusBarCapable: DeviceController {
    /// Shows 9:41, full Wi-Fi and cell bars, a full battery and no carrier name or notification icons.
    func applyCleanStatusBar(on device: Device) async throws
    /// Puts the real status bar back.
    func resetStatusBar(on device: Device) async throws
}

/// The exact commands for a clean status bar, kept in one place so tests and docs match.
public enum StatusBarCommands {
    /// `xcrun simctl status_bar <udid> override ...` arguments after `simctl`.
    public static func iosOverride(udid: String) -> [String] {
        [
            "status_bar", udid, "override",
            "--time", "9:41",
            "--dataNetwork", "wifi",
            "--wifiMode", "active",
            "--wifiBars", "3",
            "--cellularMode", "active",
            "--cellularBars", "4",
            "--operatorName", "",
            "--batteryState", "charged",
            "--batteryLevel", "100",
        ]
    }

    /// `xcrun simctl status_bar <udid> clear` arguments after `simctl`.
    public static func iosClear(udid: String) -> [String] {
        ["status_bar", udid, "clear"]
    }

    private static let demoBroadcast = "am broadcast -a com.android.systemui.demo -e command"

    /// SystemUI demo mode, as one line for `adb shell`. Each step only runs if the one before worked.
    public static let androidEnterLine = [
        "settings put global sysui_demo_allowed 1",
        "\(demoBroadcast) enter",
        "\(demoBroadcast) clock -e hhmm 0941",
        "\(demoBroadcast) battery -e level 100 -e plugged false",
        "\(demoBroadcast) network -e wifi show -e level 4",
        "\(demoBroadcast) network -e mobile show -e datatype none -e level 4",
        "\(demoBroadcast) notifications -e visible false",
    ].joined(separator: " && ")

    /// Leaves SystemUI demo mode, so the real status bar comes back.
    public static let androidExitLine = "\(demoBroadcast) exit"
}

extension IOSSimulatorController: StatusBarCapable {
    public func applyCleanStatusBar(on device: Device) async throws {
        try await runner.runChecked(simctl(StatusBarCommands.iosOverride(udid: device.id)))
    }

    public func resetStatusBar(on device: Device) async throws {
        try await runner.runChecked(simctl(StatusBarCommands.iosClear(udid: device.id)))
    }
}

extension AndroidEmulatorController: StatusBarCapable {
    public func applyCleanStatusBar(on device: Device) async throws {
        try await runner.runChecked(shell(device.id, StatusBarCommands.androidEnterLine))
    }

    public func resetStatusBar(on device: Device) async throws {
        try await runner.runChecked(shell(device.id, StatusBarCommands.androidExitLine))
    }
}
