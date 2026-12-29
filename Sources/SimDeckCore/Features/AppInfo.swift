import Foundation

/// Shows facts about the target app (name, version, id, data folder) and finds the files
/// where it keeps UserDefaults (iOS) or SharedPreferences (Android).
public protocol AppInfoCapable: Sendable {
    /// Name, version, build, id and data folder of an installed app.
    func appInfo(app: String, on device: Device) async throws -> AppInfoDetails
    /// The app's UserDefaults or SharedPreferences files. Empty when it hasn't saved any yet.
    func preferencesFiles(app: String, on device: Device) async throws -> [AppInfoPreferencesFile]
    /// The bytes of one file that `preferencesFiles` listed.
    func preferencesFileContents(_ file: AppInfoPreferencesFile, app: String, on device: Device) async throws -> Data
}

/// What SimDeck found out about an installed app.
public struct AppInfoDetails: Sendable, Equatable {
    public var platform: DevicePlatform
    /// The bundle ID or package name.
    public var app: String
    /// The name shown under the icon, when the platform tells (iOS only).
    public var name: String?
    /// The version people see, such as "1.4.2".
    public var version: String?
    /// The build number, such as "42".
    public var build: String?
    /// Where the app keeps its files. On iOS a folder on this Mac, on Android a path on the emulator.
    public var dataFolder: String?
    /// Where the installed app itself lives (the .app bundle on iOS, the APK folder on Android).
    public var appLocation: String?
    /// The lowest OS the app runs on: MinimumOSVersion on iOS, minSdk on Android.
    public var minimumOS: String?
    /// Android only: the API level the app targets.
    public var targetSDK: String?
    /// Android only: when the app was first installed, as the emulator prints it.
    public var installedAt: String?
    /// Android only: when the app was last updated, as the emulator prints it.
    public var updatedAt: String?
    /// Android only: whether it's a debug build. Only debug builds let SimDeck read their SharedPreferences.
    public var isDebuggable: Bool?
    /// iOS only: app group IDs and the folders on this Mac where they live.
    public var groupContainers: [String: String]

    public init(
        platform: DevicePlatform, app: String, name: String? = nil, version: String? = nil, build: String? = nil,
        dataFolder: String? = nil, appLocation: String? = nil, minimumOS: String? = nil, targetSDK: String? = nil,
        installedAt: String? = nil, updatedAt: String? = nil, isDebuggable: Bool? = nil,
        groupContainers: [String: String] = [:]
    ) {
        self.platform = platform
        self.app = app
        self.name = name
        self.version = version
        self.build = build
        self.dataFolder = dataFolder
        self.appLocation = appLocation
        self.minimumOS = minimumOS
        self.targetSDK = targetSDK
        self.installedAt = installedAt
        self.updatedAt = updatedAt
        self.isDebuggable = isDebuggable
        self.groupContainers = groupContainers
    }

    /// "1.4.2 (42)", "1.4.2", "(42)", or nil when neither is known.
    public var versionLabel: String? {
        switch (version, build) {
        case let (version?, build?) where version != build: return "\(version) (\(build))"
        case let (version?, _): return version
        case let (nil, build?): return "(\(build))"
        default: return nil
        }
    }

    /// True when the data folder is on this Mac, so Finder can open it (iOS).
    public var dataFolderIsOnMac: Bool { platform == .ios }
}

/// One UserDefaults (.plist) or SharedPreferences (.xml) file.
public struct AppInfoPreferencesFile: Sendable, Equatable, Hashable, Identifiable {
    /// The file name, such as "com.example.App.plist" or "settings.xml".
    public var name: String
    /// Extra words shown under the name, such as which app group it belongs to.
    public var detail: String?
    /// True for the app's own standard file (`UserDefaults.standard` on iOS).
    public var isMain: Bool
    /// iOS: the file on this Mac, which can be opened directly.
    public var macURL: URL?
    /// Android: the path inside the app's data folder, such as "shared_prefs/settings.xml".
    public var devicePath: String?

    public init(name: String, detail: String? = nil, isMain: Bool = false, macURL: URL? = nil, devicePath: String? = nil) {
        self.name = name
        self.detail = detail
        self.isMain = isMain
        self.macURL = macURL
        self.devicePath = devicePath
    }

    public var id: String { macURL?.path ?? devicePath ?? name }
}

// MARK: - File access (injectable for tests)

