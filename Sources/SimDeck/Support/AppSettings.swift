#if os(macOS)
import Foundation

/// UserDefaults keys shared by `@AppStorage` in views and by `DeviceHub`.
enum SettingsKey {
    static let xcrunPath = "xcrunPathOverride"
    static let adbPath = "adbPathOverride"
    static let saveFolder = "saveFolderPath"
    static let iosBundleID = "targetIOSBundleID"
    static let androidPackage = "targetAndroidPackage"
    static let selectedDeviceID = "selectedDeviceID"
    static let showInMenuBar = "showInMenuBar"
    static let showInDock = "showInDock"
}

enum AppSettings {
    static var defaults: UserDefaults { .standard }

    /// Where screenshots and recordings go. Defaults to ~/Desktop/SimDeck.
    static var saveFolder: URL {
        if let path = defaults.string(forKey: SettingsKey.saveFolder), !path.isEmpty {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Desktop/SimDeck", isDirectory: true)
    }

    /// The save folder, created if it doesn't exist yet.
    static func ensuredSaveFolder() throws -> URL {
        let folder = saveFolder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
}
#endif
