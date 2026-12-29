#if os(macOS)
import AppKit
import Foundation
import SimDeckCore
import SwiftUI

/// What the App info card loaded, and for which device and app.
struct AppInfoLoaded: Equatable {
    /// "<device id>|<app id>", so the card hides old facts when either changes.
    var key: String
    var details: AppInfoDetails
    var files: [AppInfoPreferencesFile]
    /// Why the preferences files couldn't be listed, in plain words.
    var filesNote: String?
}

/// Shows the target app's name, version, id and data folder, and opens its
/// UserDefaults (iOS) or SharedPreferences (Android) files.
struct AppInfoSection: View {
    @Environment(DeviceHub.self) private var hub
    // Read here too so the card updates as soon as the target app fields change.
    @AppStorage(SettingsKey.iosBundleID) private var iosBundleID = ""
    @AppStorage(SettingsKey.androidPackage) private var androidPackage = ""
    @State private var loaded: AppInfoLoaded?

    private var targetApp: TargetApp {
        TargetApp(iosBundleID: iosBundleID, androidPackage: androidPackage)
    }

    var body: some View {
        SectionCard(title: "App info", systemImage: "info.circle") {
            if let device = hub.selectedDevice {
                if let app = targetApp.identifier(for: device.platform) {
                    content(app: app, device: device)
                } else {
                    let what = device.platform == .ios ? "bundle ID" : "package name"
                    UnavailableNote("Set the app's \(device.platform.displayName) \(what) under Target app to see its details.")
                }
            } else {
                UnavailableNote("Pick a running simulator or emulator first.")
            }
        }
    }

    private static func key(device: Device, app: String) -> String {
        "\(device.id)|\(app)"
    }

    @ViewBuilder
    private func content(app: String, device: Device) -> some View {
        let current: AppInfoLoaded? = loaded.flatMap { $0.key == Self.key(device: device, app: app) ? $0 : nil }
        let deviceWord = device.platform == .ios ? "simulator" : "emulator"
        HStack(spacing: 8) {
            Text("For \(app)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 4)
            Button {
                load()
            } label: {
                Label(current == nil ? "Load" : "Reload", systemImage: "arrow.down.circle")
            }
            .controlSize(.small)
            .disabled(hub.isBusy)
            .help("Reads the app's details from the \(deviceWord).")
        }

        if let current {
            details(current.details)
            preferences(current, platform: device.platform)
        }
    }

    // MARK: Details

    @ViewBuilder
    private func details(_ info: AppInfoDetails) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let name = info.name {
                AppInfoRow(label: "Name", value: name, copy: { copy($0) })
            }
            if let version = info.versionLabel {
                AppInfoRow(label: "Version", value: version, copy: { copy($0) })
            } else {
                AppInfoRow(label: "Version", value: "Unknown", copy: nil)
            }
            AppInfoRow(label: info.platform == .ios ? "Bundle ID" : "Package", value: info.app, copy: { copy($0) })
            if let folder = info.dataFolder {
                AppInfoRow(label: "Data folder", value: folder, copy: { copy($0) })
            }
            switch info.platform {
            case .ios:
                if let minimum = info.minimumOS {
                    AppInfoRow(label: "Needs", value: minimum + " or later", copy: nil)
                }
            case .android:
                if let sdk = sdkLabel(info) {
                    AppInfoRow(label: "SDK", value: sdk, copy: nil)
                }
                if let installed = info.installedAt {
                    AppInfoRow(label: "Installed", value: installed, copy: nil)
                }
                if let updated = info.updatedAt {
                    AppInfoRow(label: "Updated", value: updated, copy: nil)
                }
                if let debuggable = info.isDebuggable {
                    AppInfoRow(label: "Debug build", value: debuggable ? "Yes" : "No", copy: nil)
                }
            }
        }

