import Foundation
import SimDeckCore

// Each action resolves the device, casts its controller to a feature's capability protocol from
// SimDeckCore and calls it. Validation and the real simctl/adb commands live in SimDeckCore.

// MARK: - Devices

public struct CLIDevicesAction: CLIAction, Equatable {
    public init() {}

    public func run(_ context: CLIContext) async throws -> CLIOutput {
        let (scan, controllers, missing) = try await context.scan()
        if controllers.isEmpty {
            throw CLIError.failure(missing.joined(separator: "\n"))
        }
        if scan.devices.isEmpty, scan.problems.count == controllers.count {
            throw CLIError.failure(CLIDeviceResolver.noDevicesMessage(scan: scan, notes: missing))
        }
        let text = scan.devices
            .map { [$0.id, $0.platform.rawValue, $0.osVersion, $0.name].joined(separator: "\t") }
            .joined(separator: "\n")
        var notes = DevicePlatform.allCases.compactMap { platform in
            scan.problems[platform].map { "\(platform.displayName): \($0)" }
        }
        notes += missing
        var problems: [String: CLIJSON] = [:]
        for (platform, problem) in scan.problems { problems[platform.rawValue] = .string(problem) }
        let json = CLIJSON.object([
            "devices": .array(scan.devices.map(Self.json)),
            "problems": .object(problems),
        ])
        return CLIOutput(text: text, json: json, notes: notes)
    }

    static func json(_ device: Device) -> CLIJSON {
        .object([
            "id": .string(device.id),
            "name": .string(device.name),
            "platform": .string(device.platform.rawValue),
            "osVersion": .string(device.osVersion),
            "apiLevel": device.apiLevel.map { .int(Int64($0)) } ?? .null,
        ])
    }
}

// MARK: - Screenshot

public struct CLIScreenshotAction: CLIAction, Equatable {
    public var path: String?
    public init(path: String?) { self.path = path }

    public func run(_ context: CLIContext) async throws -> CLIOutput {
        let (device, controller) = try await context.resolve((any ScreenshotCapable).self) {
            "\($0.name) can't take screenshots."
        }
        let url = try destination(for: device, in: context.environment)
        try await controller.takeScreenshot(on: device, to: url)
        return CLIOutput(
            text: url.path,
            json: .object(["device": .string(device.id), "path": .string(url.path)]),
            deviceID: device.id)
    }

    /// The path given (relative to the current folder), a new file in a folder that was given,
    /// or a new file in the current folder.
    func destination(for device: Device, in environment: CLIEnvironment) throws -> URL {
        let fileName = ScreenshotNaming.fileName(
            deviceName: device.name, date: environment.now(), timeZone: environment.timeZone)
        guard let path else {
            return ScreenshotNaming.uniqueURL(in: environment.currentDirectory, fileName: fileName)
        }
        let url = (path.hasPrefix("/")
            ? URL(fileURLWithPath: path)
            : environment.currentDirectory.appendingPathComponent(path)).standardizedFileURL
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue {
            return ScreenshotNaming.uniqueURL(in: url, fileName: fileName)
        }
        let folder = url.deletingLastPathComponent()
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw CLIError.failure("The folder \(folder.path) doesn't exist.")
        }
        return url
    }
}

// MARK: - Deep links

public struct CLIOpenAction: CLIAction, Equatable {
    public var url: String
    public var package: String?
    public init(url: String, package: String?) {
        self.url = url
        self.package = package
    }

    public func run(_ context: CLIContext) async throws -> CLIOutput {
        let (device, controller) = try await context.resolve((any DeepLinkCapable).self) {
            "\($0.name) can't open links."
        }
        var notes: [String] = []
        if device.platform == .ios, package != nil {
            notes.append("Note: --package only applies to Android. iOS opens the link in whichever app handles it.")
        }
        try await controller.openDeepLink(url, on: device, package: device.platform == .android ? package : nil)
        return CLIOutput(text: "Opened \(url) on \(device.name).", notes: notes, deviceID: device.id)
    }
}

