import Foundation

/// The accessibility settings SimDeck can switch.
public enum AccessibilitySetting: String, CaseIterable, Sendable, Hashable {
    case textSize
    case boldText
    case increasedContrast

    /// The setting's name on a platform, in the words that platform's Settings app uses.
    public func title(for platform: DevicePlatform) -> String {
        switch self {
        case .textSize: return "Text size"
        case .boldText: return "Bold text"
        case .increasedContrast: return platform == .ios ? "Increase contrast" : "High contrast text"
        }
    }

    /// Why a device can't switch this setting, or nil when it can.
    /// An Android device whose API level isn't known yet is treated as able, and the command decides.
    public func unavailableReason(on device: Device) -> String? {
        switch (self, device.platform) {
        case (.textSize, _):
            return nil
        case (.boldText, .ios):
            return AccessibilitySupport.iosBoldTextReason
        case (.boldText, .android):
            if let level = device.apiLevel, level < AccessibilitySupport.androidBoldTextMinimumAPILevel {
                return AccessibilitySupport.androidBoldTextTooOldReason
            }
            return nil
        case (.increasedContrast, .ios):
            return nil
        case (.increasedContrast, .android):
            if let level = device.apiLevel, level < AccessibilitySupport.androidHighContrastMinimumAPILevel {
                return AccessibilitySupport.androidHighContrastTooOldReason
            }
            return nil
        }
    }
}

/// Minimum versions and plain-words reasons.
public enum AccessibilitySupport {
    /// Android 12, the first version with a bold text setting (`font_weight_adjustment`).
    public static let androidBoldTextMinimumAPILevel = 31
    /// Android 5, the first version with high contrast text.
    public static let androidHighContrastMinimumAPILevel = 21
    /// Android 14, the first version that scales text up to 200%.
    public static let androidLargestScaleMinimumAPILevel = 34

    static let iosBoldTextReason =
        "iOS simulators have no command for bold text. Turn it on in the simulator's Settings app, under Accessibility > Display & Text Size."
    static let androidBoldTextTooOldReason = "Bold text needs Android 12 or newer."
    static let androidHighContrastTooOldReason = "High contrast text needs Android 5 or newer."
    static let androidLargestScaleTooOldReason = "Text at 200% needs Android 14 or newer."

    /// Formats a font scale for `settings put`: always a dot, never a comma, whatever the Mac's region,
    /// with at least one decimal (`1.0`, `1.15`, `0.85`).
    public static func formatFontScale(_ scale: Double) -> String {
        var text = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), scale)
        while text.hasSuffix("0"), let dot = text.firstIndex(of: "."), text.distance(from: dot, to: text.endIndex) > 2 {
            text.removeLast()
        }
        return text
    }
}

/// One text size a device can use.
public struct AccessibilityTextSize: Hashable, Sendable, Identifiable {
    public var platform: DevicePlatform
    /// What goes on the command line: a simctl category such as `accessibility-large`,
    /// or an Android font scale such as `1.15`.
    public var value: String
    /// What the user sees, such as "Extra large" or "115%".
    public var title: String
    /// The Android font scale; nil on iOS.
    public var fontScale: Double?

    public var id: String { "\(platform.rawValue):\(value)" }

    public init(platform: DevicePlatform, value: String, title: String, fontScale: Double? = nil) {
        self.platform = platform
        self.value = value
        self.title = title
        self.fontScale = fontScale
    }

    /// The twelve iOS Dynamic Type sizes, smallest first, as `simctl ui content_size` names them.
    public static let iosSizes: [AccessibilityTextSize] = iosNames.map {
        AccessibilityTextSize(platform: .ios, value: $0.value, title: $0.title)
    }

    private static let iosNames: [(value: String, title: String)] = [
        ("extra-small", "Extra small"),
        ("small", "Small"),
        ("medium", "Medium"),
        ("large", "Large (default)"),
        ("extra-large", "Extra large"),
        ("extra-extra-large", "Extra extra large"),
        ("extra-extra-extra-large", "Extra extra extra large"),
        ("accessibility-medium", "Accessibility medium"),
        ("accessibility-large", "Accessibility large"),
        ("accessibility-extra-large", "Accessibility extra large"),
        ("accessibility-extra-extra-large", "Accessibility extra extra large"),
        ("accessibility-extra-extra-extra-large", "Accessibility largest"),
    ]

    /// Android font scales, smallest first.
    public static let androidScales: [Double] = [0.85, 1.0, 1.15, 1.3, 1.5, 1.8, 2.0]

    /// The Android sizes a device can use. 200% only appears on Android 14 and newer
    /// (or when the API level isn't known yet).
    public static func androidSizes(apiLevel: Int?) -> [AccessibilityTextSize] {
        androidScales
            .filter { scale in
                guard scale > 1.8, let apiLevel else { return true }
                return apiLevel >= AccessibilitySupport.androidLargestScaleMinimumAPILevel
            }
            .map(androidSize(scale:))
    }

