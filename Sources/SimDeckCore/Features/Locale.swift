import Foundation

/// Relaunches the target app in another language and region, such as Arabic (Egypt),
/// to check translations and right-to-left layouts without changing the whole device.
public protocol AppLocaleCapable: Sendable {
    /// Closes `app` and opens it again in `language` (such as `ar`, `en-GB` or `zh-Hans`).
    /// `region` (such as `EG`) replaces any region already in `language`; nil or empty keeps it.
    func relaunch(app: String, language: String, region: String?, on device: Device) async throws
    /// Closes `app` and opens it again in the device's own language.
    func resetAppLocale(app: String, on device: Device) async throws
}

// MARK: - Codes

/// A checked language code: a 2–3 letter language, an optional 4 letter script
/// and an optional region (2 letters or 3 digits), such as `ar-EG` or `zh-Hans-CN`.
public struct AppLocaleCode: Sendable, Equatable, Hashable {
    /// Lowercase, such as `ar`.
    public let language: String
    /// Title case, such as `Hans`.
    public let script: String?
    /// Uppercase letters or 3 digits, such as `EG` or `419`.
    public let region: String?

    public init(language: String, script: String? = nil, region: String? = nil) {
        self.language = language
        self.script = script
        self.region = region
    }

    /// Reads a code such as `ar-EG`, `ar_eg` or `zh-Hans-CN`, or throws a plain-words error.
    public static func parse(_ raw: String) throws -> AppLocaleCode {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            throw CommandError.invalidInput("Pick a language or type a code such as ar-EG.")
        }
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
            .flatMap { $0.split(separator: "_", omittingEmptySubsequences: false) }
            .map(String.init)
        guard (1...3).contains(parts.count), let first = parts.first, isLanguage(first) else {
            throw invalid(text)
        }
        var script: String?
        var region: String?
        var rest = parts.dropFirst()
        if let next = rest.first, isScript(next) {
            script = next.prefix(1).uppercased() + next.dropFirst().lowercased()
            rest = rest.dropFirst()
        }
        if let next = rest.first {
            guard isRegion(next) else { throw invalid(text) }
            region = next.uppercased()
            rest = rest.dropFirst()
        }
        guard rest.isEmpty else { throw invalid(text) }
        return AppLocaleCode(language: first.lowercased(), script: script, region: region)
    }

    /// `language` plus an optional separate region, which wins over a region inside `language`.
    public static func make(language: String, region: String?) throws -> AppLocaleCode {
        let code = try parse(language)
        let trimmed = region?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty else { return code }
        guard isRegion(trimmed) else {
            throw CommandError.invalidInput("\"\(trimmed)\" isn't a region code. Use 2 letters such as EG, or 3 digits such as 419.")
        }
        return AppLocaleCode(language: code.language, script: code.script, region: trimmed.uppercased())
    }

    /// BCP 47 form, such as `ar-EG` or `zh-Hans-CN`. Used for iOS AppleLanguages and Android.
    public var languageTag: String {
        [language, script, region].compactMap { $0 }.joined(separator: "-")
    }

    /// The format setting iOS calls AppleLocale, such as `ar_EG` or `zh_Hans_CN`,
    /// or nil when there's no region (the device's region then stays).
    public var appleLocale: String? {
        guard let region else { return nil }
        return [language, script, region].compactMap { $0 }.joined(separator: "_")
    }

    /// True for languages written right to left (Arabic, Hebrew, Persian, Urdu and others).
    public var isRightToLeft: Bool {
        if let script { return ["Arab", "Hebr", "Thaa", "Syrc", "Nkoo", "Adlm", "Rohg"].contains(script) }
        return ["ar", "he", "iw", "fa", "ur", "ps", "sd", "yi", "ji", "ug", "dv", "ckb", "ks", "syr"].contains(language)
    }

    private static func invalid(_ text: String) -> CommandError {
        .invalidInput("\"\(text)\" isn't a language code SimDeck understands. Use a code such as ar, ar-EG or zh-Hans-CN.")
    }

    private static func isLanguage(_ part: String) -> Bool {
        (2...3).contains(part.unicodeScalars.count) && part.unicodeScalars.allSatisfy(isASCIILetter)
    }

    private static func isScript(_ part: String) -> Bool {
        part.unicodeScalars.count == 4 && part.unicodeScalars.allSatisfy(isASCIILetter)
    }

    private static func isRegion(_ part: String) -> Bool {
        let scalars = part.unicodeScalars
        if scalars.count == 2 { return scalars.allSatisfy(isASCIILetter) }
        if scalars.count == 3 { return scalars.allSatisfy { $0 >= "0" && $0 <= "9" } }
        return false
    }

    private static func isASCIILetter(_ s: Unicode.Scalar) -> Bool {
        (s >= "a" && s <= "z") || (s >= "A" && s <= "Z")
    }
}

