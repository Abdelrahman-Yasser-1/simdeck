import Foundation

/// A network speed to simulate. Android emulators can be throttled through the
/// emulator console; iOS simulators use the Mac's own network, so they can't.
public enum NetworkProfile: String, CaseIterable, Identifiable, Codable, Sendable {
    case full
    case lte
    case hsdpa
    case umts
    case edge
    case gprs
    case gsm
    case offline

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .full: return "Full speed"
        case .lte: return "LTE (4G)"
        case .hsdpa: return "HSDPA (3G+)"
        case .umts: return "UMTS (3G)"
        case .edge: return "EDGE (2G)"
        case .gprs: return "GPRS (2G)"
        case .gsm: return "GSM (slowest)"
        case .offline: return "Offline"
        }
    }

    /// What the profile does, in everyday words. Speeds come from the emulator console docs.
    public var detail: String {
        switch self {
        case .full: return "No limit: as fast as your Mac's connection."
        case .lte: return "About 173 Mbps down, 58 Mbps up, no added delay."
        case .hsdpa: return "About 14 Mbps down, 348 kbps up, 35–200 ms delay."
        case .umts: return "About 1.9 Mbps down, 128 kbps up, 35–200 ms delay."
        case .edge: return "About 237 kbps down, 118 kbps up, 80–400 ms delay."
        case .gprs: return "About 80 kbps down, 40 kbps up, 150–550 ms delay."
        case .gsm: return "About 14 kbps both ways, 150–550 ms delay."
        case .offline: return "Turns the emulator's Wi-Fi and mobile data off."
        }
    }

    /// The name for `network speed <name>`, or nil for offline.
    public var consoleSpeed: String? {
        switch self {
        case .full: return "full"
        case .lte: return "lte"
        case .hsdpa: return "hsdpa"
        case .umts: return "umts"
        case .edge: return "edge"
        case .gprs: return "gprs"
        case .gsm: return "gsm"
        case .offline: return nil
        }
    }

    /// The name for `network delay <name>` (the console knows gprs, edge, umts and none), or nil for offline.
    public var consoleDelay: String? {
        switch self {
        case .full, .lte: return "none"
        case .hsdpa, .umts: return "umts"
        case .edge: return "edge"
        case .gprs, .gsm: return "gprs"
        case .offline: return nil
        }
    }
}

/// Devices whose network speed can be changed.
public protocol NetworkCapable: Sendable {
    func applyNetworkProfile(_ profile: NetworkProfile, on device: Device) async throws
}

/// Texts and paths about network simulation.
public enum NetworkSupport {
    public static let iosUnsupportedReason =
        "The iOS Simulator uses your Mac's network, so SimDeck can't slow it down or cut it off by itself."

    /// How to throttle an iOS simulator: with Apple's Network Link Conditioner, which affects the whole Mac.
    public static let iosHowTo: [String] = [
        "Download \"Additional Tools for Xcode\" (the version that matches your Xcode) from Apple's developer downloads page.",
        "Open the downloaded disk image, go to the Hardware folder and double-click Network Link Conditioner to install it.",
        "Open System Settings, choose Network Link Conditioner, pick a profile such as 3G, Edge or 100% Loss, and turn it on.",
        "It slows the whole Mac, simulator included. Turn it off when you're done.",
    ]

    /// Apple's developer downloads page, where Additional Tools for Xcode is.
    public static let iosDownloadsPage = URL(string: "https://developer.apple.com/download/all/?q=Additional%20Tools%20for%20Xcode")!

    /// Where Network Link Conditioner is installed: for this user or for all users.
    public static func linkConditionerPaths(home: URL) -> [URL] {
        [
            home.appendingPathComponent("Library/PreferencePanes/Network Link Conditioner.prefPane", isDirectory: true),
            URL(fileURLWithPath: "/Library/PreferencePanes/Network Link Conditioner.prefPane", isDirectory: true),
        ]
    }

    /// The shell line that cuts the emulator's internet. No user text goes into it.
    public static let offlineShellLine = "svc wifi disable && svc data disable"
    /// The shell line that brings Wi-Fi and mobile data back.
    public static let onlineShellLine = "svc wifi enable && svc data enable"

    /// Told to the user when the console asks for its token.
    public static let consoleTokenHint =
        "If it asks for a console token, check that ~/.emulator_console_auth_token exists and is readable, "
        + "or make it an empty file."

