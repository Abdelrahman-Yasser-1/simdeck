import Foundation
import SimDeckCore

/// The command table. Help is built from it, in this order.
///
/// To add a feature once its capability is in SimDeckCore: add a `CLICommandSpec` here and a
/// small `CLIAction` in CLIActions.swift that resolves the device with `context.resolve(...)`.
public enum CLICommands {
    public static let all: [CLICommandSpec] = [
        devices, screenshot, open, location, appearance, cache, data, sms, clipboard, network, battery,
        appInfo, snapshot, shake, biometrics, button,
    ]

    public static func spec(named name: String) -> CLICommandSpec? {
        all.first { $0.name == name }
    }

    static let devices = CLICommandSpec(
        name: "devices",
        usage: ["devices [--json]"],
        summary: "List booted simulators and emulators.",
        details: ["One device per line: id, platform (ios or android), OS version and name, separated by tabs."]
    ) { input in
        try input.requireCount(0...0)
        return CLIDevicesAction()
    }

    static let screenshot = CLICommandSpec(
        name: "screenshot",
        usage: ["screenshot [path]"],
        summary: "Save a PNG of the device's screen and print its path.",
        details: [
            "Without a path, or with a folder, the file is named after the device and the time,",
            "such as \"SimDeck iPhone 16 2026-12-29 at 10.41.05.png\". An existing file at the path is replaced.",
        ]
    ) { input in
        try input.requireCount(0...1)
        return CLIScreenshotAction(path: input.arguments.first)
    }

    static let open = CLICommandSpec(
        name: "open",
        usage: ["open <url> [--package <name>]"],
        summary: "Open a link or deep link on the device, as if it were tapped.",
        options: [CLIOptionHelp("--package", usage: "--package <name>",
                                "Android only: open the link in this app. iOS picks the app that handles the link.")]
    ) { input in
        try input.requireCount(1...1)
        let url = try input.check { try DeepLinkURL.validate(input.arguments[0]) }
        return CLIOpenAction(url: url, package: input.value("--package"))
    }

    static let location = CLICommandSpec(
        name: "location",
        usage: ["location set <latitude> <longitude>", "location clear"],
        summary: "Pretend the device is somewhere else, or go back to the real location (iOS).",
        details: ["\"location set 30.0444,31.2357\" works too, as maps apps copy it."]
    ) { input in
        guard let sub = input.arguments.first else { throw input.usageError("location needs set or clear.") }
        let rest = Array(input.arguments.dropFirst())
        switch sub {
        case "set":
            try input.requireCount(1...2, of: rest)
            let pair: (latitude: Double, longitude: Double)
            if rest.count == 1 {
                guard let parsed = LocationFeature.parsePair(rest[0]) else {
                    throw input.usageError("\"\(rest[0])\" isn't a latitude and longitude such as 30.0444,31.2357.")
                }
                pair = parsed
            } else {
                guard let latitude = LocationFeature.parseNumber(rest[0]) else {
                    throw input.usageError("The latitude \"\(rest[0])\" isn't a number.")
                }
                guard let longitude = LocationFeature.parseNumber(rest[1]) else {
                    throw input.usageError("The longitude \"\(rest[1])\" isn't a number.")
                }
                pair = (latitude, longitude)
            }
            try input.check { try LocationFeature.validate(latitude: pair.latitude, longitude: pair.longitude) }
            return CLILocationSetAction(latitude: pair.latitude, longitude: pair.longitude)
        case "clear":
            try input.requireCount(0...0, of: rest)
            return CLILocationClearAction()
        default:
            throw input.usageError("location needs set or clear, not \"\(sub)\".")
        }
    }

    static let appearance = CLICommandSpec(
        name: "appearance",
        usage: ["appearance light|dark|get"],
        summary: "Switch light or dark mode, or print the current one (light, dark or unknown).",
        details: ["Android needs Android 10 or later."]
    ) { input in
        try input.requireCount(1...1)
        switch input.arguments[0].lowercased() {
        case "get": return CLIAppearanceGetAction()
        case "light": return CLIAppearanceSetAction(appearance: .light)
        case "dark": return CLIAppearanceSetAction(appearance: .dark)
        default: throw input.usageError("appearance needs light, dark or get, not \"\(input.arguments[0])\".")
        }
    }