// MARK: - Presets

/// A ready-made language and region for the picker.
public struct AppLocalePreset: Sendable, Equatable, Hashable, Identifiable {
    public let name: String
    public let language: String
    public let region: String

    public init(name: String, language: String, region: String) {
        self.name = name
        self.language = language
        self.region = region
    }

    /// Such as `ar-EG`.
    public var id: String { code.languageTag }
    public var code: AppLocaleCode {
        // Presets are fixed and valid; tests check each one parses.
        (try? AppLocaleCode.make(language: language, region: region)) ?? AppLocaleCode(language: language, region: region)
    }
    public var isRightToLeft: Bool { code.isRightToLeft }

    public static let all: [AppLocalePreset] = [
        AppLocalePreset(name: "Arabic (Egypt)", language: "ar", region: "EG"),
        AppLocalePreset(name: "Arabic (Saudi Arabia)", language: "ar", region: "SA"),
        AppLocalePreset(name: "English (US)", language: "en", region: "US"),
        AppLocalePreset(name: "English (UK)", language: "en", region: "GB"),
        AppLocalePreset(name: "French (France)", language: "fr", region: "FR"),
        AppLocalePreset(name: "German (Germany)", language: "de", region: "DE"),
        AppLocalePreset(name: "Spanish (Spain)", language: "es", region: "ES"),
        AppLocalePreset(name: "Hebrew (Israel)", language: "he", region: "IL"),
        AppLocalePreset(name: "Urdu (Pakistan)", language: "ur", region: "PK"),
        AppLocalePreset(name: "Japanese (Japan)", language: "ja", region: "JP"),
        AppLocalePreset(name: "Chinese, Simplified (China)", language: "zh-Hans", region: "CN"),
        AppLocalePreset(name: "Hindi (India)", language: "hi", region: "IN"),
    ]
}

// MARK: - Command building

public enum AppLocaleCommands {
    /// Android 13 (API 33) added per-app languages (`cmd locale set-app-locales`).
    public static let minimumAndroidAPI = 33

    /// Arguments after `simctl launch <udid> <bundle>`. iOS reads `-Key value` launch
    /// arguments into the app's settings for this launch only.
    /// AppleLanguages is a one-item list in property list form, such as `(ar-EG)`; the tag
    /// only has letters, digits and `-`, which need no quotes there.
    public static func iosLaunchArguments(_ code: AppLocaleCode) -> [String] {
        var arguments = ["-AppleLanguages", "(\(code.languageTag))"]
        if let locale = code.appleLocale {
            arguments += ["-AppleLocale", locale]
        }
        return arguments
    }

    /// `cmd locale set-app-locales '<pkg>' --locales '<tag>'`, or without `--locales`
    /// to go back to the device language. `--locales` must come last: Android reads
    /// its value without consuming it.
    public static func androidSetLine(package: String, code: AppLocaleCode?) -> String {
        var line = "cmd locale set-app-locales \(AndroidShell.quote(package))"
        if let code {
            line += " --locales \(AndroidShell.quote(code.languageTag))"
        }
        return line
    }

    /// Finds the app's launcher screen, such as `com.example/.MainActivity`.
    public static func androidResolveLine(package: String) -> String {
        "cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.LAUNCHER \(AndroidShell.quote(package))"
    }

    /// The component on the last line of `resolve-activity --brief`, or nil when there's none.
    public static func parseResolvedActivity(_ output: String) -> String? {
        let lines = output.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard let last = lines.last, last.contains("/"), !last.contains(" ") else { return nil }
        let allowed = last.unicodeScalars.allSatisfy { s in
            (s >= "a" && s <= "z") || (s >= "A" && s <= "Z") || (s >= "0" && s <= "9")
                || s == "." || s == "_" || s == "/" || s == "$"
        }
        return allowed ? last : nil
    }

    /// Android tools often print an error and still exit with 0, so look at how lines start.
    /// Only line starts count, so a screen named `ErrorActivity` in "Starting: Intent {...}" doesn't.
    static func androidOutputLooksLikeError(_ text: String) -> Bool {
        let prefixes = ["error", "exception", "java.lang.", "unknown package", "failure", "securityexception"]
        return text.split(whereSeparator: \.isNewline).contains { line in
            let lower = line.trimmingCharacters(in: .whitespaces).lowercased()
            return prefixes.contains { lower.hasPrefix($0) }
        }
    }
}

// MARK: - iOS

