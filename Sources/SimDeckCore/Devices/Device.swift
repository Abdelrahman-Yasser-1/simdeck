import Foundation

public enum DevicePlatform: String, Codable, Sendable, CaseIterable, Hashable {
    case ios
    case android

    public var displayName: String {
        switch self {
        case .ios: return "iOS"
        case .android: return "Android"
        }
    }
}

/// A booted iOS simulator or a running Android emulator.
public struct Device: Identifiable, Hashable, Sendable, Codable {
    /// The simulator UDID or the emulator serial (such as `emulator-5554`).
    public var id: String
    public var name: String
    /// Readable OS version, such as "iOS 18.2" or "Android 14".
    public var osVersion: String
    public var platform: DevicePlatform
    /// Android API level, when known. Some features need a minimum level.
    public var apiLevel: Int?

    public init(id: String, name: String, osVersion: String, platform: DevicePlatform, apiLevel: Int? = nil) {
        self.id = id
        self.name = name
        self.osVersion = osVersion
        self.platform = platform
        self.apiLevel = apiLevel
    }
}

/// The app that app-specific actions (deep links, permissions, app data) act on.
public struct TargetApp: Sendable, Equatable, Codable {
    public var iosBundleID: String
    public var androidPackage: String

    public init(iosBundleID: String = "", androidPackage: String = "") {
        self.iosBundleID = iosBundleID
        self.androidPackage = androidPackage
    }

    /// The trimmed identifier for a platform, or nil when it's empty.
    public func identifier(for platform: DevicePlatform) -> String? {
        let raw = platform == .ios ? iosBundleID : androidPackage
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// The identifier for a platform, validated, or a plain-words error.
    public func requireIdentifier(for platform: DevicePlatform) throws -> String {
        guard let id = identifier(for: platform) else {
            let what = platform == .ios ? "bundle ID" : "package name"
            throw CommandError.invalidInput("Enter the app's \(platform.displayName) \(what) first.")
        }
        let valid = platform == .ios ? AppIdentifier.isValidBundleID(id) : AppIdentifier.isValidPackageName(id)
        guard valid else {
            throw CommandError.invalidInput("\"\(id)\" doesn't look like a valid \(platform.displayName) app identifier.")
        }
        return id
    }
}
