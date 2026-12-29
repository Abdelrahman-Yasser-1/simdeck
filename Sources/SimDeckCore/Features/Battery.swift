import Foundation

/// The battery status the emulator reports (`power status <value>`).
public enum BatteryChargeStatus: String, CaseIterable, Sendable {
    case unknown
    case charging
    case discharging
    case notCharging = "not-charging"
    case full
}

/// A cell network registration state (`gsm data <state>` and `gsm voice <state>`).
public enum BatteryCellState: String, CaseIterable, Identifiable, Sendable {
    case home
    case roaming
    case searching
    case denied
    case unregistered
    case on
    case off

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .home, .on: return "Connected"
        case .roaming: return "Roaming"
        case .searching: return "Searching"
        case .denied: return "Emergency calls only"
        case .unregistered, .off: return "No service"
        }
    }

    /// The states worth showing in a menu (`on` and `off` repeat `home` and `unregistered`).
    public static let menuChoices: [BatteryCellState] = [.home, .roaming, .searching, .denied, .unregistered]
}

/// Ready-made battery and signal setups for Android emulators.
public enum BatteryPreset: String, CaseIterable, Identifiable, Sendable {
    case lowBattery
    case charging
    case full
    case noSignal
    case normal

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .lowBattery: return "Low 5%"
        case .charging: return "Charging 50%"
        case .full: return "Full"
        case .noSignal: return "No signal"
        case .normal: return "Normal"
        }
    }

    /// The console commands (after `adb -s <serial> emu`) the preset sends, in order.
    /// Battery presets only touch the battery; No signal only touches the radio; Normal resets both.
    public var consoleArguments: [[String]] {
        switch self {
        case .lowBattery:
            return [BatteryConsole.charger(false), BatteryConsole.status(.discharging), ["power", "capacity", "5"]]
        case .charging:
            return [BatteryConsole.charger(true), BatteryConsole.status(.charging), ["power", "capacity", "50"]]
        case .full:
            return [BatteryConsole.charger(true), BatteryConsole.status(.full), ["power", "capacity", "100"]]
        case .noSignal:
            return [["gsm", "signal-profile", "0"], BatteryConsole.data(.off), BatteryConsole.voice(.off)]
        case .normal:
            return [
                BatteryConsole.charger(true), BatteryConsole.status(.charging), ["power", "capacity", "100"],
                ["gsm", "signal-profile", "4"], BatteryConsole.data(.on), BatteryConsole.voice(.on),
            ]
        }
    }
}

/// Builds and checks emulator console commands for the battery and radio.
public enum BatteryConsole {
    public static let levelRange = 0...100
    public static let signalRange = 0...4

    public static let iosUnsupportedReason =
        "The iOS Simulator has no battery or cell radio to fake. Only the status bar picture can change, "
        + "in the Status bar card."

    /// Names for signal profiles 0 to 4. The console docs don't describe them; 0 is the weakest.
    public static func signalName(_ profile: Int) -> String {
        switch profile {
        case 0: return "None"
        case 1: return "Poor"
        case 2: return "Moderate"
        case 3: return "Good"
        case 4: return "Great"
        default: return "\(profile)"
        }
    }

    /// `power capacity <percent>`, checked to be 0–100.
    public static func capacity(_ percent: Int) throws -> [String] {
        guard levelRange.contains(percent) else {
            throw CommandError.invalidInput("The battery level must be between 0 and 100%.")
        }
        return ["power", "capacity", String(percent)]
    }

    /// `power ac on|off`.
    public static func charger(_ connected: Bool) -> [String] {
        ["power", "ac", connected ? "on" : "off"]
    }

    /// `power status <status>`.
    public static func status(_ status: BatteryChargeStatus) -> [String] {
        ["power", "status", status.rawValue]
    }

    /// `gsm signal-profile <0-4>`, checked to be in range.
    public static func signalProfile(_ profile: Int) throws -> [String] {
        guard signalRange.contains(profile) else {
            throw CommandError.invalidInput("The signal strength must be between 0 and 4 bars.")
        }
        return ["gsm", "signal-profile", String(profile)]
    }

    /// `gsm data <state>`.
    public static func data(_ state: BatteryCellState) -> [String] {
        ["gsm", "data", state.rawValue]
    }

    /// `gsm voice <state>`.
    public static func voice(_ state: BatteryCellState) -> [String] {
        ["gsm", "voice", state.rawValue]
    }
}

/// Devices whose battery and cell signal can be faked.
public protocol BatteryCapable: Sendable {
    func applyBatteryPreset(_ preset: BatteryPreset, on device: Device) async throws
    func setBatteryLevel(_ percent: Int, on device: Device) async throws
    /// Plugged in sets `power ac on` and status charging; unplugged sets `power ac off` and discharging.
    func setBatteryCharger(pluggedIn: Bool, on device: Device) async throws
    func setBatterySignal(profile: Int, on device: Device) async throws
    /// Sets both mobile data and voice registration.
    func setBatteryCellState(_ state: BatteryCellState, on device: Device) async throws
}

extension AndroidEmulatorController: BatteryCapable {
    private func runBatteryConsole(_ lists: [[String]], on device: Device) async throws {
        guard device.platform == .android else {
            throw CommandError.unsupported(BatteryConsole.iosUnsupportedReason)
        }
        for arguments in lists {
            try await runNetworkConsole(device.id, arguments)
        }
    }

    public func applyBatteryPreset(_ preset: BatteryPreset, on device: Device) async throws {
        try await runBatteryConsole(preset.consoleArguments, on: device)
    }

    public func setBatteryLevel(_ percent: Int, on device: Device) async throws {
        try await runBatteryConsole([try BatteryConsole.capacity(percent)], on: device)
    }

    public func setBatteryCharger(pluggedIn: Bool, on device: Device) async throws {
        try await runBatteryConsole(
            [BatteryConsole.charger(pluggedIn), BatteryConsole.status(pluggedIn ? .charging : .discharging)],
            on: device)
    }

    public func setBatterySignal(profile: Int, on device: Device) async throws {
        try await runBatteryConsole([try BatteryConsole.signalProfile(profile)], on: device)
    }

    public func setBatteryCellState(_ state: BatteryCellState, on device: Device) async throws {
        try await runBatteryConsole([BatteryConsole.data(state), BatteryConsole.voice(state)], on: device)
    }
}

extension IOSSimulatorController: BatteryCapable {
    public func applyBatteryPreset(_ preset: BatteryPreset, on device: Device) async throws {
        throw CommandError.unsupported(BatteryConsole.iosUnsupportedReason)
    }

    public func setBatteryLevel(_ percent: Int, on device: Device) async throws {
        throw CommandError.unsupported(BatteryConsole.iosUnsupportedReason)
    }

    public func setBatteryCharger(pluggedIn: Bool, on device: Device) async throws {
        throw CommandError.unsupported(BatteryConsole.iosUnsupportedReason)
    }

    public func setBatterySignal(profile: Int, on device: Device) async throws {
        throw CommandError.unsupported(BatteryConsole.iosUnsupportedReason)
    }

    public func setBatteryCellState(_ state: BatteryCellState, on device: Device) async throws {
        throw CommandError.unsupported(BatteryConsole.iosUnsupportedReason)
    }
}