/// The few file reads the iOS side needs.
public protocol AppInfoFileAccess: Sendable {
    /// The top-level string values of a binary or XML property list, or nil when it can't be read.
    func stringValues(ofPlistAt url: URL) -> [String: String]?
    /// Names of the items in a folder, or nil when the folder doesn't exist.
    func fileNames(inDirectory url: URL) -> [String]?
    func contents(of url: URL) throws -> Data
}

/// `AppInfoFileAccess` backed by the real file system.
public struct AppInfoLocalFiles: AppInfoFileAccess {
    public init() {}

    public func stringValues(ofPlistAt url: URL) -> [String: String]? {
        guard let data = try? Data(contentsOf: url),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dictionary = plist as? [String: Any]
        else { return nil }
        return dictionary.compactMapValues { $0 as? String }
    }

    public func fileNames(inDirectory url: URL) -> [String]? {
        try? FileManager.default.contentsOfDirectory(atPath: url.path)
    }

    public func contents(of url: URL) throws -> Data {
        do {
            return try Data(contentsOf: url)
        } catch {
            throw CommandError.invalidOutput("Couldn't read \(url.lastPathComponent). It may have just been deleted.")
        }
    }
}

// MARK: - Old-style property lists (simctl appinfo)

/// A value in an old-style (OpenStep/NeXTSTEP) property list.
public enum AppInfoPlistValue: Sendable, Equatable {
    case string(String)
    case array([AppInfoPlistValue])
    case dictionary([String: AppInfoPlistValue])

    public var string: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    public var dictionary: [String: AppInfoPlistValue]? {
        if case .dictionary(let value) = self { return value }
        return nil
    }
}

/// Reads the old-style property list `simctl appinfo` prints:
/// `{ Key = value; Other = "quoted \"text\""; List = ( a, b ); }`.
/// Written by hand so it behaves the same on macOS and Linux.
public struct AppInfoOpenStepParser {
    private let scalars: [Unicode.Scalar]
    private var index = 0

    /// Parses text that starts with a dictionary (anything before the first `{` is skipped).
    public static func parseDictionary(_ text: String) throws -> [String: AppInfoPlistValue] {
        var parser = AppInfoOpenStepParser(text)
        parser.skipToFirstBrace()
        guard case .dictionary(let dictionary) = try parser.parseValue() else {
            throw CommandError.invalidOutput("simctl printed app info SimDeck couldn't read.")
        }
        return dictionary
    }

    init(_ text: String) {
        scalars = Array(text.unicodeScalars)
    }

    private var isAtEnd: Bool { index >= scalars.count }
    private var current: Unicode.Scalar? { isAtEnd ? nil : scalars[index] }

    private mutating func skipToFirstBrace() {
        while let c = current, c != "{" { index += 1 }
    }

    private static func unreadable() -> CommandError {
        CommandError.invalidOutput("simctl printed app info SimDeck couldn't read.")
    }

    private mutating func skipWhitespaceAndComments() {
        while let c = current {
            if c == " " || c == "\t" || c == "\n" || c == "\r" {
                index += 1
            } else if c == "/", index + 1 < scalars.count, scalars[index + 1] == "/" {
                while let d = current, d != "\n" { index += 1 }
            } else if c == "/", index + 1 < scalars.count, scalars[index + 1] == "*" {
                index += 2
                while index + 1 < scalars.count, !(scalars[index] == "*" && scalars[index + 1] == "/") { index += 1 }
                index = min(index + 2, scalars.count)
            } else {
                return
            }
        }
    }

    private mutating func expect(_ scalar: Unicode.Scalar) throws {
        skipWhitespaceAndComments()
        guard current == scalar else { throw Self.unreadable() }
        index += 1
    }

    mutating func parseValue() throws -> AppInfoPlistValue {
        skipWhitespaceAndComments()
        guard let c = current else { throw Self.unreadable() }
        switch c {
        case "{": return .dictionary(try parseDictionaryBody())
        case "(": return .array(try parseArrayBody())
        case "\"": return .string(try parseQuoted())
        case "<": return .string(try parseData())
        default: return .string(try parseUnquoted())
        }
    }

    private mutating func parseDictionaryBody() throws -> [String: AppInfoPlistValue] {
        try expect("{")
        var result: [String: AppInfoPlistValue] = [:]
        while true {
            skipWhitespaceAndComments()
            if current == "}" { index += 1; return result }
            guard case .string(let key) = try parseValue() else { throw Self.unreadable() }
            try expect("=")
            let value = try parseValue()
            try expect(";")
            if result[key] == nil { result[key] = value }
        }
    }