// MARK: - Location

public struct CLILocationSetAction: CLIAction, Equatable {
    public var latitude: Double
    public var longitude: Double
    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    public func run(_ context: CLIContext) async throws -> CLIOutput {
        let (device, controller) = try await context.resolve((any LocationCapable).self) {
            "\($0.name) can't change its location."
        }
        try await controller.setLocation(latitude: latitude, longitude: longitude, on: device)
        let shown = "\(LocationFeature.format(latitude)), \(LocationFeature.format(longitude))"
        return CLIOutput(text: "Set the location of \(device.name) to \(shown).", deviceID: device.id)
    }
}

public struct CLILocationClearAction: CLIAction, Equatable {
    public init() {}

    public func run(_ context: CLIContext) async throws -> CLIOutput {
        let (device, controller) = try await context.resolve((any LocationCapable).self) {
            "\($0.name) can't change its location."
        }
        if let reason = LocationFeature.clearUnavailableReason(on: device) {
            throw CommandError.unsupported(reason)
        }
        try await controller.clearLocation(on: device)
        return CLIOutput(text: "\(device.name) uses its real location again.", deviceID: device.id)
    }
}

// MARK: - Appearance

public struct CLIAppearanceSetAction: CLIAction, Equatable {
    public var appearance: Appearance
    public init(appearance: Appearance) { self.appearance = appearance }

    public func run(_ context: CLIContext) async throws -> CLIOutput {
        let (device, controller) = try await context.resolve((any AppearanceCapable).self) {
            "\($0.name) can't switch dark mode."
        }
        if let reason = Appearance.unavailableReason(on: device) { throw CommandError.unsupported(reason) }
        try await controller.setAppearance(appearance, on: device)
        return CLIOutput(text: "\(device.name) is now in \(appearance.rawValue) mode.", deviceID: device.id)
    }
}

public struct CLIAppearanceGetAction: CLIAction, Equatable {
    public init() {}

    public func run(_ context: CLIContext) async throws -> CLIOutput {
        let (device, controller) = try await context.resolve((any AppearanceCapable).self) {
            "\($0.name) can't switch dark mode."
        }
        if let reason = Appearance.unavailableReason(on: device) { throw CommandError.unsupported(reason) }
        let current = try await controller.currentAppearance(on: device)
        return CLIOutput(
            text: current?.rawValue ?? "unknown",
            json: .object(["device": .string(device.id), "appearance": CLIJSON.optional(current?.rawValue)]),
            deviceID: device.id)
    }
}

// MARK: - App data

/// Checks the id against the device's platform rules (bundle ID or package name).
func cliValidatedApp(_ app: String, for device: Device) throws -> String {
    try TargetApp(iosBundleID: app, androidPackage: app).requireIdentifier(for: device.platform)
}

public struct CLICacheClearAction: CLIAction, Equatable {
    public var app: String
    public init(app: String) { self.app = app }

    public func run(_ context: CLIContext) async throws -> CLIOutput {
        let (device, controller) = try await context.resolve((any AppDataCapable).self) {
            "\($0.name) can't clear app caches."
        }
        let app = try cliValidatedApp(app, for: device)
        let report = try await controller.clearAppCache(app: app, on: device)
        var text = "Cleared the cache of \(report.app) on \(device.name)"
        text += report.clearedAreas.isEmpty ? "." : ": \(report.clearedAreas.joined(separator: ", "))."
        if let bytes = report.bytesFreed {
            text += " Freed \(bytes) bytes"
            text += report.itemsRemoved.map { " in \($0) items." } ?? "."
        }
        let json = CLIJSON.object([
            "device": .string(device.id),
            "app": .string(report.app),
            "clearedAreas": .array(report.clearedAreas.map(CLIJSON.string)),
            "bytesFreed": report.bytesFreed.map(CLIJSON.int) ?? .null,
            "itemsRemoved": report.itemsRemoved.map { .int(Int64($0)) } ?? .null,
        ])
        return CLIOutput(text: text, json: json, deviceID: device.id)
    }
}