    static let appOption = CLIOptionHelp("--app", usage: "--app <id>", "The app's iOS bundle ID or Android package name.")

    static let cache = CLICommandSpec(
        name: "cache",
        usage: ["cache clear --app <id>"],
        summary: "Stop the app and empty its cache. Sign-ins, settings and saved data stay.",
        details: [
            "iOS empties Library/Caches and tmp. Android empties cache and code_cache",
            "(debug builds, or emulators where adb runs as root).",
        ],
        options: [appOption]
    ) { input in
        try input.requireCount(1...1)
        guard input.arguments[0] == "clear" else {
            throw input.usageError("cache needs clear, not \"\(input.arguments[0])\".")
        }
        return CLICacheClearAction(app: try input.requireApp())
    }

    static let data = CLICommandSpec(
        name: "data",
        usage: ["data delete --app <id> --yes"],
        summary: "Delete everything the app saved, as if it were freshly installed.",
        details: [
            "This can't be undone: sign-ins, settings, databases and files are all removed.",
            "iOS reinstalls a copy of the app to do it (keychain items stay); Android runs pm clear.",
        ],
        options: [appOption, CLIOptionHelp("--yes", "Confirm that all of the app's data may be deleted.")]
    ) { input in
        try input.requireCount(1...1)
        guard input.arguments[0] == "delete" else {
            throw input.usageError("data needs delete, not \"\(input.arguments[0])\".")
        }
        let app = try input.requireApp()
        guard input.flag("--yes") else {
            throw input.usageError(
                "This deletes everything \(app) saved on the device (sign-ins, settings, databases and files), "
                    + "as if it were freshly installed. It can't be undone. Add --yes to go ahead.")
        }
        return CLIDataDeleteAction(app: app)
    }

    static let sms = CLICommandSpec(
        name: "sms",
        usage: ["sms <number> <text...>"],
        summary: "Android: deliver an incoming SMS to the emulator.",
        details: [
            "The words after the number are joined with spaces. Put -- before text that starts with a dash.",
            "The iOS Simulator can't receive SMS; use \"simdeckctl clipboard <code>\" there instead.",
        ]
    ) { input in
        guard input.arguments.count >= 2 else {
            throw input.usageError("sms needs a sender number and a message.")
        }
        let number = try input.check { try SMSMessage.validatedNumber(input.arguments[0]) }
        let text = try input.check { try SMSMessage.validatedText(input.arguments.dropFirst().joined(separator: " ")) }
        return CLISMSAction(number: number, text: text)
    }

    static let clipboard = CLICommandSpec(
        name: "clipboard",
        usage: ["clipboard <text...>"],
        summary: "iOS: put text, such as a one-time code, on the simulator's clipboard.",
        details: ["The words are joined with spaces. Put -- before text that starts with a dash."]
    ) { input in
        guard !input.arguments.isEmpty else { throw input.usageError("clipboard needs the text to copy.") }
        let text = try input.check { try SMSMessage.validatedClipboardText(input.arguments.joined(separator: " ")) }
        return CLIClipboardAction(text: text)
    }

    static let network = CLICommandSpec(
        name: "network",
        usage: ["network <profile>", "network list"],
        summary: "Android: slow the emulator's network down, or cut it off.",
        details: [
            "Profiles: " + NetworkProfile.allCases.map(\.rawValue).joined(separator: ", ") + ".",
            "\"network list\" prints what each one means. iOS uses the Mac's network; use Network Link Conditioner.",
        ]
    ) { input in
        try input.requireCount(1...1)
        let word = input.arguments[0].lowercased()
        if word == "list" { return CLINetworkListAction() }
        guard let profile = NetworkProfile(rawValue: word) else {
            throw input.usageError(
                "\"\(input.arguments[0])\" isn't a network profile. Pick one of: "
                    + NetworkProfile.allCases.map(\.rawValue).joined(separator: ", ") + ".")
        }
        return CLINetworkAction(profile: profile)
    }

