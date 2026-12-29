import Foundation

/// A hardware button or system gesture SimDeck can press for you.
/// Each platform supports its own set; see `HardwareButtonsSupport.buttons(for:)`.
public enum HardwareButton: String, CaseIterable, Identifiable, Sendable {
    case home
    case back
    case appSwitcher
    case power
    case lock
    case volumeUp
    case volumeDown
    case rotate
    case rotateLeft
    case rotateRight
    case notifications
    case quickSettings
    case closePanels

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .home: return "Home"
        case .back: return "Back"
        case .appSwitcher: return "App switcher"
        case .power: return "Power"
        case .lock: return "Lock"
        case .volumeUp: return "Volume up"
        case .volumeDown: return "Volume down"
        case .rotate: return "Rotate"
        case .rotateLeft: return "Rotate left"
        case .rotateRight: return "Rotate right"
        case .notifications: return "Notifications"
        case .quickSettings: return "Quick settings"
        case .closePanels: return "Close panels"
        }
    }

    /// An SF Symbol for the button.
    public var systemImage: String {
        switch self {
        case .home: return "house"
        case .back: return "arrow.uturn.backward"
        case .appSwitcher: return "square.stack"
        case .power: return "power"
        case .lock: return "lock"
        case .volumeUp: return "speaker.plus"
        case .volumeDown: return "speaker.minus"
        case .rotate: return "rotate.right"
        case .rotateLeft: return "rotate.left"
        case .rotateRight: return "rotate.right"
        case .notifications: return "bell"
        case .quickSettings: return "switch.2"
        case .closePanels: return "chevron.up"
        }
    }

    /// What the button does, for tooltips.
    public var detail: String {
        switch self {
        case .home: return "Go to the home screen."
        case .back: return "Press Back."
        case .appSwitcher: return "Show the recent apps."
        case .power: return "Press the power button: turns the screen off, or wakes it."
        case .lock: return "Lock the simulator."
        case .volumeUp: return "Press volume up."
        case .volumeDown: return "Press volume down."
        case .rotate: return "Turn the emulator a quarter turn clockwise, like turning the phone. The screen follows when auto-rotate is on and the app allows it."
        case .rotateLeft: return "Turn the simulator a quarter turn to the left."
        case .rotateRight: return "Turn the simulator a quarter turn to the right."
        case .notifications: return "Pull down the notifications."
        case .quickSettings: return "Pull down quick settings."
        case .closePanels: return "Close notifications and quick settings."
        }
    }
}

/// Which buttons each platform can press, and the commands behind them.
public enum HardwareButtonsSupport {
    /// The buttons an Android emulator supports, in the order the card shows them.
    public static let androidButtons: [HardwareButton] = [
        .home, .back, .appSwitcher, .power, .volumeUp, .volumeDown, .rotate,
        .notifications, .quickSettings, .closePanels,
    ]

    /// The buttons an iOS simulator supports through the Simulator app's Device menu.
    public static let iosButtons: [HardwareButton] = [
        .home, .lock, .appSwitcher, .volumeUp, .volumeDown, .rotateLeft, .rotateRight,
    ]

    public static func buttons(for platform: DevicePlatform) -> [HardwareButton] {
        platform == .ios ? iosButtons : androidButtons
    }

    /// The fixed `adb shell` line for an Android button, or nil when it uses the emulator console.
    /// No user text goes into these lines.
    public static func androidShellLine(_ button: HardwareButton) -> String? {
        switch button {
        case .home: return "input keyevent 3"          // KEYCODE_HOME
        case .back: return "input keyevent 4"          // KEYCODE_BACK
        case .appSwitcher: return "input keyevent 187"  // KEYCODE_APP_SWITCH
        case .power: return "input keyevent 26"        // KEYCODE_POWER
        case .volumeUp: return "input keyevent 24"     // KEYCODE_VOLUME_UP
        case .volumeDown: return "input keyevent 25"   // KEYCODE_VOLUME_DOWN
        case .notifications: return "cmd statusbar expand-notifications"
        case .quickSettings: return "cmd statusbar expand-settings"
        case .closePanels: return "cmd statusbar collapse"
        case .rotate, .lock, .rotateLeft, .rotateRight: return nil
        }
    }

    /// The emulator console command (after `adb -s <serial> emu`) for an Android button.
    public static func androidConsoleArguments(_ button: HardwareButton) -> [String]? {
        button == .rotate ? ["rotate"] : nil
    }

    /// The Simulator app's menu and menu item for an iOS button (names as in Xcode 26's Simulator).
    public static func iosMenuItem(_ button: HardwareButton) -> (menu: String, item: String)? {
        switch button {
        case .home: return ("Device", "Home")
        case .lock: return ("Device", "Lock")
        case .appSwitcher: return ("Device", "App Switcher")
        case .rotateLeft: return ("Device", "Rotate Left")
        case .rotateRight: return ("Device", "Rotate Right")
        case .volumeUp: return ("I/O", "Increase Volume")
        case .volumeDown: return ("I/O", "Decrease Volume")
        default: return nil
        }
    }

    static func unsupportedReason(_ button: HardwareButton, on platform: DevicePlatform) -> String {
        switch platform {
        case .ios:
            return "\(button.displayName) isn't something the iOS Simulator can press."
        case .android:
            return "\(button.displayName) isn't available on Android emulators from SimDeck."
        }
    }

    // MARK: iOS: Simulator app menu items through System Events

    /// Where `osascript` is on every Mac.
    public static let osascript = URL(fileURLWithPath: "/usr/bin/osascript")