    private mutating func parseArrayBody() throws -> [AppInfoPlistValue] {
        try expect("(")
        var result: [AppInfoPlistValue] = []
        while true {
            skipWhitespaceAndComments()
            if current == ")" { index += 1; return result }
            result.append(try parseValue())
            skipWhitespaceAndComments()
            if current == "," { index += 1 } else if current != ")" { throw Self.unreadable() }
        }
    }

    private static func isUnquotedCharacter(_ c: Unicode.Scalar) -> Bool {
        (c >= "a" && c <= "z") || (c >= "A" && c <= "Z") || (c >= "0" && c <= "9")
            || "_$+/:.-".unicodeScalars.contains(c)
    }

    private mutating func parseUnquoted() throws -> String {
        let start = index
        while let c = current, Self.isUnquotedCharacter(c) { index += 1 }
        guard index > start else { throw Self.unreadable() }
        return String(String.UnicodeScalarView(scalars[start..<index]))
    }

    private mutating func parseData() throws -> String {
        let start = index
        while let c = current, c != ">" { index += 1 }
        guard current == ">" else { throw Self.unreadable() }
        index += 1
        return String(String.UnicodeScalarView(scalars[start..<index]))
    }

    private mutating func parseQuoted() throws -> String {
        index += 1  // opening quote
        var units: [UInt16] = []
        func append(_ scalar: Unicode.Scalar) { units.append(contentsOf: Array(String(scalar).utf16)) }
        while let c = current {
            index += 1
            if c == "\"" {
                return String(decoding: units, as: UTF16.self)
            }
            guard c == "\\" else { append(c); continue }
            guard let escaped = current else { break }
            index += 1
            switch escaped {
            case "n": append("\n")
            case "t": append("\t")
            case "r": append("\r")
            case "U", "u":
                var value: UInt16 = 0
                var digits = 0
                while digits < 4, let h = current, let v = Self.hexValue(h) {
                    value = value * 16 + v
                    index += 1
                    digits += 1
                }
                // UTF-16 units; surrogate pairs come as two escapes and join up when decoded.
                if digits == 0 { append(escaped) } else { units.append(value) }
            case "0"..."7":
                var value = UInt32(escaped.value - 48)
                var digits = 1
                while digits < 3, let o = current, o >= "0", o <= "7" {
                    value = value * 8 + (o.value - 48)
                    index += 1
                    digits += 1
                }
                if let scalar = Unicode.Scalar(value) { append(scalar) }
            default:
                append(escaped)  // \" \\ and anything else stand for themselves
            }
        }
        throw Self.unreadable()
    }

    private static func hexValue(_ c: Unicode.Scalar) -> UInt16? {
        switch c {
        case "0"..."9": return UInt16(c.value - 48)
        case "a"..."f": return UInt16(c.value - 87)
        case "A"..."F": return UInt16(c.value - 55)
        default: return nil
        }
    }
}

// MARK: - Android dumpsys

/// Reads the block about one package from `dumpsys package <name>`.
public enum AppInfoDumpsysParser {
    /// `key=value` facts from the package's own block. The first value of each key wins,
    /// so the main user's lines beat later users' and the hidden system copy is ignored.
    /// Returns nil when the output has no block for the package (it isn't installed).
    public static func packageFields(_ output: String, package: String) -> [String: String]? {
        let lines = output.components(separatedBy: "\n").map { $0.replacingOccurrences(of: "\r", with: "") }
        guard let start = lines.firstIndex(where: {
            $0.trimmingCharacters(in: .whitespaces).hasPrefix("Package [\(package)]")
        }) else { return nil }
        let blockIndent = indent(of: lines[start])
        var fields: [String: String] = [:]
        for line in lines[(start + 1)...] {
            if line.trimmingCharacters(in: .whitespaces).isEmpty { continue }
            if indent(of: line) <= blockIndent { break }
            for (key, value) in pairs(in: line) where fields[key] == nil {
                fields[key] = value
            }
        }
        return fields
    }

