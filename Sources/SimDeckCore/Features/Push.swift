import Foundation

/// Sends a test push notification to an app, as if it came from Apple's push service.
public protocol PushCapable: Sendable {
    /// Delivers `payload` (an APNs JSON object with an `aps` section) to the app
    /// with `bundleID` on `device`.
    func sendPush(payload: Data, bundleID: String, on device: Device) async throws
}

// MARK: - iOS

extension IOSSimulatorController: PushCapable {
    /// Runs `xcrun simctl push <udid> <bundle-id> -`; the `-` tells simctl to read
    /// the JSON from standard input, so nothing is written to disk.
    public func sendPush(payload: Data, bundleID: String, on device: Device) async throws {
        guard device.platform == .ios else {
            throw CommandError.unsupported(PushSupport.unavailableReason(for: device.platform)
                ?? "This device can't receive test notifications.")
        }
        let bundle = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !bundle.isEmpty else {
            throw CommandError.invalidInput("Enter the app's iOS bundle ID first.")
        }
        guard AppIdentifier.isValidBundleID(bundle) else {
            throw CommandError.invalidInput("\"\(bundle)\" doesn't look like a valid iOS bundle ID.")
        }
        let checked = try PushPayload.validate(String(decoding: payload, as: UTF8.self))
        do {
            try await runner.runChecked(pushCommand(udid: device.id, bundleID: bundle, payload: checked))
        } catch CommandError.failed(let command, let exitCode, let message) {
            let detail = message.isEmpty ? "" : " \(message)"
            throw CommandError.failed(
                command: command, exitCode: exitCode,
                message: "Couldn't send the notification.\(detail)")
        }
    }

    /// The exact command `sendPush` runs.
    public func pushCommand(udid: String, bundleID: String, payload: Data) -> Command {
        var command = simctl(["push", udid, bundleID, "-"])
        command.input = payload
        return command
    }
}

// Android: there is no local command that delivers a real Firebase (FCM) message,
// so `AndroidEmulatorController` deliberately does not conform to `PushCapable`.

public enum PushSupport {
    /// Why a platform can't receive test notifications from SimDeck, or nil when it can.
    public static func unavailableReason(for platform: DevicePlatform) -> String? {
        switch platform {
        case .ios:
            return nil
        case .android:
            return "Android emulators can't get a test push from here. A real push goes through "
                + "Firebase (FCM), which needs your project's server credentials, or a debug-only "
                + "receiver built into the app."
        }
    }
}

// MARK: - Validation

public enum PushPayload {
    /// Apple's size limit for a regular notification payload.
    public static let maxBytes = 4096

    /// Checks the JSON and returns the bytes to send, or a plain-words error.
    /// The payload must be a JSON object with an `aps` object, at most 4096 bytes in UTF-8.
    /// Curly quotes that macOS's smart quotes put in place of `"` are turned back into
    /// straight quotes when that's the only thing keeping the text from being JSON.
    public static func validate(_ text: String) throws -> Data {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw CommandError.invalidInput("Enter the notification's JSON first.")
        }
        var data = Data(trimmed.utf8)
        var object = try? JSONSerialization.jsonObject(with: data)
        if object == nil, trimmed.contains("\u{201C}") || trimmed.contains("\u{201D}") {
            let straightened = straightenDoubleQuotes(trimmed)
            let straightData = Data(straightened.utf8)
            if let parsed = try? JSONSerialization.jsonObject(with: straightData) {
                object = parsed
                data = straightData
            }
        }
        guard let object else {
            throw CommandError.invalidInput(
                "This isn't valid JSON. Check for a missing quote, comma or brace.")
        }
        guard let root = object as? [String: Any] else {
            if object is [Any] {
                throw CommandError.invalidInput("The payload must be one JSON object in { }, not a list in [ ].")
            }
            throw CommandError.invalidInput("The payload must be one JSON object in { }.")
        }
        guard let aps = root["aps"] else {
            throw CommandError.invalidInput(
                "The payload needs an \"aps\" section, such as \"aps\": { \"alert\": \"Hello\" }.")
        }
        guard aps is [String: Any] else {
            throw CommandError.invalidInput("\"aps\" must be an object in { }.")
        }
        guard data.count <= maxBytes else {
            throw CommandError.invalidInput(
                "The payload is \(data.count) bytes; a notification can be at most \(maxBytes) bytes.")
        }
        return data
    }

    /// Replaces “ and ” with ".
    static func straightenDoubleQuotes(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{201C}", with: "\"")
            .replacingOccurrences(of: "\u{201D}", with: "\"")
    }
}

// MARK: - Saved payloads and templates

/// A notification payload saved by the user, or one of the built-in templates.
public struct SavedPushPayload: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var json: String

    public init(id: UUID = UUID(), name: String, json: String) {
        self.id = id
        self.name = name
        self.json = json
    }

    /// `~/Library/Application Support/SimDeck/push-payloads.json`.
    public static func store() -> JSONStore<[SavedPushPayload]> {
        JSONStore(named: "push-payloads")
    }
}

/// Built-in payloads that cover the common kinds of notification.
public enum PushTemplates {
    public static let all: [SavedPushPayload] = [
        template(1, "Simple alert", """
        {
          "aps": {
            "alert": "Hello from SimDeck"
          }
        }
        """),
        template(2, "Title, subtitle and body", """
        {
          "aps": {
            "alert": {
              "title": "New message",
              "subtitle": "From the design team",
              "body": "The new screens are ready for review."
            },
            "sound": "default"
          }
        }
        """),
        template(3, "Badge only", """
        {
          "aps": {
            "badge": 5
          }
        }
        """),
        template(4, "With sound", """
        {
          "aps": {
            "alert": "You have a new reminder",
            "sound": "default"
          }
        }
        """),
        template(5, "Silent (background)", """
        {
          "aps": {
            "content-available": 1
          }
        }
        """),
        template(6, "With custom data", """
        {
          "aps": {
            "alert": "Your order has shipped"
          },
          "orderID": "A1234",
          "screen": "orders"
        }
        """),
        template(7, "Rich (needs a service extension)", """
        {
          "aps": {
            "alert": {
              "title": "New photo",
              "body": "Tap to see it."
            },
            "mutable-content": 1
          },
          "image-url": "https://example.com/photo.jpg"
        }
        """),
        template(8, "Category with actions", """
        {
          "aps": {
            "alert": {
              "title": "Meeting invite",
              "body": "Design review at 3 PM"
            },
            "category": "INVITE"
          }
        }
        """),
        template(9, "Time sensitive", """
        {
          "aps": {
            "alert": {
              "title": "Your ride is here",
              "body": "The driver is waiting outside."
            },
            "interruption-level": "time-sensitive",
            "sound": "default"
          }
        }
        """),
        template(10, "Localized alert", """
        {
          "aps": {
            "alert": {
              "title-loc-key": "INVITE_TITLE",
              "loc-key": "INVITE_BODY",
              "loc-args": ["Sam", "Chess"]
            }
          }
        }
        """),
    ]

    /// Templates get fixed ids so a picked template stays picked across launches.
    private static func template(_ number: Int, _ name: String, _ json: String) -> SavedPushPayload {
        let suffix = String(number, radix: 16)
        let padded = String(repeating: "0", count: 12 - suffix.count) + suffix
        return SavedPushPayload(
            id: UUID(uuidString: "5D0C0000-0000-4000-8000-\(padded)") ?? UUID(),
            name: name, json: json)
    }
}
