import Foundation

/// Devices that can be shaken, as if someone shook the phone in their hand.
///
/// - iOS Simulator: posts the Darwin notification that the Simulator's own Device > Shake menu posts.
///   UIKit turns it into a shake motion event, which also opens React Native's dev menu.
/// - Android emulator: swings the emulator's accelerometer from side to side through its console,
///   then puts it back where it was. Apps that listen for shakes (React Native's dev menu included) see a shake.
public protocol ShakeCapable: Sendable {
    /// Shakes the device and returns a short line for the status.
    func shake(_ device: Device) async throws -> String
    /// Opens React Native's dev menu. Android sends the Menu key, which works even when the app
    /// doesn't listen to the accelerometer; iOS shakes, since that's what opens the menu there.
    func openDevMenu(_ device: Device) async throws -> String
}

/// The commands and texts behind the shake card.
public enum ShakeSupport {
    /// The Darwin notification the Simulator app's Device > Shake menu posts.
    public static let iosNotification = "com.apple.UIKit.SimulatorShake"

    /// `adb emu sensor <...> acceleration` is the emulator's accelerometer, in m/s² as x:y:z.
    public static let accelerationSensor = "acceleration"

    /// What the emulator's accelerometer reads when the phone stands upright and still.
    /// Used to put it back when its value before the shake can't be read.
    public static let restingAcceleration = "0:9.81:0"

    /// How hard each swing is, sideways (x), in m/s². React Native counts a swing above about 13 m/s²
    /// (1.33 g); shake libraries such as Square's seismic look at the overall force, above about 13 m/s² too.
    public static let swingForce = 20

    /// Side-to-side swings per shake. React Native wants 4 changes of direction within 3 seconds.
    public static let swingCount = 6

    /// How long each swing is held, so the app's sensor listener (about every 60 ms) sees every swing.
    public static let swingPause: Duration = .milliseconds(120)

    /// The fixed shell line for the Menu key (KEYCODE_MENU). No user text goes into it.
    public static let devMenuShellLine = "input keyevent 82"

    public static let iosNote =
        "Same as Device > Shake in Simulator. Apps get a shake gesture, and React Native opens its dev menu."
    public static let androidNote =
        "Swings the emulator's motion sensor side to side, then puts it back. "
        + "Open dev menu presses the Menu key, for React Native apps that ignore the sensor."

    static let notAndroidReason = "Only an Android emulator can be shaken through the emulator console."
    static let notIOSReason = "Only an iOS simulator can be shaken with simctl."

    /// `simctl notify_post <udid> com.apple.UIKit.SimulatorShake` (after `xcrun`).
    public static func iosArguments(udid: String) -> [String] {
        ["notify_post", udid, iosNotification]
    }