    /// Splits a line such as `versionCode=42 minSdk=24 targetSdk=34` or
    /// `firstInstallTime=2026-12-20 09:00:00` into pairs. A value runs on until the next word
    /// that holds an `=`, so dates and `flags=[ A B ]` stay whole.
    static func pairs(in line: String) -> [(String, String)] {
        var result: [(String, String)] = []
        var key: String?
        var words: [Substring] = []
        func flush() {
            if let key { result.append((key, words.joined(separator: " "))) }
        }
        for word in line.split(whereSeparator: { $0 == " " || $0 == "\t" }) {
            if let equals = word.firstIndex(of: "="), equals != word.startIndex {
                flush()
                key = String(word[..<equals])
                let rest = word[word.index(after: equals)...]
                words = rest.isEmpty ? [] : [rest]
            } else if key != nil {
                words.append(word)
            }
        }
        flush()
        return result
    }

    private static func indent(of line: String) -> Int {
        line.prefix { $0 == " " || $0 == "\t" }.count
    }

    /// Builds the app's details from its dumpsys fields.
    public static func details(_ fields: [String: String], package: String) -> AppInfoDetails {
        func value(_ key: String) -> String? {
            guard let raw = fields[key]?.trimmingCharacters(in: .whitespaces), !raw.isEmpty, raw != "null" else { return nil }
            return raw
        }
        var debuggable: Bool?
        if let flags = value("flags") ?? value("pkgFlags") {
            debuggable = flags.split(whereSeparator: { $0 == " " || $0 == "[" || $0 == "]" }).contains("DEBUGGABLE")
        }
        return AppInfoDetails(
            platform: .android,
            app: package,
            version: value("versionName"),
            build: value("versionCode"),
            dataFolder: value("dataDir") ?? "/data/user/0/\(package)",
            appLocation: value("codePath"),
            minimumOS: value("minSdk").map { "API \($0)" },
            targetSDK: value("targetSdk").map { "API \($0)" },
            installedAt: value("firstInstallTime"),
            updatedAt: value("lastUpdateTime"),
            isDebuggable: debuggable)
    }
}

// MARK: - Preferences file names and copies

public enum AppInfoPreferencesName {
    /// SharedPreferences file names SimDeck will put into a device command:
    /// letters, digits, `_`, `.` and `-` only, not starting with a dot, ending in `.xml`.
    public static func isValidSharedPreferencesName(_ name: String) -> Bool {
        guard name.count > 4, name.count <= 255, name.hasSuffix(".xml"), !name.hasPrefix(".") else { return false }
        return name.unicodeScalars.allSatisfy { s in
            (s >= "a" && s <= "z") || (s >= "A" && s <= "Z") || (s >= "0" && s <= "9")
                || s == "_" || s == "." || s == "-"
        }
    }
}

/// Saves a copy of an emulator's preferences file on this Mac so it can be opened.
public enum AppInfoPreferencesCopy {
    /// Writes `data` to `<base>/<app>/<fileName>`, replacing an older copy. Returns the file's URL.
    public static func save(_ data: Data, fileName: String, app: String, under base: URL) throws -> URL {
        guard AppInfoPreferencesName.isValidSharedPreferencesName(fileName) else {
            throw CommandError.invalidInput("\"\(fileName)\" isn't a SharedPreferences file name SimDeck can use.")
        }
        guard AppIdentifier.isValidPackageName(app) else {
            throw CommandError.invalidInput("\"\(app)\" doesn't look like a valid Android package name.")
        }
        let folder = base.appendingPathComponent(app, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(fileName)
        try data.write(to: file, options: .atomic)
        return file
    }
}

// MARK: - iOS

extension IOSSimulatorController: AppInfoCapable {
    public func appInfo(app: String, on device: Device) async throws -> AppInfoDetails {
        try await appInfo(app: app, on: device, files: AppInfoLocalFiles())
    }

    public func preferencesFiles(app: String, on device: Device) async throws -> [AppInfoPreferencesFile] {
        try await preferencesFiles(app: app, on: device, files: AppInfoLocalFiles())
    }

    public func preferencesFileContents(_ file: AppInfoPreferencesFile, app: String, on device: Device) async throws -> Data {
        guard let url = file.macURL else {
            throw CommandError.invalidInput("SimDeck doesn't know where \(file.name) is.")
        }
        return try AppInfoLocalFiles().contents(of: url)
    }

