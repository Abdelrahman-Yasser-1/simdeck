import Foundation

/// The kind of biometric sensor an iOS simulator pretends to have.
public enum BiometricKind: String, CaseIterable, Identifiable, Sendable {
    case faceID
    case touchID

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        }
    }

    /// The part of the simulator's notification name for this sensor.
    var simulatorKey: String {
        switch self {
        case .faceID: return "pearl"
        case .touchID: return "fingerTouch"
        }
    }

    /// A best guess from the simulator's name: iPhone SE, iPhone 8 and most iPads (all but
    /// iPad Pro) have Touch ID; other iPhones and iPad Pro have Face ID. The user can override it.
    public static func guess(forDeviceName name: String) -> BiometricKind {
        let lower = name.lowercased()
        if lower.contains("iphone se") || lower.contains("iphone 8") { return .touchID }
        if lower.contains("ipad") && !lower.contains("ipad pro") { return .touchID }
        return .faceID
    }
}

/// Commands and texts for faking Face ID, Touch ID and Android fingerprints.
///
/// iOS: the Simulator's Features > Face ID / Touch ID menu posts Darwin notifications inside
/// the simulator. `simctl spawn <udid> notifyutil` posts the same ones, as Wix's
/// AppleSimulatorUtils (used by Detox) does.
/// Android: the emulator console's `finger touch <id>` puts a finger on the virtual sensor and
/// `finger remove` lifts it, like a tap on the sensor.
public enum BiometricsSupport {
    /// The notification whose state says whether a face or finger is enrolled (1) or not (0).
    public static let enrollmentNotification = "com.apple.BiometricKit.enrollmentChanged"

    /// `com.apple.BiometricKit_Sim.<pearl|fingerTouch>.<match|nomatch>`.
    public static func matchNotification(_ kind: BiometricKind, matching: Bool) -> String {
        "com.apple.BiometricKit_Sim.\(kind.simulatorKey).\(matching ? "match" : "nomatch")"
    }

    /// The `simctl` argument lists that turn enrollment on or off: set the state, then post it.
    public static func enrollmentArguments(udid: String, enrolled: Bool) -> [[String]] {
        [
            ["spawn", udid, "notifyutil", "-s", enrollmentNotification, enrolled ? "1" : "0"],
            ["spawn", udid, "notifyutil", "-p", enrollmentNotification],
        ]
    }

    /// The `simctl` arguments that show a matching or non-matching face or finger.
    public static func matchArguments(udid: String, kind: BiometricKind, matching: Bool) -> [String] {
        ["spawn", udid, "notifyutil", "-p", matchNotification(kind, matching: matching)]
    }

    /// The emulator console takes finger IDs 1 to 10.
    public static let fingerRange = 1...10

    /// `finger touch <id>`, checked to be 1–10.
    public static func fingerTouch(_ finger: Int) throws -> [String] {
        guard fingerRange.contains(finger) else {
            throw CommandError.invalidInput("The finger number must be between 1 and 10.")
        }
        return ["finger", "touch", String(finger)]
    }

    /// `finger remove`: lifts the finger off the sensor, so the next touch is a new one.
    public static let fingerRemove = ["finger", "remove"]

    /// How to enroll a fingerprint on an Android emulator, which can't be done by a command.
    public static let androidEnrollHowTo =
        "To enroll, open Settings > Security > Fingerprint on the emulator (it asks you to set a screen lock "
        + "first) and press Touch whenever it asks you to touch the sensor. Later, touch with the same finger "
        + "number to unlock, or another number for a wrong finger."

    public static let androidEnrollmentUnsupported =
        "Android emulators can't enroll a fingerprint by command. " + androidEnrollHowTo

    public static let androidMatchUnsupported =
        "On Android, touch the sensor with a finger number instead: the enrolled one to match, another to fail."

    public static let iosFingerUnsupported =
        "iOS simulators have no finger numbers. Use Matching or Not matching instead."
}

/// Devices whose face or fingerprint sensor can be faked.
public protocol BiometricsCapable: Sendable {
    /// iOS: turns Face ID / Touch ID enrollment on or off.
    func setBiometricEnrollment(_ enrolled: Bool, on device: Device) async throws
    /// iOS: shows the sensor a matching or non-matching face or finger.
    func sendBiometricMatch(_ matching: Bool, kind: BiometricKind, on device: Device) async throws
    /// Android: taps the fingerprint sensor with finger 1–10 (touch, then lift).
    func touchFingerprint(finger: Int, on device: Device) async throws
}

extension IOSSimulatorController: BiometricsCapable {
    private func runBiometrics(_ arguments: [String], doing what: String) async throws {
        let command = simctl(arguments)
        let result = try await runner.run(command)
        guard result.succeeded else {
            let detail = CommandError.bestMessage(stderr: result.stderrText, stdout: result.stdoutText)
            throw CommandError.failed(
                command: command.description,
                exitCode: result.exitCode,
                message: detail.isEmpty
                    ? "Couldn't \(what) (exit code \(result.exitCode)). Is the simulator still running?"
                    : "Couldn't \(what): \(detail)")
        }
    }

    public func setBiometricEnrollment(_ enrolled: Bool, on device: Device) async throws {
        for arguments in BiometricsSupport.enrollmentArguments(udid: device.id, enrolled: enrolled) {
            try await runBiometrics(arguments, doing: enrolled ? "turn on enrollment" : "turn off enrollment")
        }
    }

    public func sendBiometricMatch(_ matching: Bool, kind: BiometricKind, on device: Device) async throws {
        let what = matching ? "send a matching \(kind == .faceID ? "face" : "finger")"
            : "send a non-matching \(kind == .faceID ? "face" : "finger")"
        try await runBiometrics(BiometricsSupport.matchArguments(udid: device.id, kind: kind, matching: matching),
                                doing: what)
    }

    public func touchFingerprint(finger: Int, on device: Device) async throws {
        throw CommandError.unsupported(BiometricsSupport.iosFingerUnsupported)
    }
}

extension AndroidEmulatorController: BiometricsCapable {
    public func setBiometricEnrollment(_ enrolled: Bool, on device: Device) async throws {
        throw CommandError.unsupported(BiometricsSupport.androidEnrollmentUnsupported)
    }

    public func sendBiometricMatch(_ matching: Bool, kind: BiometricKind, on device: Device) async throws {
        throw CommandError.unsupported(BiometricsSupport.androidMatchUnsupported)
    }

    public func touchFingerprint(finger: Int, on device: Device) async throws {
        let arguments = try BiometricsSupport.fingerTouch(finger)
        try await runNetworkConsole(device.id, arguments)
        try await runNetworkConsole(device.id, BiometricsSupport.fingerRemove)
    }
}
