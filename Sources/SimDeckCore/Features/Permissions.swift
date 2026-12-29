import Foundation

/// A privacy permission an app can ask for.
public enum PermissionKind: String, CaseIterable, Sendable, Identifiable, Codable {
    case location
    case locationAlways
    case photos
    case photosAdd
    case contacts
    case calendar
    case reminders
    case microphone
    case camera
    case motion
    case mediaLibrary
    case notifications
    case siri

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .location: return "Location"
        case .locationAlways: return "Location (always)"
        case .photos: return "Photos"
        case .photosAdd: return "Photos (add only)"
        case .contacts: return "Contacts"
        case .calendar: return "Calendar"
        case .reminders: return "Reminders"
        case .microphone: return "Microphone"
        case .camera: return "Camera"
        case .motion: return "Motion & fitness"
        case .mediaLibrary: return "Media library"
        case .notifications: return "Notifications"
        case .siri: return "Siri"
        }
    }

    /// The `simctl privacy` service name, or nil when simctl has no switch for it.
    public var iosService: String? {
        switch self {
        case .location: return "location"
        case .locationAlways: return "location-always"
        case .photos: return "photos"
        case .photosAdd: return "photos-add"
        case .contacts: return "contacts"
        case .calendar: return "calendar"
        case .reminders: return "reminders"
        case .microphone: return "microphone"
        case .motion: return "motion"
        case .mediaLibrary: return "media-library"
        case .siri: return "siri"
        case .camera, .notifications: return nil
        }
    }

    /// The lowest Android API level that has this permission, or nil when Android has no match.
    public var minimumAndroidAPI: Int? {
        switch self {
        case .location, .photos, .contacts, .calendar, .microphone, .camera:
            return PermissionsMapping.runtimePermissionsAPI
        case .locationAlways, .motion:
            return 29
        case .notifications:
            return 33
        case .photosAdd, .reminders, .mediaLibrary, .siri:
            return nil
        }
    }

    /// The Android runtime permissions (full names) for this kind on an API level,
    /// or nil when Android has no match or the level is too old.
    public func androidPermissions(apiLevel: Int) -> [String]? {
        guard let minimum = minimumAndroidAPI, apiLevel >= minimum else { return nil }
        let names: [String]
        switch self {
        case .location: names = ["ACCESS_FINE_LOCATION", "ACCESS_COARSE_LOCATION"]
        case .locationAlways: names = ["ACCESS_BACKGROUND_LOCATION"]
        case .photos: names = apiLevel >= 33 ? ["READ_MEDIA_IMAGES"] : ["READ_EXTERNAL_STORAGE"]
        case .contacts: names = ["READ_CONTACTS", "WRITE_CONTACTS"]
        case .calendar: names = ["READ_CALENDAR", "WRITE_CALENDAR"]
        case .microphone: names = ["RECORD_AUDIO"]
        case .camera: names = ["CAMERA"]
        case .motion: names = ["ACTIVITY_RECOGNITION"]
        case .notifications: names = ["POST_NOTIFICATIONS"]
        case .photosAdd, .reminders, .mediaLibrary, .siri: return nil
        }
        return names.map { "android.permission.\($0)" }
    }
}

/// What to do with a permission.
public enum PermissionAction: String, CaseIterable, Sendable {
    /// Allow it without the app asking.
    case grant
    /// Take it away.
    case revoke
    /// Forget the choice, so the app asks again next time.
    case reset

    public var displayName: String {
        switch self {
        case .grant: return "Grant"
        case .revoke: return "Revoke"
        case .reset: return "Reset"
        }
    }
}

/// Whether a permission can be set on a device, and why not.
public enum PermissionSupport: Sendable, Equatable {
    case supported
    /// The reason, as a short sentence that doesn't name the permission.
    case unsupported(String)

    public var isSupported: Bool { self == .supported }

    public var reason: String? {
        if case .unsupported(let reason) = self { return reason }
        return nil
    }
}

/// Turns a permission kind into each platform's names and checks what a device can do.
public enum PermissionsMapping {
    /// Android 6.0, the first version with runtime permissions.
    public static let runtimePermissionsAPI = 23
    /// Android 11, where `pm clear-permission-flags` is documented.
    public static let clearFlagsAPI = 30

    /// Whether `kind` can be set on a device. An unknown Android API level counts as supported;
    /// the level is read from the emulator when the action runs.
    public static func support(for kind: PermissionKind, platform: DevicePlatform, apiLevel: Int?) -> PermissionSupport {
        switch platform {
        case .ios:
            if kind.iosService == nil {
                return .unsupported("iOS simulators have no simctl switch.")
            }
            return .supported
        case .android:
            guard let minimum = kind.minimumAndroidAPI else {
                return .unsupported("iOS only; Android has no matching permission.")
            }
            if let apiLevel, apiLevel < minimum {
                return .unsupported("Needs \(androidVersionName(forAPI: minimum)) or newer.")
            }
            return .supported
        }
    }