    /// Same as `appInfo(app:on:)`, reading files through `files`.
    public func appInfo(app: String, on device: Device, files: any AppInfoFileAccess) async throws -> AppInfoDetails {
        let info = try await appInfoDictionary(app: app, on: device)
        let appPath = try await appInfoPath(info, key: "Path", urlKey: "Bundle", app: app, container: "app", on: device)
        let dataPath = try await appInfoPath(info, key: nil, urlKey: "DataContainer", app: app, container: "data", on: device)
        let plist = appPath.flatMap { files.stringValues(ofPlistAt: URL(fileURLWithPath: $0).appendingPathComponent("Info.plist")) } ?? [:]

        func first(_ key: String) -> String? {
            let value = info[key]?.string ?? plist[key]
            return value.flatMap { $0.isEmpty ? nil : $0 }
        }
        return AppInfoDetails(
            platform: .ios,
            app: app,
            name: first("CFBundleDisplayName") ?? first("CFBundleName"),
            version: plist["CFBundleShortVersionString"] ?? first("CFBundleShortVersionString"),
            build: first("CFBundleVersion"),
            dataFolder: dataPath,
            appLocation: appPath,
            minimumOS: plist["MinimumOSVersion"].map { "iOS \($0)" },
            groupContainers: Self.appInfoGroups(info))
    }

    /// Same as `preferencesFiles(app:on:)`, reading folders through `files`.
    public func preferencesFiles(app: String, on device: Device, files: any AppInfoFileAccess) async throws -> [AppInfoPreferencesFile] {
        let info = try await appInfoDictionary(app: app, on: device)
        guard let dataPath = try await appInfoPath(info, key: nil, urlKey: "DataContainer", app: app, container: "data", on: device) else {
            throw CommandError.invalidOutput("The simulator didn't say where \(app) keeps its data.")
        }
        let mainName = "\(app).plist"
        var result = Self.appInfoPlists(in: URL(fileURLWithPath: dataPath), files: files, detail: nil, mainName: mainName)
        for (group, path) in Self.appInfoGroups(info).sorted(by: { $0.key < $1.key }) {
            result += Self.appInfoPlists(in: URL(fileURLWithPath: path), files: files, detail: "App group \(group)", mainName: nil)
        }
        return result
    }

    private func appInfoDictionary(app: String, on device: Device) async throws -> [String: AppInfoPlistValue] {
        guard AppIdentifier.isValidBundleID(app) else {
            throw CommandError.invalidInput("\"\(app)\" doesn't look like a valid iOS bundle ID.")
        }
        let result = try await runner.runChecked(simctl(["appinfo", device.id, app]))
        let text = result.stdoutText
        let dictionary = text.contains("{") ? try AppInfoOpenStepParser.parseDictionary(text) : [:]
        guard dictionary["CFBundleIdentifier"] != nil || dictionary["Path"] != nil || dictionary["Bundle"] != nil else {
            throw CommandError.invalidInput("\(app) isn't installed on this simulator.")
        }
        return dictionary
    }

    /// A folder from appinfo (a plain path under `key`, or a file URL under `urlKey`),
    /// or from `simctl get_app_container` when appinfo didn't say.
    private func appInfoPath(
        _ info: [String: AppInfoPlistValue], key: String?, urlKey: String, app: String, container: String, on device: Device
    ) async throws -> String? {
        if let key, let path = info[key]?.string, path.hasPrefix("/") {
            return Self.appInfoTrimmedPath(path)
        }
        if let raw = info[urlKey]?.string, let path = Self.appInfoPath(fromFileURL: raw) {
            return path
        }
        let result = try await runner.run(simctl(["get_app_container", device.id, app, container]))
        let path = result.stdoutText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard result.succeeded, path.hasPrefix("/") else { return nil }
        return Self.appInfoTrimmedPath(path)
    }

    static func appInfoPath(fromFileURL raw: String) -> String? {
        if raw.hasPrefix("/") { return appInfoTrimmedPath(raw) }
        guard let url = URL(string: raw), url.isFileURL, !url.path.isEmpty else { return nil }
        return appInfoTrimmedPath(url.path)
    }

    private static func appInfoTrimmedPath(_ path: String) -> String {
        var path = path
        while path.count > 1, path.hasSuffix("/") { path.removeLast() }
        return path
    }

    static func appInfoGroups(_ info: [String: AppInfoPlistValue]) -> [String: String] {
        guard let groups = info["GroupContainers"]?.dictionary else { return [:] }
        return groups.compactMapValues { value in value.string.flatMap { appInfoPath(fromFileURL: $0) } }
    }