public struct CLIDataDeleteAction: CLIAction, Equatable {
    public var app: String
    public init(app: String) { self.app = app }

    public func run(_ context: CLIContext) async throws -> CLIOutput {
        let (device, controller) = try await context.resolve((any AppDataCapable).self) {
            "\($0.name) can't delete app data."
        }
        let app = try cliValidatedApp(app, for: device)
        try await controller.deleteAllAppData(app: app, on: device)
        return CLIOutput(text: "Deleted all data of \(app) on \(device.name).", deviceID: device.id)
    }
}

// MARK: - SMS and clipboard

public struct CLISMSAction: CLIAction, Equatable {
    public var number: String
    public var text: String
    public init(number: String, text: String) {
        self.number = number
        self.text = text
    }

    public func run(_ context: CLIContext) async throws -> CLIOutput {
        let (device, controller) = try await context.resolve((any SMSCapable).self) { _ in
            SMSMessage.iosUnsupportedReason
        }
        guard device.platform == .android else {
            throw CommandError.unsupported(
                SMSMessage.iosUnsupportedReason
                    + " To get a one-time code into an app, copy it with: simdeckctl clipboard <code>")
        }
        try await controller.sendIncomingSMS(from: number, text: text, on: device)
        return CLIOutput(text: "Sent an SMS from \(number) to \(device.name).", deviceID: device.id)
    }
}

public struct CLIClipboardAction: CLIAction, Equatable {
    public var text: String
    public init(text: String) { self.text = text }

    public func run(_ context: CLIContext) async throws -> CLIOutput {
        let (device, controller) = try await context.resolve((any ClipboardCapable).self) { device in
            "SimDeck can only copy text to an iOS simulator's clipboard, not to \(device.name). "
                + "On Android, send the code as an SMS: simdeckctl sms <number> <text>"
        }
        try await controller.copyToDeviceClipboard(text, on: device)
        return CLIOutput(text: "Copied the text to the clipboard of \(device.name).", deviceID: device.id)
    }
}

// MARK: - Network and battery

public struct CLINetworkAction: CLIAction, Equatable {
    public var profile: NetworkProfile
    public init(profile: NetworkProfile) { self.profile = profile }

    public func run(_ context: CLIContext) async throws -> CLIOutput {
        let (device, controller) = try await context.resolve((any NetworkCapable).self) { _ in
            NetworkSupport.iosUnsupportedReason
        }
        try await controller.applyNetworkProfile(profile, on: device)
        return CLIOutput(text: "The network of \(device.name) is now \(profile.displayName).", deviceID: device.id)
    }
}

public struct CLINetworkListAction: CLIAction, Equatable {
    public init() {}

    public func run(_ context: CLIContext) async throws -> CLIOutput {
        let text = NetworkProfile.allCases
            .map { [$0.rawValue, $0.displayName, $0.detail].joined(separator: "\t") }
            .joined(separator: "\n")
        let json = CLIJSON.object([
            "profiles": .array(NetworkProfile.allCases.map {
                .object(["name": .string($0.rawValue), "title": .string($0.displayName), "detail": .string($0.detail)])
            }),
        ])
        return CLIOutput(text: text, json: json)
    }
}

public struct CLIBatteryAction: CLIAction, Equatable {
    public var level: Int
    /// true: plug the charger in, false: unplug it, nil: leave it.
    public var charging: Bool?
    public init(level: Int, charging: Bool?) {
        self.level = level
        self.charging = charging
    }

    public func run(_ context: CLIContext) async throws -> CLIOutput {
        let (device, controller) = try await context.resolve((any BatteryCapable).self) { _ in
            BatteryConsole.iosUnsupportedReason
        }
        try await controller.setBatteryLevel(level, on: device)
        if let charging {
            try await controller.setBatteryCharger(pluggedIn: charging, on: device)
        }
        let charger = charging.map { $0 ? ", charging" : ", unplugged" } ?? ""
        return CLIOutput(text: "Set the battery of \(device.name) to \(level)%\(charger).", deviceID: device.id)
    }
}

