import Foundation

/// Clears an app's cache, or deletes everything it saved, on a simulator or emulator.
public protocol AppDataCapable: Sendable {
    /// Removes only the app's cache files. Sign-ins, settings and saved data stay.
    func clearAppCache(app: String, on device: Device) async throws -> AppDataCacheReport
    /// Deletes everything the app saved, as if it were freshly installed.
    func deleteAllAppData(app: String, on device: Device) async throws
}

/// What clearing an app's cache removed.
public struct AppDataCacheReport: Sendable, Equatable {
    /// The bundle ID or package name.
    public var app: String
    /// Bytes removed, when the platform lets SimDeck measure them (iOS). Nil on Android.
    public var bytesFreed: Int64?
    /// Number of files and folders removed, when known.
    public var itemsRemoved: Int?
    /// Readable names of the places that were emptied, such as "Library/Caches".
    public var clearedAreas: [String]

    public init(app: String, bytesFreed: Int64? = nil, itemsRemoved: Int? = nil, clearedAreas: [String]) {
        self.app = app
        self.bytesFreed = bytesFreed
        self.itemsRemoved = itemsRemoved
        self.clearedAreas = clearedAreas
    }
}

/// The few file operations the iOS cache reset needs, so tests can use a real temp folder
/// or record what happened.
public protocol AppDataFileSystem: Sendable {
    /// True only for a real folder: false when missing, a file, or a symbolic link.
    func isRealDirectory(at url: URL) -> Bool
    /// The items directly inside a folder (hidden ones included), not recursive.
    func contentsOfDirectory(at url: URL) throws -> [URL]
    /// Removes a file or folder. A symbolic link is removed itself, never what it points to.
    func removeItem(at url: URL) throws
    /// Size in bytes of a file, or of every regular file inside a folder.
    func sizeOfItem(at url: URL) -> Int64
    func copyItem(at source: URL, to destination: URL) throws
    /// A new empty folder the caller removes when done.
    func makeTemporaryDirectory() throws -> URL
}

/// `AppDataFileSystem` backed by `FileManager.default`.
public struct AppDataLocalFileSystem: AppDataFileSystem {
    public init() {}

    public func isRealDirectory(at url: URL) -> Bool {
        // attributesOfItem doesn't follow symbolic links, so a link to a folder elsewhere is skipped.
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return attributes?[.type] as? FileAttributeType == .typeDirectory
    }

    public func contentsOfDirectory(at url: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(atPath: url.path)
            .sorted()
            .map { url.appendingPathComponent($0) }
    }

    public func removeItem(at url: URL) throws {
        try FileManager.default.removeItem(at: url)
    }

    public func sizeOfItem(at url: URL) -> Int64 {
        let manager = FileManager.default
        // attributesOfItem doesn't follow symbolic links, and folders are walked by hand,
        // so a link counts as nothing and never leads outside the folder.
        guard let attributes = try? manager.attributesOfItem(atPath: url.path) else { return 0 }
        switch attributes[.type] as? FileAttributeType {
        case .typeRegular?:
            return (attributes[.size] as? NSNumber)?.int64Value ?? 0
        case .typeDirectory?:
            let names = (try? manager.contentsOfDirectory(atPath: url.path)) ?? []
            return names.reduce(0) { $0 + sizeOfItem(at: url.appendingPathComponent($1)) }
        default:
            return 0
        }
    }

    public func copyItem(at source: URL, to destination: URL) throws {
        try FileManager.default.copyItem(at: source, to: destination)
    }

