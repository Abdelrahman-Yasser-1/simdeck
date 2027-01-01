import Foundation

// Global keyboard shortcuts: the pure part (which keys, how they're stored, what clashes).
// The macOS app turns these into Carbon hot keys; nothing here touches Carbon, so it tests on Linux.

/// What a shortcut does.
public enum ShortcutsAction: String, Codable, CaseIterable, Sendable, Identifiable {
    case screenshot
    case recordToggle
    case lastDeepLink

    public var id: String { rawValue }

    /// Short name shown in the card.
    public var title: String {
        switch self {
        case .screenshot: return "Screenshot"
        case .recordToggle: return "Start or stop recording"
        case .lastDeepLink: return "Resend last link"
        }
    }

    /// The key used until the user picks another one.
    public var defaultKey: ShortcutsKey {
        switch self {
        case .screenshot: return ShortcutsKey("S")!
        case .recordToggle: return ShortcutsKey("R")!
        case .lastDeepLink: return ShortcutsKey("L")!
        }
    }

    /// The number Carbon hands back when this hot key is pressed (never 0).
    public var hotKeyID: UInt32 {
        switch self {
        case .screenshot: return 1
        case .recordToggle: return 2
        case .lastDeepLink: return 3
        }
    }

    public init?(hotKeyID: UInt32) {
        guard let action = Self.allCases.first(where: { $0.hotKeyID == hotKeyID }) else { return nil }
        self = action
    }
}

/// A letter or digit key, with its Carbon virtual key code (`kVK_ANSI_*`).
/// The codes name key positions on a US keyboard, so on other layouts the key
/// in that spot may show a different letter.
public struct ShortcutsKey: Hashable, Sendable, Codable, Identifiable {
    public let character: String
    public let keyCode: UInt32

    public var id: String { character }

    /// `kVK_ANSI_*` values from Carbon's Events.h, written out because Carbon isn't on Linux.
    static let codes: [String: UInt32] = [
        "A": 0x00, "S": 0x01, "D": 0x02, "F": 0x03, "H": 0x04, "G": 0x05, "Z": 0x06, "X": 0x07,
        "C": 0x08, "V": 0x09, "B": 0x0B, "Q": 0x0C, "W": 0x0D, "E": 0x0E, "R": 0x0F, "Y": 0x10,
        "T": 0x11, "1": 0x12, "2": 0x13, "3": 0x14, "4": 0x15, "6": 0x16, "5": 0x17, "9": 0x19,
        "7": 0x1A, "8": 0x1C, "0": 0x1D, "O": 0x1F, "U": 0x20, "I": 0x22, "P": 0x23, "L": 0x25,
        "J": 0x26, "K": 0x28, "N": 0x2D, "M": 0x2E,
    ]

    /// Every key the user can pick: A to Z, then 0 to 9.
    public static let all: [ShortcutsKey] = {
        let letters = "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map(String.init)
        let digits = "0123456789".map(String.init)
        return (letters + digits).compactMap { ShortcutsKey($0) }
    }()

    /// A key for one letter or digit (any case), or nil for anything else.
    public init?(_ character: String) {
        let upper = character.uppercased()
        guard let code = Self.codes[upper] else { return nil }
        self.character = upper
        self.keyCode = code
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        guard let key = ShortcutsKey(raw) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a letter or digit: \(raw)")
        }
        self = key
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(character)
    }
}