    static func androidSize(scale: Double) -> AccessibilityTextSize {
        let percent = Int((scale * 100).rounded())
        let title = scale == 1.0 ? "\(percent)% (default)" : "\(percent)%"
        return AccessibilityTextSize(
            platform: .android, value: AccessibilitySupport.formatFontScale(scale), title: title, fontScale: scale)
    }

    /// Every size the device can use, smallest first.
    public static func options(for device: Device) -> [AccessibilityTextSize] {
        device.platform == .ios ? iosSizes : androidSizes(apiLevel: device.apiLevel)
    }

    /// The size a new device starts with.
    public static func defaultSize(for platform: DevicePlatform) -> AccessibilityTextSize {
        platform == .ios ? iosSizes[3] : androidSize(scale: 1.0)
    }

    /// The biggest size the device can use.
    public static func largest(for device: Device) -> AccessibilityTextSize {
        options(for: device).last ?? defaultSize(for: device.platform)
    }

    /// Matches `simctl ui <udid> content_size` output. `unknown` and `unsupported` give nil.
    public static func parseIOS(_ text: String) -> AccessibilityTextSize? {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return iosSizes.first { $0.value == name }
    }

    /// Matches `settings get system font_scale` output to the nearest known size.
    /// `null` (never set) means the default. A scale between the known ones gives nil.
    public static func parseAndroid(_ text: String) -> AccessibilityTextSize? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "null" { return defaultSize(for: .android) }
        guard let scale = Double(trimmed) else { return nil }
        return androidScales.first { abs($0 - scale) < 0.01 }.map(androidSize(scale:))
    }
}

/// What a device reports for each setting. Nil means unknown.
public struct AccessibilityState: Sendable, Equatable {
    public var textSize: AccessibilityTextSize?
    public var boldText: Bool?
    public var increasedContrast: Bool?

    public init(textSize: AccessibilityTextSize? = nil, boldText: Bool? = nil, increasedContrast: Bool? = nil) {
        self.textSize = textSize
        self.boldText = boldText
        self.increasedContrast = increasedContrast
    }

    /// Reads the three lines printed by the Android read command:
    /// font scale, font weight adjustment, high contrast text.
    public static func parseAndroid(_ text: String) -> AccessibilityState {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        func line(_ index: Int) -> String? { index < lines.count ? lines[index] : nil }
        func flag(_ value: String?) -> Bool? {
            guard let value else { return nil }
            if value.isEmpty || value == "null" { return false }
            return Int(value).map { $0 > 0 }
        }
        return AccessibilityState(
            textSize: line(0).flatMap(AccessibilityTextSize.parseAndroid),
            boldText: flag(line(1)),
            increasedContrast: flag(line(2)))
    }

    /// Reads `simctl ui <udid> increase_contrast`, which prints `enabled`, `disabled`, `unsupported` or `unknown`.
    public static func parseIOSContrast(_ text: String) -> Bool? {
        switch text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "enabled": return true
        case "disabled": return false
        default: return nil
        }
    }
}

/// One-click combinations shown on the card.
public enum AccessibilityPreset: String, CaseIterable, Sendable, Hashable {
    case largestText
    case boldAndContrast
    case reset

    public var title: String {
        switch self {
        case .largestText: return "Largest text"
        case .boldAndContrast: return "Bold + contrast"
        case .reset: return "Reset"
        }
    }
}

/// Devices that can switch text size, bold text and contrast.
public protocol AccessibilityCapable: DeviceController {
    func setTextSize(_ size: AccessibilityTextSize, on device: Device) async throws
    func setBoldText(_ enabled: Bool, on device: Device) async throws
    func setIncreasedContrast(_ enabled: Bool, on device: Device) async throws
    /// Puts text size, bold text and contrast back to the defaults.
    func resetAccessibility(on device: Device) async throws
    /// What the device uses now. Parts it can't tell are nil.
    func currentAccessibility(on device: Device) async throws -> AccessibilityState
}

extension AccessibilityCapable {
    /// Checks a size belongs to this device's platform and is one it can use.
    func requireUsable(_ size: AccessibilityTextSize, on device: Device) throws {
        guard size.platform == device.platform else {
            throw CommandError.invalidInput("That text size is for \(size.platform.displayName), not \(device.platform.displayName).")
        }
        guard AccessibilityTextSize.options(for: device).contains(size) else {
            if device.platform == .android, let scale = size.fontScale, scale > 1.8 {
                throw CommandError.unsupported(AccessibilitySupport.androidLargestScaleTooOldReason)
            }
            throw CommandError.invalidInput("\"\(size.title)\" isn't a text size this device has.")
        }
    }