    /// The accelerometer values a shake sends, in order: hard left and right swings around `resting`,
    /// keeping its y and z, so gravity still points down. Ends on the last swing; the caller restores `resting`.
    public static func swings(around resting: String) -> [String] {
        let value = parseAcceleration(resting) == nil ? restingAcceleration : resting
        let parts = value.split(separator: ":", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        let y = parts[1]
        let z = parts[2]
        return (0..<swingCount).map { index in
            let x = index.isMultiple(of: 2) ? swingForce : -swingForce
            return "\(x):\(y):\(z)"
        }
    }

    /// Reads the x:y:z value out of `adb emu sensor get acceleration`, such as
    /// `acceleration = 0:9.81:0` then `OK`. Returns the value as printed, or nil when there's none.
    public static func parseRestingAcceleration(_ output: String) -> String? {
        for rawLine in output.split(whereSeparator: \.isNewline) {
            var line = Substring(rawLine)
            if let equals = line.firstIndex(of: "=") {
                line = line[line.index(after: equals)...]
            }
            let value = line.trimmingCharacters(in: .whitespaces)
            if parseAcceleration(value) != nil { return value }
        }
        return nil
    }

    /// Three numbers separated by colons, or nil.
    static func parseAcceleration(_ value: String) -> [Double]? {
        let parts = value.split(separator: ":", omittingEmptySubsequences: false)
            .map { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard parts.count == 3, parts.allSatisfy({ $0?.isFinite == true }) else { return nil }
        return parts.map { $0! }
    }

    /// Turns a failed `simctl notify_post` into plain words.
    static func iosFailureMessage(stderr: String, stdout: String, exitCode: Int32) -> String {
        let detail = CommandError.bestMessage(stderr: stderr, stdout: stdout)
        let lowered = detail.lowercased()
        if lowered.contains("current state: shutdown") || lowered.contains("state: shutdown") {
            return "The simulator is shut down. Boot it first, then shake it."
        }
        if lowered.contains("invalid device") {
            return "Simulator can't find this device any more. Pick a running simulator and try again."
        }
        return detail.isEmpty
            ? "Couldn't shake the simulator (exit code \(exitCode))."
            : "Couldn't shake the simulator: \(detail)"
    }
}

extension IOSSimulatorController: ShakeCapable {
    /// Builds `xcrun simctl notify_post <udid> com.apple.UIKit.SimulatorShake`.
    public func shakeCommand(udid: String) -> Command {
        simctl(ShakeSupport.iosArguments(udid: udid))
    }

    public func shake(_ device: Device) async throws -> String {
        guard device.platform == .ios else { throw CommandError.unsupported(ShakeSupport.notIOSReason) }
        let command = shakeCommand(udid: device.id)
        let result = try await runner.run(command)
        guard result.succeeded else {
            throw CommandError.failed(
                command: command.description,
                exitCode: result.exitCode,
                message: ShakeSupport.iosFailureMessage(
                    stderr: result.stderrText, stdout: result.stdoutText, exitCode: result.exitCode))
        }
        return "Shook \(device.name)"
    }

    /// On iOS a shake is what opens React Native's dev menu, so this shakes.
    public func openDevMenu(_ device: Device) async throws -> String {
        _ = try await shake(device)
        return "Shook \(device.name), which opens React Native's dev menu on iOS"
    }
}

extension AndroidEmulatorController: ShakeCapable {
    public func shake(_ device: Device) async throws -> String {
        try await shake(device, pause: ShakeSupport.swingPause)
    }

    /// Shakes with a chosen pause between swings (tests use none).
    ///
    /// Reads the accelerometer, sends `sensor set acceleration` swings, then sets the value it read back,
    /// even when a swing fails, so the emulator isn't left tilted.
    public func shake(_ device: Device, pause: Duration) async throws -> String {
        guard device.platform == .android else { throw CommandError.unsupported(ShakeSupport.notAndroidReason) }
        let serial = device.id
        let current = try await shakeRunConsole(serial, ["sensor", "get", ShakeSupport.accelerationSensor])
        let resting = ShakeSupport.parseRestingAcceleration(current.stdoutText) ?? ShakeSupport.restingAcceleration
        do {
            for (index, value) in ShakeSupport.swings(around: resting).enumerated() {
                if index > 0, pause > .zero { try? await Task.sleep(for: pause) }
                try await shakeRunConsole(serial, ["sensor", "set", ShakeSupport.accelerationSensor, value])
            }
            if pause > .zero { try? await Task.sleep(for: pause) }
        } catch {
            _ = try? await shakeRunConsole(serial, ["sensor", "set", ShakeSupport.accelerationSensor, resting])
            throw error
        }
        try await shakeRunConsole(serial, ["sensor", "set", ShakeSupport.accelerationSensor, resting])
        return "Shook \(device.name)"
    }

    /// Builds `adb -s <serial> shell input keyevent 82`.
    public func devMenuCommand(serial: String) -> Command {
        shell(serial, ShakeSupport.devMenuShellLine)
    }

    public func openDevMenu(_ device: Device) async throws -> String {
        guard device.platform == .android else { throw CommandError.unsupported(ShakeSupport.notAndroidReason) }
        let command = devMenuCommand(serial: device.id)
        let result = try await runner.run(command)
        guard result.succeeded else {
            let detail = CommandError.bestMessage(stderr: result.stderrText, stdout: result.stdoutText)
            throw CommandError.failed(
                command: command.description,
                exitCode: result.exitCode,
                message: detail.isEmpty
                    ? "Couldn't press the Menu key on the emulator (exit code \(result.exitCode))."
                    : "Couldn't press the Menu key on the emulator: \(detail)")
        }
        return "Pressed Menu on \(device.name), which opens a React Native debug app's dev menu"
    }

    /// Runs `adb -s <serial> emu <arguments>` and throws a plain-words error when the console
    /// prints `KO` (even with exit code 0) or adb fails.
    @discardableResult
    private func shakeRunConsole(_ serial: String, _ arguments: [String]) async throws -> CommandResult {
        let command = emu(serial, arguments)
        let result = try await runner.run(command)
        if let reason = NetworkSupport.consoleFailure(stdout: result.stdoutText, stderr: result.stderrText) {
            throw CommandError.failed(
                command: command.description,
                exitCode: result.exitCode,
                message: "The emulator refused the shake (\(reason)). \(NetworkSupport.consoleTokenHint)")
        }
        guard result.succeeded else {
            let detail = CommandError.bestMessage(stderr: result.stderrText, stdout: result.stdoutText)
            throw CommandError.failed(
                command: command.description,
                exitCode: result.exitCode,
                message: detail.isEmpty
                    ? "Couldn't shake the emulator (exit code \(result.exitCode))."
                    : "Couldn't shake the emulator: \(detail)")
        }
        return result
    }
}