    public static func support(for kind: PermissionKind, on device: Device) -> PermissionSupport {
        support(for: kind, platform: device.platform, apiLevel: device.apiLevel)
    }

    /// "Android 13 (API 33)" for the levels this feature uses, "API n" otherwise.
    public static func androidVersionName(forAPI level: Int) -> String {
        let versions = [23: "6.0", 29: "10", 30: "11", 33: "13"]
        if let version = versions[level] { return "Android \(version) (API \(level))" }
        return "API \(level)"
    }

    /// The `adb shell` line for an action, such as
    /// `pm grant 'com.example.app' android.permission.CAMERA`.
    public static func androidLine(_ action: PermissionAction, package: String, permissions: [String], apiLevel: Int) -> String {
        let pkg = AndroidShell.quote(package)
        let steps: [String] = permissions.flatMap { permission -> [String] in
            switch action {
            case .grant:
                return ["pm grant \(pkg) \(permission)"]
            case .revoke:
                return ["pm revoke \(pkg) \(permission)"]
            case .reset:
                var steps = ["pm revoke \(pkg) \(permission)"]
                if apiLevel >= clearFlagsAPI {
                    steps.append("pm clear-permission-flags \(pkg) \(permission) user-set user-fixed")
                }
                return steps
            }
        }
        return steps.joined(separator: " && ")
    }

    /// Rewrites the package manager's Java errors in plain words.
    static func plainAndroidError(_ message: String, kind: PermissionKind, package: String) -> String? {
        if message.contains("Unknown package") {
            return "\(package) isn't installed on this emulator."
        }
        if message.contains("has not requested permission") {
            return "The app doesn't list \(kind.displayName) in its AndroidManifest.xml, so Android won't change it."
        }
        if message.contains("not a changeable permission type") {
            return "Android doesn't let \(kind.displayName) be changed for this app."
        }
        return nil
    }
}

/// Grants, revokes or resets an app's privacy permissions.
public protocol PermissionsCapable: DeviceController {
    /// Whether `kind` can be set on `device`, with a reason when it can't.
    func permissionSupport(_ kind: PermissionKind, on device: Device) -> PermissionSupport
    /// `app` is the iOS bundle ID or Android package name.
    func setPermission(_ kind: PermissionKind, _ action: PermissionAction, app: String, on device: Device) async throws
}

extension PermissionsCapable {
    public func permissionSupport(_ kind: PermissionKind, on device: Device) -> PermissionSupport {
        PermissionsMapping.support(for: kind, on: device)
    }

    func requireSupported(_ kind: PermissionKind, platform: DevicePlatform, apiLevel: Int?) throws {
        if let reason = PermissionsMapping.support(for: kind, platform: platform, apiLevel: apiLevel).reason {
            throw CommandError.unsupported("\(kind.displayName) can't be set here. \(reason)")
        }
    }
}

extension IOSSimulatorController: PermissionsCapable {
    public func setPermission(_ kind: PermissionKind, _ action: PermissionAction, app: String, on device: Device) async throws {
        let bundleID = try TargetApp(iosBundleID: app).requireIdentifier(for: .ios)
        try requireSupported(kind, platform: .ios, apiLevel: nil)
        guard let service = kind.iosService else { return }
        try await runner.runChecked(simctl(["privacy", device.id, action.rawValue, service, bundleID]))
    }
}

extension AndroidEmulatorController: PermissionsCapable {
    public func setPermission(_ kind: PermissionKind, _ action: PermissionAction, app: String, on device: Device) async throws {
        let package = try TargetApp(androidPackage: app).requireIdentifier(for: .android)
        try requireSupported(kind, platform: .android, apiLevel: device.apiLevel)
        let apiLevel: Int
        if let known = device.apiLevel {
            apiLevel = known
        } else {
            apiLevel = try await readAPILevel(device.id)
            try requireSupported(kind, platform: .android, apiLevel: apiLevel)
        }
        guard let permissions = kind.androidPermissions(apiLevel: apiLevel) else { return }
        let line = PermissionsMapping.androidLine(action, package: package, permissions: permissions, apiLevel: apiLevel)
        do {
            try await runner.runChecked(shell(device.id, line))
        } catch CommandError.failed(let command, let exitCode, let message) {
            if let plain = PermissionsMapping.plainAndroidError(message, kind: kind, package: package) {
                throw CommandError.failed(command: command, exitCode: exitCode, message: plain)
            }
            throw CommandError.failed(command: command, exitCode: exitCode, message: message)
        }
    }

    private func readAPILevel(_ serial: String) async throws -> Int {
        let result = try await runner.runChecked(shell(serial, "getprop ro.build.version.sdk"))
        guard let level = Int(result.stdoutText.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw CommandError.invalidOutput("Couldn't read this emulator's Android version.")
        }
        return level
    }
}