    func requireSupport(_ setting: AccessibilitySetting, on device: Device) throws {
        if let reason = setting.unavailableReason(on: device) {
            throw CommandError.unsupported(reason)
        }
    }

    /// Runs a preset and returns a short message for the status line.
    public func applyAccessibilityPreset(_ preset: AccessibilityPreset, on device: Device) async throws -> String {
        switch preset {
        case .largestText:
            let size = AccessibilityTextSize.largest(for: device)
            try await setTextSize(size, on: device)
            return "Text size is now \(size.title)."
        case .boldAndContrast:
            let contrast = AccessibilitySetting.increasedContrast.title(for: device.platform)
            if let reason = AccessibilitySetting.increasedContrast.unavailableReason(on: device) {
                throw CommandError.unsupported(reason)
            }
            let boldReason = AccessibilitySetting.boldText.unavailableReason(on: device)
            if boldReason == nil {
                try await setBoldText(true, on: device)
            }
            try await setIncreasedContrast(true, on: device)
            if boldReason == nil {
                return "Bold text and \(contrast.lowercased()) are on."
            }
            return "\(contrast) is on. Bold text can't be switched by command on this device."
        case .reset:
            try await resetAccessibility(on: device)
            if AccessibilitySetting.boldText.unavailableReason(on: device) == nil {
                return "Text size, bold text and contrast are back to normal."
            }
            return "Text size and contrast are back to normal."
        }
    }
}

extension IOSSimulatorController: AccessibilityCapable {
    public func setTextSize(_ size: AccessibilityTextSize, on device: Device) async throws {
        try requireUsable(size, on: device)
        try await runner.runChecked(simctl(["ui", device.id, "content_size", size.value]))
    }

    public func setBoldText(_ enabled: Bool, on device: Device) async throws {
        try requireSupport(.boldText, on: device)
    }

    public func setIncreasedContrast(_ enabled: Bool, on device: Device) async throws {
        try await runner.runChecked(simctl(["ui", device.id, "increase_contrast", enabled ? "enabled" : "disabled"]))
    }

    public func resetAccessibility(on device: Device) async throws {
        try await setTextSize(AccessibilityTextSize.defaultSize(for: .ios), on: device)
        try await setIncreasedContrast(false, on: device)
    }

    public func currentAccessibility(on device: Device) async throws -> AccessibilityState {
        // Each read is separate, so an older Xcode that lacks one still reports the other.
        let size = try? await runner.runChecked(simctl(["ui", device.id, "content_size"]))
        let contrast = try? await runner.runChecked(simctl(["ui", device.id, "increase_contrast"]))
        return AccessibilityState(
            textSize: size.flatMap { AccessibilityTextSize.parseIOS($0.stdoutText) },
            boldText: nil,
            increasedContrast: contrast.flatMap { AccessibilityState.parseIOSContrast($0.stdoutText) })
    }
}

extension AndroidEmulatorController: AccessibilityCapable {
    /// The value `font_weight_adjustment` takes for bold text, the same one Android's Settings app uses.
    static let accessibilityBoldWeight = 300

    public func setTextSize(_ size: AccessibilityTextSize, on device: Device) async throws {
        try requireUsable(size, on: device)
        // `size.value` comes from SimDeck's own list of scales (checked above), so it's a plain number.
        try await runner.runChecked(shell(device.id, "settings put system font_scale \(size.value)"))
    }

    public func setBoldText(_ enabled: Bool, on device: Device) async throws {
        try requireSupport(.boldText, on: device)
        let weight = enabled ? Self.accessibilityBoldWeight : 0
        try await runner.runChecked(shell(device.id, "settings put secure font_weight_adjustment \(weight)"))
    }

    public func setIncreasedContrast(_ enabled: Bool, on device: Device) async throws {
        try requireSupport(.increasedContrast, on: device)
        try await runner.runChecked(shell(device.id, "settings put secure high_text_contrast_enabled \(enabled ? 1 : 0)"))
    }

    public func resetAccessibility(on device: Device) async throws {
        try await setTextSize(AccessibilityTextSize.defaultSize(for: .android), on: device)
        if AccessibilitySetting.boldText.unavailableReason(on: device) == nil {
            try await setBoldText(false, on: device)
        }
        if AccessibilitySetting.increasedContrast.unavailableReason(on: device) == nil {
            try await setIncreasedContrast(false, on: device)
        }
    }

    public func currentAccessibility(on device: Device) async throws -> AccessibilityState {
        let result = try await runner.runChecked(shell(
            device.id,
            "settings get system font_scale; settings get secure font_weight_adjustment; settings get secure high_text_contrast_enabled"))
        var state = AccessibilityState.parseAndroid(result.stdoutText)
        if AccessibilitySetting.boldText.unavailableReason(on: device) != nil { state.boldText = nil }
        return state
    }
}