    public func makeTemporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("SimDeck-AppData-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}

enum AppDataSupport {
    /// Validates the identifier with the same plain-words messages as the target app fields.
    static func validated(_ app: String, for platform: DevicePlatform) throws -> String {
        let target = platform == .ios ? TargetApp(iosBundleID: app) : TargetApp(androidPackage: app)
        return try target.requireIdentifier(for: platform)
    }

    static func requirePlatform(_ device: Device, _ platform: DevicePlatform) throws {
        guard device.platform == platform else {
            let what = platform == .ios ? "an iOS simulator" : "an Android emulator"
            throw CommandError.invalidInput("\(device.name) isn't \(what).")
        }
    }

    static func message(of result: CommandResult) -> String {
        CommandError.bestMessage(stderr: result.stderrText, stdout: result.stdoutText)
    }
}

// MARK: - iOS

extension IOSSimulatorController: AppDataCapable {
    /// The iOS cache folders inside an app's data container. Their contents are removed,
    /// the folders themselves stay.
    public static let appDataCacheFolders = ["Library/Caches", "tmp"]

    public func clearAppCache(app: String, on device: Device) async throws -> AppDataCacheReport {
        try await clearAppCache(app: app, on: device, fileSystem: AppDataLocalFileSystem())
    }

    /// Empties `Library/Caches` and `tmp` in the app's data container, after stopping the app.
    public func clearAppCache(app: String, on device: Device, fileSystem: any AppDataFileSystem) async throws -> AppDataCacheReport {
        let bundleID = try AppDataSupport.validated(app, for: .ios)
        try AppDataSupport.requirePlatform(device, .ios)
        let container = try await appDataContainer(bundleID, kind: "data", on: device)
        await appDataTerminate(bundleID, on: device)

        var bytes: Int64 = 0
        var items = 0
        var cleared: [String] = []
        for folder in Self.appDataCacheFolders {
            let url = container.appendingPathComponent(folder, isDirectory: true)
            guard fileSystem.isRealDirectory(at: url) else { continue }
            let contents: [URL]
            do {
                contents = try fileSystem.contentsOfDirectory(at: url)
            } catch {
                throw CommandError.failed(
                    command: "clear \(folder)", exitCode: 1,
                    message: "Couldn't read \(folder) for \(bundleID): \(error.localizedDescription)")
            }
            for item in contents {
                let size = fileSystem.sizeOfItem(at: item)
                do {
                    try fileSystem.removeItem(at: item)
                } catch {
                    throw CommandError.failed(
                        command: "clear \(folder)", exitCode: 1,
                        message: "Couldn't remove \(item.lastPathComponent) from \(folder): \(error.localizedDescription)")
                }
                bytes += size
                items += 1
            }
            cleared.append(folder)
        }
        return AppDataCacheReport(app: bundleID, bytesFreed: bytes, itemsRemoved: items, clearedAreas: cleared)
    }

    public func deleteAllAppData(app: String, on device: Device) async throws {
        try await deleteAllAppData(app: app, on: device, fileSystem: AppDataLocalFileSystem())
    }

    /// Simulators have no "clear data" command, so this keeps a copy of the installed app,
    /// uninstalls it (which deletes its data container) and installs the copy again.
    ///
    /// Keychain items are not part of the app's container, so they survive on the simulator.
    public func deleteAllAppData(app: String, on device: Device, fileSystem: any AppDataFileSystem) async throws {
        let bundleID = try AppDataSupport.validated(app, for: .ios)
        try AppDataSupport.requirePlatform(device, .ios)
        let appBundle = try await appDataContainer(bundleID, kind: "app", on: device)

        let tempFolder: URL
        do {
            tempFolder = try fileSystem.makeTemporaryDirectory()
        } catch {
            throw CommandError.failed(command: "copy app", exitCode: 1,
                                      message: "Couldn't make a temporary folder: \(error.localizedDescription)")
        }
        defer { try? fileSystem.removeItem(at: tempFolder) }

        let copy = tempFolder.appendingPathComponent(appBundle.lastPathComponent, isDirectory: true)
        do {
            try fileSystem.copyItem(at: appBundle, to: copy)
        } catch {
            throw CommandError.failed(command: "copy app", exitCode: 1,
                                      message: "Couldn't keep a copy of \(bundleID) to reinstall it, so nothing was deleted: \(error.localizedDescription)")
        }

        await appDataTerminate(bundleID, on: device)
        try await runner.runChecked(simctl(["uninstall", device.id, bundleID]))
        let install = try await runner.run(simctl(["install", device.id, copy.path]))
        guard install.succeeded else {
            let detail = AppDataSupport.message(of: install)
            throw CommandError.failed(
                command: simctl(["install", device.id, copy.path]).description,
                exitCode: install.exitCode,
                message: "The app's data was deleted, but putting \(bundleID) back failed. Install it again from Xcode."
                    + (detail.isEmpty ? "" : " (\(detail))"))
        }
    }

    /// `xcrun simctl get_app_container <udid> <bundle> <kind>` as a file URL.
    private func appDataContainer(_ bundleID: String, kind: String, on device: Device) async throws -> URL {
        let result = try await runner.run(simctl(["get_app_container", device.id, bundleID, kind]))
        guard result.succeeded else {
            let detail = AppDataSupport.message(of: result)
            throw CommandError.failed(
                command: simctl(["get_app_container", device.id, bundleID, kind]).description,
                exitCode: result.exitCode,
                message: "Couldn't find \(bundleID) on \(device.name). Is it installed?"
                    + (detail.isEmpty ? "" : " (\(detail))"))
        }
        let path = result.stdoutText.trimmingCharacters(in: .whitespacesAndNewlines)
        // A real container is deep inside ~/Library/Developer/CoreSimulator. Refuse anything
        // that could make SimDeck delete from the wrong place.
        let components = path.split(separator: "/")
        guard path.hasPrefix("/"), components.count >= 3, !components.contains(".."), !path.contains("\n") else {
            throw CommandError.invalidOutput("simctl gave an unexpected folder for \(bundleID): \"\(path)\".")
        }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    /// Stops the app. It may not be running, so a failure here is fine.
    private func appDataTerminate(_ bundleID: String, on device: Device) async {
        _ = try? await runner.run(simctl(["terminate", device.id, bundleID]))
    }
}

// MARK: - Android

extension AndroidEmulatorController: AppDataCapable {
    /// Script run as the app with `run-as`, which starts in the app's data folder.
    /// A fixed string: nothing from the user goes into it.
    public static let appDataRunAsScript = "rm -rf cache/* code_cache/*"

    /// Stops the app, then empties `cache` and `code_cache` in its private folder (as the app
    /// itself with `run-as`, or as root when adbd already runs as root), then, best effort,
    /// its cache folder in shared storage.
    public func clearAppCache(app: String, on device: Device) async throws -> AppDataCacheReport {
        let package = try AppDataSupport.validated(app, for: .android)
        try AppDataSupport.requirePlatform(device, .android)
        let serial = device.id
        let quoted = AndroidShell.quote(package)

        try await runner.runChecked(shell(serial, "am force-stop \(quoted)"))

        let runAs = try await runner.run(
            shell(serial, "run-as \(quoted) sh -c \(AndroidShell.quote(Self.appDataRunAsScript))"))
        if Self.appDataRunAsFailed(runAs) {
            // Never run `adb root` here: it restarts adbd and drops every connection.
            guard try await appDataIsRoot(serial) else {
                let detail = AppDataSupport.message(of: runAs)
                throw CommandError.unsupported(
                    "Couldn't clear the cache of \(package): only debug builds can have their cache cleared on their own"
                        + (detail.isEmpty ? "" : " (\(detail))")
                        + ". On emulator images without Google Play you can run \"adb root\" first and try again."
                        + " Or use \"Delete all app data\", which removes everything the app saved.")
            }
            // `package` passed AppIdentifier validation (letters, digits, _ and . only), so it is
            // safe unquoted here, which keeps the `*` globs working.
            try await runner.runChecked(
                shell(serial, "rm -rf /data/data/\(package)/cache/* /data/data/\(package)/code_cache/*"))
        }

        var cleared = ["cache", "code_cache"]
        // Files in shared storage: best effort, the folder often doesn't exist.
        if let external = try? await runner.run(shell(serial, "rm -rf /sdcard/Android/data/\(package)/cache/*")),
           external.succeeded {
            cleared.append("shared storage cache")
        }
        return AppDataCacheReport(app: package, clearedAreas: cleared)
    }

    /// `pm clear` deletes the app's data, cache, accounts it added and granted permissions.
    public func deleteAllAppData(app: String, on device: Device) async throws {
        let package = try AppDataSupport.validated(app, for: .android)
        try AppDataSupport.requirePlatform(device, .android)
        let command = shell(device.id, "pm clear \(AndroidShell.quote(package))")
        let result = try await runner.run(command)
        let output = result.stdoutText + result.stderrText
        guard result.succeeded, output.contains("Success") else {
            let detail = AppDataSupport.message(of: result)
            throw CommandError.failed(
                command: command.description,
                exitCode: result.exitCode,
                message: "Couldn't delete the data of \(package)"
                    + (detail.isEmpty ? "." : ": \(detail)"))
        }
    }

    /// Old devices don't pass the exit code through `adb shell`, so also look for run-as's own error text.
    static func appDataRunAsFailed(_ result: CommandResult) -> Bool {
        !result.succeeded || result.stdoutText.contains("run-as:") || result.stderrText.contains("run-as:")
    }

    /// True when adbd runs as root (`adb root` on images without Google Play).
    private func appDataIsRoot(_ serial: String) async throws -> Bool {
        let result = try await runner.run(shell(serial, "id -u"))
        return result.succeeded && result.stdoutText.trimmingCharacters(in: .whitespacesAndNewlines) == "0"
    }
}