    static let battery = CLICommandSpec(
        name: "battery",
        usage: ["battery <level> [--charging|--unplugged]"],
        summary: "Android: set the emulator's battery level (0 to 100) and, optionally, the charger.",
        options: [
            CLIOptionHelp("--charging", "Plug the charger in."),
            CLIOptionHelp("--unplugged", "Unplug the charger."),
        ]
    ) { input in
        try input.requireCount(1...1)
        var raw = input.arguments[0]
        if raw.hasSuffix("%") { raw.removeLast() }
        guard let level = Int(raw), BatteryConsole.levelRange.contains(level) else {
            throw input.usageError("The battery level must be a whole number from 0 to 100.")
        }
        let charging = input.flag("--charging")
        let unplugged = input.flag("--unplugged")
        if charging && unplugged {
            throw input.usageError("Pick either --charging or --unplugged, not both.")
        }
        return CLIBatteryAction(level: level, charging: charging ? true : (unplugged ? false : nil))
    }

    static let appInfo = CLICommandSpec(
        name: "appinfo",
        usage: ["appinfo --app <id> [--json]"],
        summary: "Print an installed app's name, version, build and data folder.",
        details: ["One \"key: value\" per line; keys with no value are left out."],
        options: [appOption]
    ) { input in
        try input.requireCount(0...0)
        return CLIAppInfoAction(app: try input.requireApp())
    }

    static let snapshot = CLICommandSpec(
        name: "snapshot",
        usage: ["snapshot list", "snapshot save [name]", "snapshot load <name>", "snapshot delete <name>"],
        summary: "Android: save, restore and delete whole emulator states.",
        details: [
            "\"snapshot list\" prints name, size and date, separated by tabs.",
            "Without a name, save picks one such as simdeck-2026-12-29-1041.",
            "iOS simulators have no snapshots.",
        ],
        options: [CLIOptionHelp("--yes", "With delete: allow deleting default_boot, the Quick Boot snapshot.")]
    ) { input in
        guard let sub = input.arguments.first else {
            throw input.usageError("snapshot needs list, save, load or delete.")
        }
        let rest = Array(input.arguments.dropFirst())
        func name() throws -> String {
            try input.requireCount(1...1, of: rest)
            return try input.check { try SnapshotsSupport.validatedName(rest[0]) }
        }
        if input.flag("--yes") && sub != "delete" {
            throw input.usageError("--yes only goes with snapshot delete.")
        }
        switch sub {
        case "list":
            try input.requireCount(0...0, of: rest)
            return CLISnapshotListAction()
        case "save":
            try input.requireCount(0...1, of: rest)
            let chosen = try rest.first.map { raw in try input.check { try SnapshotsSupport.validatedName(raw) } }
            if chosen == SnapshotsSupport.quickBootName {
                throw input.usageError("\"\(SnapshotsSupport.quickBootName)\" is the emulator's Quick Boot snapshot. Pick another name.")
            }
            return CLISnapshotSaveAction(name: chosen)
        case "load":
            return CLISnapshotLoadAction(name: try name())
        case "delete":
            let chosen = try name()
            let allow = input.flag("--yes")
            if chosen == SnapshotsSupport.quickBootName && !allow {
                throw input.usageError(
                    "\"\(chosen)\" is the emulator's Quick Boot snapshot. Without it the next start is a slower cold boot. "
                        + "Add --yes to delete it anyway.")
            }
            return CLISnapshotDeleteAction(name: chosen, allowQuickBoot: allow)
        default:
            throw input.usageError("snapshot needs list, save, load or delete, not \"\(sub)\".")
        }
    }

