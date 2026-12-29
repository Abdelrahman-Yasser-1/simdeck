import Foundation

/// Installs an app file dropped on the panel (.app or .ipa on iOS, .apk on Android),
/// then launches or uninstalls the app it put on the device.
public protocol InstallCapable: Sendable {
    /// Installs the file on the device and says which app it was, when SimDeck can tell.
    func install(fileAt url: URL, on device: Device) async throws -> InstallResult
    /// Opens an installed app by its bundle ID or package name.
    func launchInstalledApp(_ app: String, on device: Device) async throws
    /// Removes an installed app and everything it saved.
    func uninstallApp(_ app: String, on device: Device) async throws
}

/// What an install put on the device.
public struct InstallResult: Sendable, Equatable {
    public var kind: InstallFileKind
    /// The bundle ID or package name, or nil when SimDeck couldn't tell.
    public var appIdentifier: String?
    /// The name shown under the icon (iOS), when the app's Info.plist has one.
    public var appName: String?

    public init(kind: InstallFileKind, appIdentifier: String?, appName: String? = nil) {
        self.kind = kind
        self.appIdentifier = appIdentifier
        self.appName = appName
    }
}

/// The kinds of file SimDeck can install.
public enum InstallFileKind: String, Sendable, Equatable, CaseIterable {
    /// A simulator build folder, such as `Build/Products/Debug-iphonesimulator/MyApp.app`.
    case app
    /// A zipped iOS app. Only simulator builds can go on a simulator.
    case ipa
    /// An Android app package.
    case apk

    public var platform: DevicePlatform {
        switch self {
        case .app, .ipa: return .ios
        case .apk: return .android
        }
    }

    /// File name extensions SimDeck accepts for a platform, for drop zones and file pickers.
    public static func extensions(for platform: DevicePlatform) -> [String] {
        allCases.filter { $0.platform == platform }.map(\.rawValue)
    }

    /// Works out what a file is from its extension, after checking that it exists.
    /// Throws a plain-words reason for files SimDeck can't install, such as an .aab.
    public static func detect(_ url: URL, fileManager: FileManager = .default) throws -> InstallFileKind {
        let name = url.lastPathComponent
        var isDirectory: ObjCBool = false
        guard url.isFileURL, fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            throw CommandError.invalidInput("\"\(name)\" wasn't found. It may have been moved or deleted.")
        }
        switch url.pathExtension.lowercased() {
        case "app":
            guard isDirectory.boolValue else {
                throw CommandError.invalidInput("\"\(name)\" isn't a real app bundle (it's a file, not a folder).")
            }
            return .app
        case "ipa":
            guard !isDirectory.boolValue else {
                throw CommandError.invalidInput("\"\(name)\" is a folder, not an .ipa file.")
            }
            return .ipa
        case "apk":
            guard !isDirectory.boolValue else {
                throw CommandError.invalidInput("\"\(name)\" is a folder, not an .apk file.")
            }
            return .apk
        case "aab":
            throw CommandError.unsupported(
                "An .aab file is a bundle for Google Play and can't be installed directly. "
                    + "Build an APK instead (Android Studio: Build > Build APK), or turn the bundle into APKs with bundletool.")
        case "xcarchive":
            throw CommandError.unsupported(
                "An .xcarchive holds a build for real iPhones, which the simulator can't run. "
                    + "Build for a simulator in Xcode and drop the .app from the Debug-iphonesimulator folder.")
        case "zip":
            throw CommandError.unsupported("Unzip \"\(name)\" first, then drop the .app or .apk that's inside.")
        default:
            throw CommandError.unsupported(
                "SimDeck can install .app and .ipa files on iOS simulators and .apk files on Android emulators. "
                    + "\"\(name)\" is none of these.")
        }
    }
}

/// The file work an install needs, so tests can swap the unzip tool and the temp folder.
public struct InstallEnvironment: Sendable {
    /// Builds the command that unzips an .ipa (`archive`) into an empty folder (`destination`).
    public var unzipCommand: @Sendable (_ archive: URL, _ destination: URL) -> Command
    /// Where SimDeck makes its short-lived folders for unzipped .ipa files.
    public var temporaryDirectory: URL
    /// Reads a file, such as an app's Info.plist.
    public var readFile: @Sendable (URL) throws -> Data

    public init(
        unzipCommand: @escaping @Sendable (_ archive: URL, _ destination: URL) -> Command = InstallEnvironment.systemUnzip,
        temporaryDirectory: URL = FileManager.default.temporaryDirectory,
        readFile: @escaping @Sendable (URL) throws -> Data = { try Data(contentsOf: $0) }
    ) {
        self.unzipCommand = unzipCommand
        self.temporaryDirectory = temporaryDirectory
        self.readFile = readFile
    }