    /// `adb emu` can exit with 0 even when the console refused the command and printed `KO: ...`.
    /// Returns the console's reason when it did, or nil when the command went through.
    public static func consoleFailure(stdout: String, stderr: String) -> String? {
        for line in (stdout + "\n" + stderr).split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == "KO" || trimmed.hasPrefix("KO:") || trimmed.hasPrefix("KO ") {
                let reason = trimmed.dropFirst(2).drop(while: { $0 == ":" || $0 == " " })
                return reason.isEmpty ? "the emulator refused the command" : String(reason)
            }
        }
        return nil
    }
}

extension AndroidEmulatorController {
    /// Runs `adb -s <serial> emu <arguments>` and throws a plain-words error when the console
    /// prints `KO` (even with exit code 0) or adb fails. Shared by the network and battery cards.
    func runNetworkConsole(_ serial: String, _ arguments: [String]) async throws {
        let command = emu(serial, arguments)
        let shown = arguments.joined(separator: " ")
        let result = try await runner.run(command)
        if let reason = NetworkSupport.consoleFailure(stdout: result.stdoutText, stderr: result.stderrText) {
            throw CommandError.failed(
                command: command.description,
                exitCode: result.exitCode,
                message: "The emulator refused \"\(shown)\" (\(reason)). \(NetworkSupport.consoleTokenHint)")
        }
        guard result.succeeded else {
            let detail = CommandError.bestMessage(stderr: result.stderrText, stdout: result.stdoutText)
            throw CommandError.failed(
                command: command.description,
                exitCode: result.exitCode,
                message: detail.isEmpty
                    ? "Couldn't send \"\(shown)\" to the emulator (exit code \(result.exitCode))."
                    : "Couldn't send \"\(shown)\" to the emulator: \(detail)")
        }
    }

    /// Runs one of the fixed `svc` lines in the emulator's shell.
    func runNetworkShell(_ serial: String, _ line: String, doing what: String) async throws {
        let command = shell(serial, line)
        let result = try await runner.run(command)
        guard result.succeeded else {
            let detail = CommandError.bestMessage(stderr: result.stderrText, stdout: result.stdoutText)
            throw CommandError.failed(
                command: command.description,
                exitCode: result.exitCode,
                message: detail.isEmpty
                    ? "Couldn't \(what) (exit code \(result.exitCode))."
                    : "Couldn't \(what): \(detail)")
        }
    }
}

extension AndroidEmulatorController: NetworkCapable {
    /// The `adb` argument lists a profile sends, in order.
    public func networkCommands(for profile: NetworkProfile, serial: String) -> [Command] {
        guard let speed = profile.consoleSpeed, let delay = profile.consoleDelay else {
            return [shell(serial, NetworkSupport.offlineShellLine)]
        }
        return [
            emu(serial, ["network", "speed", speed]),
            emu(serial, ["network", "delay", delay]),
            shell(serial, NetworkSupport.onlineShellLine),
        ]
    }

    /// Offline turns Wi-Fi and mobile data off. Any other profile sets the console's speed and
    /// delay, then turns Wi-Fi and mobile data back on, so leaving Offline is one click.
    public func applyNetworkProfile(_ profile: NetworkProfile, on device: Device) async throws {
        guard device.platform == .android else {
            throw CommandError.unsupported(NetworkSupport.iosUnsupportedReason)
        }
        let serial = device.id
        guard let speed = profile.consoleSpeed, let delay = profile.consoleDelay else {
            try await runNetworkShell(serial, NetworkSupport.offlineShellLine,
                                      doing: "turn the emulator's Wi-Fi and mobile data off")
            return
        }
        try await runNetworkConsole(serial, ["network", "speed", speed])
        try await runNetworkConsole(serial, ["network", "delay", delay])
        try await runNetworkShell(serial, NetworkSupport.onlineShellLine,
                                  doing: "turn the emulator's Wi-Fi and mobile data back on")
    }
}

extension IOSSimulatorController: NetworkCapable {
    public func applyNetworkProfile(_ profile: NetworkProfile, on device: Device) async throws {
        throw CommandError.unsupported(NetworkSupport.iosUnsupportedReason
            + " Use Apple's Network Link Conditioner instead.")
    }
}