/// Modifier keys held with the shortcut's key.
public struct ShortcutsModifiers: OptionSet, Hashable, Sendable, Codable, Identifiable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }

    public static let control = ShortcutsModifiers(rawValue: 1 << 0)
    public static let option = ShortcutsModifiers(rawValue: 1 << 1)
    public static let shift = ShortcutsModifiers(rawValue: 1 << 2)
    public static let command = ShortcutsModifiers(rawValue: 1 << 3)

    /// The default: ⌃⌥⌘, which few apps use.
    public static let standard: ShortcutsModifiers = [.control, .option, .command]

    /// The combinations offered in the card. Each has at least two keys, so a shortcut
    /// never fires while typing or clashes with common app commands like ⌘S.
    public static let presets: [ShortcutsModifiers] = [
        standard,
        [.control, .option],
        [.option, .command],
        [.control, .command],
        [.shift, .command],
        [.control, .shift, .command],
        [.option, .shift, .command],
    ]

    public var id: UInt8 { rawValue }

    /// Symbols in Apple's menu order: ⌃ ⌥ ⇧ ⌘.
    public var symbols: String {
        var text = ""
        if contains(.control) { text += "⌃" }
        if contains(.option) { text += "⌥" }
        if contains(.shift) { text += "⇧" }
        if contains(.command) { text += "⌘" }
        return text
    }

    /// Carbon's modifier mask (`cmdKey` 1<<8, `shiftKey` 1<<9, `optionKey` 1<<11, `controlKey` 1<<12).
    public var carbonMask: UInt32 {
        var mask: UInt32 = 0
        if contains(.command) { mask |= 1 << 8 }
        if contains(.shift) { mask |= 1 << 9 }
        if contains(.option) { mask |= 1 << 11 }
        if contains(.control) { mask |= 1 << 12 }
        return mask
    }
}

/// One shortcut: which action, which keys, and whether it's on.
public struct ShortcutsBinding: Hashable, Sendable, Codable, Identifiable {
    public var action: ShortcutsAction
    public var key: ShortcutsKey
    public var modifiers: ShortcutsModifiers
    public var isEnabled: Bool

    public var id: ShortcutsAction { action }

    public init(action: ShortcutsAction, key: ShortcutsKey, modifiers: ShortcutsModifiers = .standard, isEnabled: Bool = true) {
        self.action = action
        self.key = key
        self.modifiers = modifiers
        self.isEnabled = isEnabled
    }

    /// The default shortcut for an action, such as ⌃⌥⌘S for a screenshot.
    public static func standard(for action: ShortcutsAction) -> ShortcutsBinding {
        ShortcutsBinding(action: action, key: action.defaultKey)
    }

    /// Such as "⌃⌥⌘S".
    public var displayString: String { modifiers.symbols + key.character }

    public var carbonKeyCode: UInt32 { key.keyCode }
    public var carbonModifiers: UInt32 { modifiers.carbonMask }

    /// True when both press the same keys.
    public func sameKeys(as other: ShortcutsBinding) -> Bool {
        key == other.key && modifiers == other.modifiers
    }
}

/// All three shortcuts, in `ShortcutsAction.allCases` order.
public struct ShortcutsConfiguration: Hashable, Sendable, Codable {
    public private(set) var bindings: [ShortcutsBinding]

    public static let standard = ShortcutsConfiguration(bindings: ShortcutsAction.allCases.map(ShortcutsBinding.standard))

    /// Keeps one binding per action, in the usual order. Missing actions get their default;
    /// modifiers that aren't one of the offered presets fall back to ⌃⌥⌘.
    public init(bindings: [ShortcutsBinding]) {
        self.bindings = ShortcutsAction.allCases.map { action in
            guard var binding = bindings.first(where: { $0.action == action }) else {
                return ShortcutsBinding.standard(for: action)
            }
            if !ShortcutsModifiers.presets.contains(binding.modifiers) {
                binding.modifiers = .standard
            }
            return binding
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // Decode each binding on its own, so one bad entry doesn't lose the others.
        var list = try container.nestedUnkeyedContainer(forKey: .bindings)
        var decoded: [ShortcutsBinding] = []
        while !list.isAtEnd {
            if let binding = try? list.decode(ShortcutsBinding.self) {
                decoded.append(binding)
            } else {
                _ = try? list.decode(ShortcutsSkippedEntry.self)
            }
        }
        self.init(bindings: decoded)
    }

    public func binding(for action: ShortcutsAction) -> ShortcutsBinding {
        bindings.first { $0.action == action } ?? .standard(for: action)
    }

    /// Replaces the binding for `binding.action`.
    public mutating func update(_ binding: ShortcutsBinding) {
        self = ShortcutsConfiguration(bindings: bindings.map { $0.action == binding.action ? binding : $0 })
    }

    /// For each turned-on shortcut that presses the same keys as an earlier turned-on one,
    /// the earlier action it clashes with. The earlier one keeps the keys.
    public func conflicts() -> [ShortcutsAction: ShortcutsAction] {
        var result: [ShortcutsAction: ShortcutsAction] = [:]
        let enabled = bindings.filter(\.isEnabled)
        for (index, binding) in enabled.enumerated() {
            if let earlier = enabled[..<index].first(where: { $0.sameKeys(as: binding) }) {
                result[binding.action] = earlier.action
            }
        }
        return result
    }

    /// The shortcuts to hand to Carbon: turned on and not clashing with an earlier one.
    public func bindingsToRegister() -> [ShortcutsBinding] {
        let clashing = conflicts()
        return bindings.filter { $0.isEnabled && clashing[$0.action] == nil }
    }

    // MARK: Storage

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }

    /// The saved shortcuts, or the defaults when nothing (or nothing readable) was saved.
    public static func decode(_ data: Data?) -> ShortcutsConfiguration {
        guard let data, let configuration = try? JSONDecoder().decode(ShortcutsConfiguration.self, from: data) else {
            return .standard
        }
        return configuration
    }
}

/// Lets the decoder step over an entry it couldn't read.
private struct ShortcutsSkippedEntry: Decodable {
    init(from decoder: any Decoder) throws {}
}

/// Where a shortcut stands, as shown in the card.
public enum ShortcutsStatus: Hashable, Sendable {
    case off
    case registered
    /// Another app already owns these keys.
    case taken
    /// Same keys as an earlier shortcut in SimDeck.
    case sameAs(ShortcutsAction)
    /// Carbon refused for another reason.
    case failed(Int32)

    /// Carbon's `eventHotKeyExistsErr`.
    public static let hotKeyExistsError: Int32 = -9878

    /// The status for what `RegisterEventHotKey` returned.
    public static func fromRegistration(_ status: Int32) -> ShortcutsStatus {
        switch status {
        case 0: return .registered
        case hotKeyExistsError: return .taken
        default: return .failed(status)
        }
    }

    public var isProblem: Bool {
        switch self {
        case .off, .registered: return false
        case .taken, .sameAs, .failed: return true
        }
    }

    /// Plain words for the card, given the shortcut's keys such as "⌃⌥⌘S".
    public func message(keys: String) -> String {
        switch self {
        case .off: return "Off"
        case .registered: return "Ready: press \(keys) in any app"
        case .taken: return "Another app already uses \(keys). Pick another key."
        case .sameAs(let other): return "Same keys as \(other.title). Pick another key."
        case .failed(let code): return "macOS didn't accept \(keys) (error \(code)). Pick another key."
        }
    }
}

/// Carbon details that are plain numbers.
public enum ShortcutsCarbon {
    /// The signature SimDeck puts on its hot keys.
    public static let signature = "SDck"

    /// `kEventHotKeyExclusive` (1 << 0): registration fails with `eventHotKeyExistsErr`
    /// when another process already owns the combination, instead of both getting it.
    public static let exclusiveOption: UInt32 = 1 << 0

    /// A four-character code such as "SDck" as an `OSType`. Nil unless exactly four ASCII characters.
    public static func fourCharCode(_ text: String) -> UInt32? {
        let scalars = Array(text.unicodeScalars)
        guard scalars.count == 4, scalars.allSatisfy(\.isASCII) else { return nil }
        return scalars.reduce(0) { ($0 << 8) | $1.value }
    }
}

/// UserDefaults keys shared by the shortcuts manager and the views.
public enum ShortcutsDefaultsKey {
    public static let configuration = "shortcutsConfiguration"
    /// The last link the Deep links card sent.
    public static let lastDeepLink = "shortcutsLastDeepLink"
}

public enum ShortcutsLastLink {
    /// The saved link, checked like a typed one. Throws in plain words when none was sent yet.
    public static func validated(_ stored: String?) throws -> String {
        let text = (stored ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            throw CommandError.invalidInput("No link sent yet. Open one in the Deep links card first.")
        }
        return try DeepLinkURL.validate(text)
    }
}