    /// The .plist files in `<container>/Library/Preferences`, the app's own one first.
    private static func appInfoPlists(
        in container: URL, files: any AppInfoFileAccess, detail: String?, mainName: String?
    ) -> [AppInfoPreferencesFile] {
        let folder = container.appendingPathComponent("Library/Preferences", isDirectory: true)
        let names = (files.fileNames(inDirectory: folder) ?? [])
            .filter { $0.hasSuffix(".plist") && !$0.hasPrefix(".") }
            .sorted { lhs, rhs in
                if (lhs == mainName) != (rhs == mainName) { return lhs == mainName }
                return lhs.localizedStandardCompare(rhs) == .orderedAscending
            }
        return names.map { name in
            AppInfoPreferencesFile(
                name: name, detail: detail, isMain: name == mainName,
                macURL: folder.appendingPathComponent(name))
        }
    }
}

// MARK: - Android

extension AndroidEmulatorController: AppInfoCapable {
    public func appInfo(app: String, on device: Device) async throws -> AppInfoDetails {
        let package = try appInfoValidPackage(app)
        let result = try await runner.runChecked(shell(device.id, "dumpsys package \(AndroidShell.quote(package))"))
        guard let fields = AppInfoDumpsysParser.packageFields(result.stdoutText, package: package) else {
            throw CommandError.invalidInput("\(package) isn't installed on this emulator.")
        }
        return AppInfoDumpsysParser.details(fields, package: package)
    }

    public func preferencesFiles(app: String, on device: Device) async throws -> [AppInfoPreferencesFile] {
        let package = try appInfoValidPackage(app)
        let result = try await runner.run(shell(device.id, "run-as \(AndroidShell.quote(package)) ls -1 shared_prefs"))
        let text = result.stdoutText + "\n" + result.stderrText
        if let problem = Self.appInfoRunAsProblem(text, package: package) { throw problem }
        if text.contains("No such file or directory") { return [] }
        guard result.succeeded else {
            throw CommandError.failed(
                command: "run-as \(package) ls shared_prefs", exitCode: result.exitCode,
                message: CommandError.bestMessage(stderr: result.stderrText, stdout: result.stdoutText))
        }
        return result.stdoutText
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter(AppInfoPreferencesName.isValidSharedPreferencesName)
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .map { AppInfoPreferencesFile(name: $0, devicePath: "shared_prefs/\($0)") }
    }

    public func preferencesFileContents(_ file: AppInfoPreferencesFile, app: String, on device: Device) async throws -> Data {
        let package = try appInfoValidPackage(app)
        guard AppInfoPreferencesName.isValidSharedPreferencesName(file.name), file.devicePath == "shared_prefs/\(file.name)" else {
            throw CommandError.invalidInput("\"\(file.name)\" isn't a SharedPreferences file name SimDeck can use.")
        }
        let path = "shared_prefs/\(file.name)"
        let result = try await runner.run(shell(device.id, "run-as \(AndroidShell.quote(package)) cat \(AndroidShell.quote(path))"))
        if let problem = Self.appInfoRunAsProblem(result.stdoutText + "\n" + result.stderrText, package: package) {
            throw problem
        }
        // Older adb versions report success even when the command failed, so also check
        // that what came back looks like a SharedPreferences XML file.
        let start = result.stdoutText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard result.succeeded, start.hasPrefix("<") else {
            let message = CommandError.bestMessage(stderr: result.stderrText, stdout: result.stdoutText)
            throw CommandError.invalidOutput(
                message.isEmpty ? "Couldn't read \(file.name) from the emulator." : "Couldn't read \(file.name): \(message)")
        }
        return result.stdout
    }

    private func appInfoValidPackage(_ app: String) throws -> String {
        guard AppIdentifier.isValidPackageName(app) else {
            throw CommandError.invalidInput("\"\(app)\" doesn't look like a valid Android package name.")
        }
        return app
    }

    /// Turns run-as's complaints into plain words.
    static func appInfoRunAsProblem(_ text: String, package: String) -> CommandError? {
        let lower = text.lowercased()
        if lower.contains("not debuggable") {
            return .unsupported(
                "\(package) is a release build, and Android only lets other tools read the SharedPreferences of debug builds. "
                    + "Install a debug build to see them.")
        }
        if lower.contains("unknown package") || lower.contains("is unknown") {
            return .invalidInput("\(package) isn't installed on this emulator.")
        }
        if lower.contains("run-as:") {
            let line = text.split(whereSeparator: \.isNewline).first { $0.lowercased().contains("run-as:") }
            return .failed(command: "run-as \(package)", exitCode: 1, message: line.map(String.init) ?? "run-as failed.")
        }
        return nil
    }
}