// MARK: - App info

public struct CLIAppInfoAction: CLIAction, Equatable {
    public var app: String
    public init(app: String) { self.app = app }

    public func run(_ context: CLIContext) async throws -> CLIOutput {
        let (device, controller) = try await context.resolve((any AppInfoCapable).self) {
            "\($0.name) can't show app details."
        }
        let app = try cliValidatedApp(app, for: device)
        let details = try await controller.appInfo(app: app, on: device)
        let rows = Self.rows(details)
        var lines = rows.compactMap { key, value in value.map { "\(key): \($0)" } }
        for (group, folder) in details.groupContainers.sorted(by: { $0.key < $1.key }) {
            lines.append("group: \(group) \(folder)")
        }
        var object: [String: CLIJSON] = ["device": .string(device.id), "platform": .string(details.platform.rawValue)]
        for (key, value) in rows { object[key] = CLIJSON.optional(value) }
        object["debuggable"] = details.isDebuggable.map(CLIJSON.bool) ?? .null
        object["groupContainers"] = .object(details.groupContainers.mapValues(CLIJSON.string))
        return CLIOutput(text: lines.joined(separator: "\n"), json: .object(object), deviceID: device.id)
    }

    /// Fixed order, so scripts can rely on it.
    static func rows(_ details: AppInfoDetails) -> [(String, String?)] {
        [
            ("app", details.app),
            ("name", details.name),
            ("version", details.version),
            ("build", details.build),
            ("minimumOS", details.minimumOS),
            ("targetSDK", details.targetSDK),
            ("dataFolder", details.dataFolder),
            ("appLocation", details.appLocation),
            ("installedAt", details.installedAt),
            ("updatedAt", details.updatedAt),
            ("debuggable", details.isDebuggable.map { $0 ? "yes" : "no" }),
        ]
    }
}

// MARK: - Snapshots

func cliSnapshots(_ context: CLIContext) async throws -> (Device, any SnapshotsCapable) {
    try await context.resolve((any SnapshotsCapable).self) { _ in SnapshotsSupport.iosUnavailableReason }
}

public struct CLISnapshotListAction: CLIAction, Equatable {
    public init() {}

    public func run(_ context: CLIContext) async throws -> CLIOutput {
        let (device, controller) = try await cliSnapshots(context)
        let entries = try await controller.listSnapshots(on: device)
        let text = entries.map { [$0.name, $0.size ?? "-", $0.date ?? "-"].joined(separator: "\t") }
            .joined(separator: "\n")
        let json = CLIJSON.object([
            "device": .string(device.id),
            "snapshots": .array(entries.map {
                .object([
                    "name": .string($0.name),
                    "size": CLIJSON.optional($0.size),
                    "date": CLIJSON.optional($0.date),
                    "quickBoot": .bool($0.isQuickBoot),
                ])
            }),
        ])
        return CLIOutput(text: text, json: json, deviceID: device.id)
    }
}

public struct CLISnapshotSaveAction: CLIAction, Equatable {
    /// nil picks a name from the date and time.
    public var name: String?
    public init(name: String?) { self.name = name }

    public func run(_ context: CLIContext) async throws -> CLIOutput {
        let (device, controller) = try await cliSnapshots(context)
        let chosen = name ?? SnapshotsSupport.defaultName(for: context.environment.now(), timeZone: context.environment.timeZone)
        try await controller.saveSnapshot(named: chosen, on: device)
        return CLIOutput(
            text: "Saved the snapshot \"\(chosen)\" on \(device.name).",
            json: .object(["device": .string(device.id), "name": .string(chosen)]),
            deviceID: device.id)
    }
}