    static let shake = CLICommandSpec(
        name: "shake",
        usage: ["shake", "shake dev-menu"],
        summary: "Shake the device, as if it were shaken in your hand.",
        details: [
            "iOS does what Simulator's Device > Shake does. Android swings the emulator's motion sensor, then puts it back.",
            "\"shake dev-menu\" on Android presses the Menu key, which opens React Native's dev menu even when",
            "the app ignores the motion sensor. On iOS it shakes, since a shake is what opens the menu there.",
        ]
    ) { input in
        try input.requireCount(0...1)
        guard let word = input.arguments.first else { return CLIShakeAction(devMenu: false) }
        guard word.lowercased() == "dev-menu" else {
            throw input.usageError("shake takes nothing or dev-menu, not \"\(word)\".")
        }
        return CLIShakeAction(devMenu: true)
    }

    static let biometrics = CLICommandSpec(
        name: "biometrics",
        usage: [
            "biometrics match|nomatch [face|touch]",
            "biometrics enroll|unenroll",
            "biometrics touch <finger 1-10>",
        ],
        summary: "Fake Face ID, Touch ID or a fingerprint.",
        details: [
            "iOS: match and nomatch show a matching or wrong face or finger; enroll and unenroll turn",
            "enrollment on or off. Face ID or Touch ID is guessed from the model unless you add face or touch.",
            "Android: touch taps the sensor with a finger number. Enroll a finger first in the emulator's",
            "Settings > Security > Fingerprint; another number then counts as a wrong finger.",
        ]
    ) { input in
        guard let sub = input.arguments.first?.lowercased() else {
            throw input.usageError("biometrics needs match, nomatch, enroll, unenroll or touch.")
        }
        let rest = Array(input.arguments.dropFirst())
        switch sub {
        case "match", "nomatch":
            try input.requireCount(0...1, of: rest)
            var kind: BiometricKind?
            if let word = rest.first {
                switch word.lowercased() {
                case "face", "faceid", "face-id": kind = .faceID
                case "touch", "touchid", "touch-id", "finger": kind = .touchID
                default: throw input.usageError("Pick face or touch, not \"\(word)\".")
                }
            }
            return CLIBiometricsAction(step: .match(sub == "match", kind))
        case "enroll", "unenroll":
            try input.requireCount(0...0, of: rest)
            return CLIBiometricsAction(step: .enroll(sub == "enroll"))
        case "touch":
            try input.requireCount(1...1, of: rest)
            guard let finger = Int(rest[0]) else {
                throw input.usageError("The finger number must be between 1 and 10, not \"\(rest[0])\".")
            }
            _ = try input.check { try BiometricsSupport.fingerTouch(finger) }
            return CLIBiometricsAction(step: .touch(finger))
        default:
            throw input.usageError("biometrics needs match, nomatch, enroll, unenroll or touch, not \"\(sub)\".")
        }
    }

    /// The word for each button on the command line, such as volume-up.
    static func buttonWord(_ button: HardwareButton) -> String {
        var word = ""
        for character in button.rawValue {
            if character.isUppercase { word += "-" + character.lowercased() } else { word.append(character) }
        }
        return word
    }

    static let button = CLICommandSpec(
        name: "button",
        usage: ["button <name>"],
        summary: "Press a hardware button, such as home, lock or volume-up.",
        details: [
            "Android: " + HardwareButtonsSupport.androidButtons.map(buttonWord).joined(separator: ", ") + ".",
            "iOS: " + HardwareButtonsSupport.iosButtons.map(buttonWord).joined(separator: ", ") + ".",
            "iOS has no command for these, so SimDeck clicks the Simulator app's menus for the simulator's",
            "window. That window must be open, and macOS asks once for Accessibility permission.",
        ]
    ) { input in
        try input.requireCount(1...1)
        let word = input.arguments[0].lowercased()
        guard let button = HardwareButton.allCases.first(where: { buttonWord($0) == word }) else {
            throw input.usageError("There's no button called \"\(input.arguments[0])\".")
        }
        return CLIButtonAction(button: button)
    }
}