        if info.dataFolderIsOnMac, let folder = info.dataFolder {
            Button {
                openOnMac(URL(fileURLWithPath: folder, isDirectory: true), what: "the data folder")
            } label: {
                Label("Open data folder", systemImage: "folder")
            }
            .controlSize(.small)
            .help("Opens the app's data folder in Finder.")
        } else if info.dataFolder != nil {
            UnavailableNote("The data folder is on the emulator, so Finder can't open it. Android Studio's Device Explorer can.")
        }
    }

    private func sdkLabel(_ info: AppInfoDetails) -> String? {
        switch (info.minimumOS, info.targetSDK) {
        case let (minimum?, target?): return "Min \(minimum) · Target \(target)"
        case let (minimum?, nil): return "Min \(minimum)"
        case let (nil, target?): return "Target \(target)"
        default: return nil
        }
    }

    // MARK: Preferences

    @ViewBuilder
    private func preferences(_ current: AppInfoLoaded, platform: DevicePlatform) -> some View {
        let kind = platform == .ios ? "UserDefaults" : "SharedPreferences"
        Divider()
        Text(kind)
            .font(.subheadline.bold())

        if let note = current.filesNote {
            UnavailableNote(note)
        } else if current.files.isEmpty {
            UnavailableNote("The app hasn't saved any \(kind) yet.")
        } else {
            if platform == .ios, let main = current.files.first(where: { $0.isMain }) {
                Button {
                    open(main, app: current.details.app)
                } label: {
                    Label("Open UserDefaults", systemImage: "doc.text.magnifyingglass")
                }
                .controlSize(.small)
                .disabled(hub.isBusy)
                .help("Opens \(main.name), the file behind UserDefaults.standard.")
            }
            VStack(alignment: .leading, spacing: 4) {
                ForEach(current.files) { file in
                    HStack(spacing: 6) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(file.name)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .help(file.name)
                            if let detail = file.detail {
                                Text(detail)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                        }
                        Spacer(minLength: 4)
                        Button("Open") {
                            open(file, app: current.details.app)
                        }
                        .controlSize(.small)
                        .disabled(hub.isBusy)
                    }
                    .font(.caption)
                }
            }
            UnavailableNote(platform == .ios
                ? "The app's latest changes can take a few seconds to reach these files."
                : "SimDeck opens a copy. Changes to the copy don't reach the emulator.")
        }
    }

    // MARK: Actions

    private func load() {
        let target = targetApp
        hub.perform("Loading app info…") { device, controller in
            guard let capable = controller as? any AppInfoCapable else {
                throw CommandError.unsupported("App info isn't available for this device.")
            }
            let app = try target.requireIdentifier(for: device.platform)
            let info = try await capable.appInfo(app: app, on: device)
            var files: [AppInfoPreferencesFile] = []
            var note: String?
            if info.isDebuggable == false {
                note = "\(app) is a release build, and Android only lets other tools read the SharedPreferences of debug builds. "
                    + "Install a debug build to see them."
            } else {
                do {
                    files = try await capable.preferencesFiles(app: app, on: device)
                } catch {
                    note = error.localizedDescription
                }
            }
            loaded = AppInfoLoaded(
                key: AppInfoSection.key(device: device, app: app), details: info, files: files, filesNote: note)
            return "Loaded the details of \(info.name ?? app)."
        }
    }

    private func open(_ file: AppInfoPreferencesFile, app: String) {
        if let url = file.macURL {
            openOnMac(url, what: file.name)
            return
        }
        hub.perform("Copying \(file.name)…") { device, controller in
            guard let capable = controller as? any AppInfoCapable else {
                throw CommandError.unsupported("App info isn't available for this device.")
            }
            let data = try await capable.preferencesFileContents(file, app: app, on: device)
            let base = FileManager.default.temporaryDirectory
                .appendingPathComponent("SimDeck-AppInfo", isDirectory: true)
                .appendingPathComponent(device.id, isDirectory: true)
            let url = try AppInfoPreferencesCopy.save(data, fileName: file.name, app: app, under: base)
            guard NSWorkspace.shared.open(url) else {
                throw CommandError.unsupported("Saved a copy of \(file.name), but no app on this Mac opened it.")
            }
            return "Opened a copy of \(file.name)."
        }
    }

    private func openOnMac(_ url: URL, what: String) {
        guard FileManager.default.fileExists(atPath: url.path) else {
            hub.show(.failure("Couldn't find \(what) on this Mac. Load the app info again."))
            return
        }
        if NSWorkspace.shared.open(url) {
            hub.show(.success("Opened \(what)."))
        } else {
            hub.show(.failure("No app on this Mac could open \(what)."))
        }
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        hub.show(.success("Copied."))
    }
}

/// One "label  value  [copy]" line of the App info card.
struct AppInfoRow: View {
    let label: String
    let value: String
    /// Copies the value. Nil hides the copy button.
    let copy: ((String) -> Void)?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(label)
                .foregroundStyle(.secondary)
                .frame(width: 74, alignment: .leading)
            Text(value)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
                .help(value)
            Spacer(minLength: 4)
            if let copy {
                Button {
                    copy(value)
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .buttonStyle(.borderless)
                .help("Copy \(label.lowercased())")
            }
        }
        .font(.caption)
    }
}
#endif