public struct CLISnapshotLoadAction: CLIAction, Equatable {
    public var name: String
    public init(name: String) { self.name = name }

    public func run(_ context: CLIContext) async throws -> CLIOutput {
        let (device, controller) = try await cliSnapshots(context)
        try await controller.loadSnapshot(named: name, on: device)
        return CLIOutput(text: "Loaded the snapshot \"\(name)\" on \(device.name).", deviceID: device.id)
    }
}

public struct CLISnapshotDeleteAction: CLIAction, Equatable {
    public var name: String
    public var allowQuickBoot: Bool
    public init(name: String, allowQuickBoot: Bool) {
        self.name = name
        self.allowQuickBoot = allowQuickBoot
    }

    public func run(_ context: CLIContext) async throws -> CLIOutput {
        let (device, controller) = try await cliSnapshots(context)
        try await controller.deleteSnapshot(named: name, on: device, allowQuickBoot: allowQuickBoot)
        return CLIOutput(text: "Deleted the snapshot \"\(name)\" on \(device.name).", deviceID: device.id)
    }
}

// MARK: - Shake

public struct CLIShakeAction: CLIAction, Equatable {
    /// true: open React Native's dev menu (Android presses Menu, iOS shakes).
    public var devMenu: Bool
    public init(devMenu: Bool) { self.devMenu = devMenu }

    public func run(_ context: CLIContext) async throws -> CLIOutput {
        let (device, controller) = try await context.resolve((any ShakeCapable).self) {
            "\($0.name) can't be shaken."
        }
        let message = devMenu ? try await controller.openDevMenu(device) : try await controller.shake(device)
        return CLIOutput(text: message.hasSuffix(".") ? message : message + ".", deviceID: device.id)
    }
}

// MARK: - Fingerprint and Face ID

public struct CLIBiometricsAction: CLIAction, Equatable {
    public enum Step: Equatable, Sendable {
        /// iOS: a matching (true) or wrong (false) face or finger; nil kind means guess from the model.
        case match(Bool, BiometricKind?)
        /// iOS: turn enrollment on or off.
        case enroll(Bool)
        /// Android: tap the sensor with finger 1–10.
        case touch(Int)
    }

    public var step: Step
    public init(step: Step) { self.step = step }

    public func run(_ context: CLIContext) async throws -> CLIOutput {
        let (device, controller) = try await context.resolve((any BiometricsCapable).self) {
            "\($0.name) has no fingerprint or Face ID to fake."
        }
        let text: String
        switch step {
        case .match(let matching, let picked):
            let kind = picked ?? BiometricKind.guess(forDeviceName: device.name)
            try await controller.sendBiometricMatch(matching, kind: kind, on: device)
            let thing = kind == .faceID ? "face" : "finger"
            text = "Sent a \(matching ? "matching" : "wrong") \(thing) (\(kind.displayName)) to \(device.name)."
        case .enroll(let enrolled):
            try await controller.setBiometricEnrollment(enrolled, on: device)
            text = enrolled ? "Turned on Face ID / Touch ID enrollment on \(device.name)."
                : "Turned off Face ID / Touch ID enrollment on \(device.name)."
        case .touch(let finger):
            try await controller.touchFingerprint(finger: finger, on: device)
            text = "Touched the fingerprint sensor of \(device.name) with finger \(finger)."
        }
        return CLIOutput(text: text, deviceID: device.id)
    }
}

// MARK: - Hardware buttons

public struct CLIButtonAction: CLIAction, Equatable {
    public var button: HardwareButton
    public init(button: HardwareButton) { self.button = button }

    public func run(_ context: CLIContext) async throws -> CLIOutput {
        let (device, controller) = try await context.resolve((any HardwareButtonsCapable).self) {
            "\($0.name)'s buttons can't be pressed from here."
        }
        try await controller.pressHardwareButton(button, on: device)
        return CLIOutput(text: "Pressed \(button.displayName) on \(device.name).", deviceID: device.id)
    }
}