    /// The script, one line per `-e`. The device name, menu and item arrive as `argv`, so no
    /// value is ever pasted into the script's text. Simulator titles each window
    /// "<name> – <OS>" (such as "iPhone 16 Pro – iOS 26.5"), so the name is matched exactly or
    /// followed by " – ", which keeps "iPhone 16" from matching "iPhone 16 Pro".
    public static let iosScriptLines: [String] = [
        "on run argv",
        "set deviceName to item 1 of argv",
        "set menuName to item 2 of argv",
        "set itemName to item 3 of argv",
        "tell application \"System Events\"",
        "if not (exists process \"Simulator\") then error \"Simulator isn't open.\" number 1001",
        "tell process \"Simulator\"",
        "set matches to (every window whose name is deviceName)",
        "if (count of matches) is 0 then set matches to (every window whose name starts with (deviceName & \" \u{2013} \"))",
        "if (count of matches) is 0 then error \"No window.\" number 1002",
        "set target to item 1 of matches",
        "set frontmost to true",
        "perform action \"AXRaise\" of target",
        "try",
        "set value of attribute \"AXMain\" of target to true",
        "end try",
        "delay 0.3",
        "click menu item itemName of menu 1 of menu bar item menuName of menu bar 1",
        "end tell",
        "end tell",
        "end run",
    ]

    /// The `osascript` arguments that press a Simulator menu item for one simulator's window.
    public static func iosScriptArguments(deviceName: String, menu: String, item: String) -> [String] {
        iosScriptLines.flatMap { ["-e", $0] } + [deviceName, menu, item]
    }

    public static let iosAccessibilityHelp =
        "SimDeck presses this through the Simulator app's Device menu, which needs Accessibility permission: "
        + "open System Settings > Privacy & Security > Accessibility and turn SimDeck on."

    public static let iosAutomationHelp =
        "SimDeck needs permission to control System Events: open System Settings > Privacy & Security > "
        + "Automation and turn on System Events under SimDeck."

    /// Turns an `osascript` failure into plain words.
    public static func iosFailureMessage(stderr: String, stdout: String, deviceName: String, item: String) -> String {
        let text = stderr + "\n" + stdout
        if text.contains("(-25211)") || text.contains("(-1719)") || text.localizedCaseInsensitiveContains("assistive access") {
            return iosAccessibilityHelp
        }
        if text.contains("(-1743)") || text.localizedCaseInsensitiveContains("not authorized to send apple events") {
            return iosAutomationHelp
        }
        if text.contains("(1001)") {
            return "The Simulator app isn't open. Open it to use the hardware buttons."
        }
        if text.contains("(1002)") {
            return "Couldn't find the Simulator window for \(deviceName). Show it in the Simulator app "
                + "(Window menu) and try again."
        }
        if text.contains("(-1728)") {
            return "The Simulator app has no \"\(item)\" menu item in this Xcode version."
        }
        let detail = CommandError.bestMessage(stderr: stderr, stdout: stdout)
        return detail.isEmpty ? "Couldn't press \(item) in the Simulator app." : "Couldn't press \(item): \(detail)"
    }
}

/// Devices whose hardware buttons can be pressed.
public protocol HardwareButtonsCapable: Sendable {
    /// The buttons this platform supports, so the card only shows what works.
    var supportedHardwareButtons: [HardwareButton] { get }
    func pressHardwareButton(_ button: HardwareButton, on device: Device) async throws
}

extension AndroidEmulatorController: HardwareButtonsCapable {
    public var supportedHardwareButtons: [HardwareButton] { HardwareButtonsSupport.androidButtons }

    public func pressHardwareButton(_ button: HardwareButton, on device: Device) async throws {
        guard device.platform == .android, HardwareButtonsSupport.androidButtons.contains(button) else {
            throw CommandError.unsupported(HardwareButtonsSupport.unsupportedReason(button, on: device.platform))
        }
        if let arguments = HardwareButtonsSupport.androidConsoleArguments(button) {
            try await runNetworkConsole(device.id, arguments)
            return
        }
        guard let line = HardwareButtonsSupport.androidShellLine(button) else {
            throw CommandError.unsupported(HardwareButtonsSupport.unsupportedReason(button, on: .android))
        }
        let command = shell(device.id, line)
        let result = try await runner.run(command)
        guard result.succeeded else {
            let detail = CommandError.bestMessage(stderr: result.stderrText, stdout: result.stdoutText)
            throw CommandError.failed(
                command: command.description,
                exitCode: result.exitCode,
                message: detail.isEmpty
                    ? "Couldn't press \(button.displayName) (exit code \(result.exitCode))."
                    : "Couldn't press \(button.displayName): \(detail)")
        }
    }
}

extension IOSSimulatorController: HardwareButtonsCapable {
    public var supportedHardwareButtons: [HardwareButton] { HardwareButtonsSupport.iosButtons }

    public func pressHardwareButton(_ button: HardwareButton, on device: Device) async throws {
        guard device.platform == .ios, let target = HardwareButtonsSupport.iosMenuItem(button) else {
            throw CommandError.unsupported(HardwareButtonsSupport.unsupportedReason(button, on: device.platform))
        }
        let command = Command(
            executable: HardwareButtonsSupport.osascript,
            arguments: HardwareButtonsSupport.iosScriptArguments(deviceName: device.name, menu: target.menu,
                                                                 item: target.item))
        let result = try await runner.run(command)
        guard result.succeeded else {
            throw CommandError.failed(
                command: command.executable.lastPathComponent,
                exitCode: result.exitCode,
                message: HardwareButtonsSupport.iosFailureMessage(
                    stderr: result.stderrText, stdout: result.stdoutText,
                    deviceName: device.name, item: button.displayName))
        }
    }
}