extension IOSSimulatorController: AppLocaleCapable {
    public func relaunch(app: String, language: String, region: String?, on device: Device) async throws {
        let code = try AppLocaleCode.make(language: language, region: region)
        try requireBundleID(app)
        try await launchFresh(app: app, on: device, extra: AppLocaleCommands.iosLaunchArguments(code))
    }

    public func resetAppLocale(app: String, on device: Device) async throws {
        try requireBundleID(app)
        // Launch arguments only last for one launch, so a plain launch is the device language again.
        try await launchFresh(app: app, on: device, extra: [])
    }

    private func requireBundleID(_ app: String) throws {
        guard AppIdentifier.isValidBundleID(app) else {
            throw CommandError.invalidInput("\"\(app)\" doesn't look like a valid iOS bundle ID.")
        }
    }

    private func launchFresh(app: String, on device: Device, extra: [String]) async throws {
        // Closing fails when the app isn't running; that's fine.
        _ = try? await runner.run(simctl(["terminate", device.id, app]))
        do {
            try await runner.runChecked(simctl(["launch", device.id, app] + extra))
        } catch CommandError.failed(let command, let exitCode, let message) {
            let lower = message.lowercased()
            if lower.contains("not installed") || lower.contains("found nothing") || lower.contains("fbsopenapplicationerrordomain") {
                throw CommandError.failed(command: command, exitCode: exitCode,
                                          message: "Couldn't open \(app). Is it installed on this simulator?")
            }
            throw CommandError.failed(command: command, exitCode: exitCode, message: message)
        }
    }
}

// MARK: - Android

extension AndroidEmulatorController: AppLocaleCapable {
    public func relaunch(app: String, language: String, region: String?, on device: Device) async throws {
        let code = try AppLocaleCode.make(language: language, region: region)
        try await setAppLocale(app: app, code: code, on: device)
    }

    public func resetAppLocale(app: String, on device: Device) async throws {
        try await setAppLocale(app: app, code: nil, on: device)
    }

    private func setAppLocale(app: String, code: AppLocaleCode?, on device: Device) async throws {
        guard AppIdentifier.isValidPackageName(app) else {
            throw CommandError.invalidInput("\"\(app)\" doesn't look like a valid Android package name.")
        }
        let apiLevel: Int
        if let known = device.apiLevel {
            apiLevel = known
        } else {
            apiLevel = try await appLocaleAPILevel(device.id)
        }
        guard apiLevel >= AppLocaleCommands.minimumAndroidAPI else {
            throw CommandError.unsupported(
                "Changing one app's language needs Android 13 (API 33) or newer. This emulator runs API \(apiLevel); "
                    + "change its whole language in the Settings app instead.")
        }
        let setLine = AppLocaleCommands.androidSetLine(package: app, code: code)
        let result = try await runner.runChecked(shell(device.id, setLine))
        let output = result.stdoutText + result.stderrText
        if AppLocaleCommands.androidOutputLooksLikeError(output) {
            throw CommandError.failed(command: shell(device.id, setLine).description, exitCode: result.exitCode,
                                      message: "Android didn't change the language of \(app). Is it installed on this emulator?")
        }
        try await runner.runChecked(shell(device.id, "am force-stop \(AndroidShell.quote(app))"))
        try await appLocaleStart(app: app, serial: device.id)
    }

    /// Opens the app's launcher screen with `am start -n`. This is used rather than
    /// `monkey`, because apps see monkey launches as test runs (`isUserAMonkey`)
    /// and monkey can't tell apart "no launcher screen" from other failures.
    private func appLocaleStart(app: String, serial: String) async throws {
        let resolved = try await runner.runChecked(shell(serial, AppLocaleCommands.androidResolveLine(package: app)))
        guard let component = AppLocaleCommands.parseResolvedActivity(resolved.stdoutText) else {
            throw CommandError.invalidOutput(
                "The language was changed, but \(app) has no launcher screen to open. Open it yourself on the emulator.")
        }
        let startLine = "am start -n \(AndroidShell.quote(component))"
        let started = try await runner.runChecked(shell(serial, startLine))
        if AppLocaleCommands.androidOutputLooksLikeError(started.stdoutText + started.stderrText) {
            throw CommandError.failed(command: shell(serial, startLine).description, exitCode: started.exitCode,
                                      message: "The language was changed, but \(app) didn't open. Open it yourself on the emulator.")
        }
    }

    private func appLocaleAPILevel(_ serial: String) async throws -> Int {
        let result = try await runner.runChecked(shell(serial, "getprop ro.build.version.sdk"))
        guard let level = Int(result.stdoutText.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw CommandError.invalidOutput("Couldn't read this emulator's Android version.")
        }
        return level
    }
}
