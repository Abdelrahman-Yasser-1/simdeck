import Foundation

/// Light or dark mode on a device.
public enum Appearance: String, Codable, Sendable, CaseIterable, Hashable {
    case light
    case dark

    public var displayName: String {
        switch self {
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }

    /// Why a device can't switch dark mode, or nil when it can.
    public static func unavailableReason(on device: Device) -> String? {
        if device.platform == .android, let level = device.apiLevel, level < minimumAndroidAPILevel {
            return androidTooOldReason
        }
        return nil
    }

    /// Android 10, the first version with a system-wide dark theme.
    public static let minimumAndroidAPILevel = 29

    static let androidTooOldReason = "Android 9 and older can't switch dark mode by command."

    /// Reads `xcrun simctl ui <udid> appearance`, which prints `light`, `dark` or `unsupported`.
    public static func parseSimctl(_ text: String) -> Appearance? {
        Appearance(rawValue: text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }

    /// Reads `cmd uimode night`, which prints `Night mode: yes`, `no`, `auto` or `custom`.
    /// Only `yes` and `no` are a fixed look; the others give nil.
    public static func parseUIMode(_ text: String) -> Appearance? {
        for line in text.split(whereSeparator: \.isNewline) {
            let lowered = line.trimmingCharacters(in: .whitespaces).lowercased()
            guard lowered.hasPrefix("night mode:") else { continue }
            let value = lowered.dropFirst("night mode:".count).trimmingCharacters(in: .whitespaces)
            switch value {
            case "yes": return .dark
            case "no": return .light
            default: return nil
            }
        }
        return nil
    }
}

/// Devices that can switch between light and dark mode.
public protocol AppearanceCapable: DeviceController {
    func setAppearance(_ appearance: Appearance, on device: Device) async throws
    /// The current look, or nil when the device doesn't say (unsupported, automatic).
    func currentAppearance(on device: Device) async throws -> Appearance?
}

extension IOSSimulatorController: AppearanceCapable {
    public func setAppearance(_ appearance: Appearance, on device: Device) async throws {
        try await runner.runChecked(simctl(["ui", device.id, "appearance", appearance.rawValue]))
    }

    public func currentAppearance(on device: Device) async throws -> Appearance? {
        let result = try await runner.runChecked(simctl(["ui", device.id, "appearance"]))
        return Appearance.parseSimctl(result.stdoutText)
    }
}

extension AndroidEmulatorController: AppearanceCapable {
    public func setAppearance(_ appearance: Appearance, on device: Device) async throws {
        try Self.requireDarkModeSupport(device)
        let value = appearance == .dark ? "yes" : "no"
        try await runner.runChecked(shell(device.id, "cmd uimode night \(value)"))
    }

    public func currentAppearance(on device: Device) async throws -> Appearance? {
        try Self.requireDarkModeSupport(device)
        let result = try await runner.runChecked(shell(device.id, "cmd uimode night"))
        return Appearance.parseUIMode(result.stdoutText)
    }

    private static func requireDarkModeSupport(_ device: Device) throws {
        if let reason = Appearance.unavailableReason(on: device) {
            throw CommandError.unsupported(reason)
        }
    }
}