    public static let standard = InstallEnvironment()

    /// `ditto -x -k <archive> <destination>` on a Mac, `unzip -q <archive> -d <destination>` elsewhere.
    public static let systemUnzip: @Sendable (_ archive: URL, _ destination: URL) -> Command = { archive, destination in
        #if os(macOS)
        return Command(
            executable: URL(fileURLWithPath: "/usr/bin/ditto"),
            arguments: ["-x", "-k", archive.path, destination.path])
        #else
        return Command(
            executable: URL(fileURLWithPath: "/usr/bin/unzip"),
            arguments: ["-q", archive.path, "-d", destination.path])
        #endif
    }
}

/// What SimDeck reads from an iOS app's Info.plist.
public struct InstallBundleInfo: Sendable, Equatable {
    public var bundleID: String?
    public var name: String?
    /// `DTPlatformName`, such as "iphonesimulator" or "iphoneos". Nil when the build doesn't say.
    public var platformName: String?

    public init(bundleID: String?, name: String?, platformName: String?) {
        self.bundleID = bundleID
        self.name = name
        self.platformName = platformName
    }

    /// Reads the Info.plist at the top of an iOS .app folder.
    public static func read(appAt app: URL, readFile: (URL) throws -> Data) throws -> InstallBundleInfo {
        let plistURL = app.appendingPathComponent("Info.plist")
        let data: Data
        do {
            data = try readFile(plistURL)
        } catch {
            throw CommandError.invalidInput(
                "\"\(app.lastPathComponent)\" has no Info.plist at its top level, so it isn't an iOS simulator build. "
                    + "(A Mac app keeps it in Contents.)")
        }
        let object = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        guard let plist = object as? [String: Any] else {
            throw CommandError.invalidInput("The Info.plist of \"\(app.lastPathComponent)\" couldn't be read.")
        }
        func text(_ key: String) -> String? {
            guard let value = (plist[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !value.isEmpty else { return nil }
            return value
        }
        return InstallBundleInfo(
            bundleID: text("CFBundleIdentifier"),
            name: text("CFBundleDisplayName") ?? text("CFBundleName"),
            platformName: text("DTPlatformName"))
    }

    /// Throws when the build is for a real device rather than a simulator.
    /// Builds that don't name a platform are let through; simctl has the last word.
    public func requireSimulatorBuild(fileName: String, kind: InstallFileKind) throws {
        guard let platform = platformName?.lowercased(), !platform.hasSuffix("simulator") else { return }
        if platform == "macosx" {
            throw CommandError.unsupported("\"\(fileName)\" is a Mac app, not an iOS simulator build.")
        }
        if kind == .ipa {
            throw CommandError.unsupported(
                "This .ipa is built for real iPhones, so the simulator can't run it. "
                    + "Build for a simulator destination in Xcode.")
        }
        throw CommandError.unsupported(
            "\"\(fileName)\" is built for real iPhones, so the simulator can't run it. "
                + "Build for a simulator destination in Xcode and use the .app from the Debug-iphonesimulator folder.")
    }
}

enum InstallCommon {
    static func requireMatchingPlatform(_ kind: InstallFileKind, _ device: Device) throws {
        guard kind.platform != device.platform else { return }
        switch kind.platform {
        case .ios:
            throw CommandError.invalidInput(
                "This .\(kind.rawValue) file is an iOS app, so it can't go on an Android emulator. Pick an iOS simulator.")
        case .android:
            throw CommandError.invalidInput(
                "This .apk file is an Android app, so it can't go on an iOS simulator. Pick an Android emulator.")
        }
    }
}

// MARK: - iOS

extension IOSSimulatorController: InstallCapable {
    public func install(fileAt url: URL, on device: Device) async throws -> InstallResult {
        try await install(fileAt: url, on: device, environment: .standard)
    }

    public func install(fileAt url: URL, on device: Device, environment: InstallEnvironment) async throws -> InstallResult {
        let kind = try InstallFileKind.detect(url)
        try InstallCommon.requireMatchingPlatform(kind, device)
        switch kind {
        case .app:
            return try await installAppBundle(url, kind: .app, fileName: url.lastPathComponent, on: device, environment: environment)
        case .ipa:
            return try await installIPA(url, on: device, environment: environment)
        case .apk:
            throw CommandError.invalidInput("An .apk file can't go on an iOS simulator.")
        }
    }

    public func launchInstalledApp(_ app: String, on device: Device) async throws {
        let bundleID = try Self.installValidBundleID(app)
        try await runner.runChecked(simctl(["launch", device.id, bundleID]))
    }

    public func uninstallApp(_ app: String, on device: Device) async throws {
        let bundleID = try Self.installValidBundleID(app)
        try await runner.runChecked(simctl(["uninstall", device.id, bundleID]))
    }

    private static func installValidBundleID(_ app: String) throws -> String {
        let trimmed = app.trimmingCharacters(in: .whitespacesAndNewlines)
        guard AppIdentifier.isValidBundleID(trimmed) else {
            throw CommandError.invalidInput("\"\(app)\" doesn't look like a valid iOS bundle ID.")
        }
        return trimmed
    }

    private func installAppBundle(
        _ app: URL, kind: InstallFileKind, fileName: String, on device: Device, environment: InstallEnvironment
    ) async throws -> InstallResult {
        let info = try InstallBundleInfo.read(appAt: app, readFile: environment.readFile)
        try info.requireSimulatorBuild(fileName: fileName, kind: kind)
        try await runner.runChecked(simctl(["install", device.id, app.path]))
        let bundleID = info.bundleID.flatMap { AppIdentifier.isValidBundleID($0) ? $0 : nil }
        return InstallResult(kind: kind, appIdentifier: bundleID, appName: info.name)
    }

    private func installIPA(_ ipa: URL, on device: Device, environment: InstallEnvironment) async throws -> InstallResult {
        let fileManager = FileManager.default
        let workFolder = environment.temporaryDirectory
            .appendingPathComponent("SimDeck-Install-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: workFolder, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: workFolder) }

        let unzip = environment.unzipCommand(ipa, workFolder)
        let unzipped = try await runner.run(unzip)
        guard unzipped.succeeded else {
            let detail = CommandError.bestMessage(stderr: unzipped.stderrText, stdout: unzipped.stdoutText)
            throw CommandError.failed(
                command: unzip.description, exitCode: unzipped.exitCode,
                message: "\"\(ipa.lastPathComponent)\" couldn't be unzipped. It may be damaged."
                    + (detail.isEmpty ? "" : " (\(detail))"))
        }

        let payload = workFolder.appendingPathComponent("Payload", isDirectory: true)
        let entries = (try? fileManager.contentsOfDirectory(atPath: payload.path)) ?? []
        let apps = entries.filter { $0.lowercased().hasSuffix(".app") }.sorted()
        guard let appName = apps.first else {
            throw CommandError.invalidInput(
                "\"\(ipa.lastPathComponent)\" has no app inside (no Payload folder with an .app), so it can't be installed.")
        }
        let app = payload.appendingPathComponent(appName, isDirectory: true)
        return try await installAppBundle(app, kind: .ipa, fileName: ipa.lastPathComponent, on: device, environment: environment)
    }
}

// MARK: - Android

/// Plain words for the errors `adb install` prints.
public enum InstallAdbOutput {
    /// True when adb's output has a line that says `Success`.
    public static func isSuccess(_ output: String) -> Bool {
        output.split(whereSeparator: \.isNewline)
            .contains { $0.trimmingCharacters(in: .whitespaces) == "Success" }
    }

    /// The `INSTALL_FAILED_...` (or similar) code in adb's output, if any.
    public static func failureCode(_ output: String) -> String? {
        guard let open = output.range(of: "Failure [") else { return nil }
        let rest = output[open.upperBound...]
        let code = rest.prefix { $0.isLetter || $0.isNumber || $0 == "_" }
        return code.isEmpty ? nil : String(code)
    }

    /// A message a person understands for a failed install.
    public static func message(for output: String, fileName: String) -> String {
        let code = failureCode(output)
        switch code {
        case "INSTALL_FAILED_UPDATE_INCOMPATIBLE":
            return "The app is already installed with a different signature (for example a release build over a debug one). "
                + "Uninstall it from the emulator first, then install again."
        case "INSTALL_FAILED_NO_MATCHING_ABIS":
            return "This APK isn't built for the emulator's processor. Build it for the emulator's CPU (such as arm64-v8a "
                + "on Apple silicon Macs or x86_64 on Intel Macs), or use an emulator image that matches the APK."
        case "INSTALL_FAILED_INSUFFICIENT_STORAGE":
            return "The emulator is out of storage. Uninstall some apps or wipe the emulator's data, then try again."
        case "INSTALL_FAILED_VERSION_DOWNGRADE":
            return "A newer version of this app is already installed. Uninstall it first, then install this older version."
        case "INSTALL_FAILED_OLDER_SDK":
            return "This APK needs a newer Android version than the emulator has. Use an emulator with a newer system image."
        case "INSTALL_PARSE_FAILED_NO_CERTIFICATES", "INSTALL_PARSE_FAILED_UNEXPECTED_EXCEPTION":
            return "This APK isn't signed, so Android won't install it. Build a signed (debug or release) APK."
        case "INSTALL_PARSE_FAILED_NOT_APK", "INSTALL_FAILED_INVALID_APK":
            return "\"\(fileName)\" isn't a valid APK. It may be damaged."
        case "INSTALL_FAILED_TEST_ONLY":
            return "Android refused this test-only APK."
        case .some(let other):
            return "The emulator refused to install \"\(fileName)\" (\(other))."
        case .none:
            let detail = output.trimmingCharacters(in: .whitespacesAndNewlines)
            return detail.isEmpty ? "The emulator couldn't install \"\(fileName)\"." : detail
        }
    }

    /// Parses `pm list packages -f` lines (`package:<path to apk>=<package>`) into the set of lines,
    /// so two lists can be compared. The path changes whenever a package is installed or replaced.
    public static func packageLines(_ output: String) -> Set<String> {
        Set(output.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("package:") && $0.contains("=") })
    }

    /// The package name at the end of a `pm list packages -f` line. The path itself may contain `=`.
    public static func packageName(fromLine line: String) -> String? {
        guard let equals = line.lastIndex(of: "=") else { return nil }
        let name = String(line[line.index(after: equals)...])
        return AppIdentifier.isValidPackageName(name) ? name : nil
    }

    /// The one package whose line is new after an install, or nil when it's not exactly one.
    public static func installedPackage(before: String, after: String) -> String? {
        let added = packageLines(after).subtracting(packageLines(before))
        let names = Set(added.compactMap(packageName(fromLine:)))
        return names.count == 1 ? names.first : nil
    }
}

extension AndroidEmulatorController: InstallCapable {
    /// `pm list packages -f -3`: third-party packages with the path of their APK.
    static let installListPackages = "pm list packages -f -3"

    public func install(fileAt url: URL, on device: Device) async throws -> InstallResult {
        let kind = try InstallFileKind.detect(url)
        try InstallCommon.requireMatchingPlatform(kind, device)

        // adb doesn't say which package it installed, and Android has no tool to read an APK.
        // The APK's path on the device changes on every install, even a replace, so the package
        // whose line changed between these two lists is the one just installed.
        let before = try? await runner.run(shell(device.id, Self.installListPackages))

        let command = adb(device.id, ["install", "-r", "-t", url.path])
        let result = try await runner.run(command)
        let output = result.stdoutText + "\n" + result.stderrText
        guard InstallAdbOutput.isSuccess(output) else {
            throw CommandError.failed(
                command: command.description, exitCode: result.exitCode,
                message: InstallAdbOutput.message(for: output, fileName: url.lastPathComponent))
        }

        var package: String?
        if let before, before.succeeded,
           let after = try? await runner.run(shell(device.id, Self.installListPackages)), after.succeeded {
            package = InstallAdbOutput.installedPackage(before: before.stdoutText, after: after.stdoutText)
        }
        return InstallResult(kind: .apk, appIdentifier: package)
    }

    public func launchInstalledApp(_ app: String, on device: Device) async throws {
        let package = try Self.installValidPackage(app)
        // monkey starts the app's launcher activity without SimDeck having to know its name.
        let line = "monkey -p \(AndroidShell.quote(package)) -c android.intent.category.LAUNCHER 1"
        let result = try await runner.run(shell(device.id, line))
        let output = result.stdoutText + "\n" + result.stderrText
        if output.contains("No activities found") {
            throw CommandError.failed(
                command: "adb shell monkey", exitCode: result.exitCode,
                message: "\(package) isn't installed on this emulator, or it has no screen to open.")
        }
        guard result.succeeded else {
            throw CommandError.failed(
                command: "adb shell monkey", exitCode: result.exitCode,
                message: CommandError.bestMessage(stderr: result.stderrText, stdout: result.stdoutText))
        }
    }

    public func uninstallApp(_ app: String, on device: Device) async throws {
        let package = try Self.installValidPackage(app)
        let command = adb(device.id, ["uninstall", package])
        let result = try await runner.run(command)
        let output = result.stdoutText + "\n" + result.stderrText
        guard InstallAdbOutput.isSuccess(output) else {
            let message = InstallAdbOutput.failureCode(output) == "DELETE_FAILED_INTERNAL_ERROR"
                ? "\(package) isn't installed on this emulator."
                : CommandError.bestMessage(stderr: result.stderrText, stdout: result.stdoutText)
            throw CommandError.failed(command: command.description, exitCode: result.exitCode, message: message)
        }
    }

    private static func installValidPackage(_ app: String) throws -> String {
        let trimmed = app.trimmingCharacters(in: .whitespacesAndNewlines)
        guard AppIdentifier.isValidPackageName(trimmed) else {
            throw CommandError.invalidInput("\"\(app)\" doesn't look like a valid Android package name.")
        }
        return trimmed
    }
}
