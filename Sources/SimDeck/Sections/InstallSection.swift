#if os(macOS)
import AppKit
import Foundation
import SimDeckCore
import SwiftUI
import UniformTypeIdentifiers

/// What the last install put on a device, so the card can offer to open it.
struct InstallSectionOutcome: Equatable {
    var deviceID: String
    var platform: DevicePlatform
    /// Bundle ID or package name, when SimDeck could tell.
    var app: String?
    var name: String
}

/// Drop an .app, .ipa or .apk on the card (or pick one) to install it on the picked device.
struct InstallSection: View {
    @Environment(DeviceHub.self) private var hub
    @AppStorage(SettingsKey.iosBundleID) private var iosBundleID = ""
    @AppStorage(SettingsKey.androidPackage) private var androidPackage = ""
    @State private var isTargeted = false
    @State private var installingName: String?
    @State private var outcome: InstallSectionOutcome?
    @State private var confirmingUninstall = false

    var body: some View {
        SectionCard(title: "Install app", systemImage: "square.and.arrow.down") {
            if let device = hub.selectedDevice {
                dropZone(for: device.platform)
                if let outcome, outcome.deviceID == device.id {
                    installedRow(outcome)
                }
                uninstallRow(for: device)
            } else {
                UnavailableNote("Pick a running simulator or emulator first.")
            }
        }
    }

    // MARK: Drop zone

    private func dropZone(for platform: DevicePlatform) -> some View {
        VStack(spacing: 6) {
            if let installingName, hub.isBusy {
                ProgressView()
                    .controlSize(.small)
                Text("Installing \(installingName)…")
                    .font(.caption)
                    .lineLimit(1)
                    .truncationMode(.middle)
            } else {
                Image(systemName: "arrow.down.app")
                    .font(.title2)
                    .foregroundStyle(isTargeted ? Color.accentColor : Color.secondary)
                Text(dropPrompt(for: platform))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("Choose File…") {
                    chooseFile(for: platform)
                }
                .controlSize(.small)
                .disabled(hub.isBusy)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .padding(.horizontal, 8)
        .background(isTargeted ? Color.accentColor.opacity(0.08) : Color.clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    isTargeted ? Color.accentColor : Color.secondary.opacity(0.5),
                    style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
        }
        .contentShape(Rectangle())
        .onDrop(of: [UTType.fileURL], isTargeted: $isTargeted) { providers in
            handleDrop(providers)
        }
        .help(dropHelp(for: platform))
    }

    private func dropPrompt(for platform: DevicePlatform) -> String {
        switch platform {
        case .ios: return "Drop a simulator .app or an .ipa here"
        case .android: return "Drop an .apk here"
        }
    }

    private func pickerMessage(for platform: DevicePlatform) -> String {
        switch platform {
        case .ios: return "Choose a simulator .app or an .ipa to install"
        case .android: return "Choose an .apk to install"
        }
    }

    private func dropHelp(for platform: DevicePlatform) -> String {
        switch platform {
        case .ios:
            return "Use the .app from Xcode's Debug-iphonesimulator folder. Builds for real iPhones can't run on the simulator."
        case .android:
            return "Installs over an existing copy and allows test-only builds."
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard !hub.isBusy,
              let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) })
        else { return false }
        _ = provider.loadObject(ofClass: URL.self) { url, _ in
            guard let url else { return }
            Task { @MainActor in
                install(url)
            }
        }
        return true
    }

    private func chooseFile(for platform: DevicePlatform) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        // A .app is a folder; let it be picked even where macOS doesn't treat it as a package.
        panel.canChooseDirectories = platform == .ios
        panel.allowsMultipleSelection = false
        panel.treatsFilePackagesAsDirectories = false
        panel.allowedContentTypes = InstallFileKind.extensions(for: platform).compactMap { ext in
            ext == "app" ? UTType.applicationBundle : UTType(filenameExtension: ext)
        }
        panel.prompt = "Install"
        panel.message = pickerMessage(for: platform)
        NSApp.activate()
        if panel.runModal() == .OK, let url = panel.url {
            install(url)
        }
    }

    // MARK: Actions

    private func install(_ url: URL) {
        guard !hub.isBusy else { return }
        let fileName = url.lastPathComponent
        installingName = fileName
        outcome = nil
        hub.perform("Installing \(fileName)…") { device, controller in
            defer { installingName = nil }
            guard let capable = controller as? any InstallCapable else {
                throw CommandError.unsupported("Installing apps isn't available for this device.")
            }
            let result = try await capable.install(fileAt: url, on: device)
            let name = result.appName ?? url.deletingPathExtension().lastPathComponent
            outcome = InstallSectionOutcome(
                deviceID: device.id, platform: device.platform, app: result.appIdentifier, name: name)
            return "Installed \(name) on \(device.name)."
        }
    }

    private func launch(_ app: String) {
        hub.perform("Opening \(app)…") { device, controller in
            guard let capable = controller as? any InstallCapable else {
                throw CommandError.unsupported("Opening apps isn't available for this device.")
            }
            try await capable.launchInstalledApp(app, on: device)
            return "Opened \(app)."
        }
    }

    private func uninstall(_ app: String) {
        hub.perform("Uninstalling \(app)…") { device, controller in
            guard let capable = controller as? any InstallCapable else {
                throw CommandError.unsupported("Uninstalling apps isn't available for this device.")
            }
            try await capable.uninstallApp(app, on: device)
            if outcome?.app == app, outcome?.deviceID == device.id {
                outcome = nil
            }
            return "Uninstalled \(app)."
        }
    }

    private func targetIdentifier(for platform: DevicePlatform) -> String {
        let raw = platform == .ios ? iosBundleID : androidPackage
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func setTarget(_ app: String, for platform: DevicePlatform) {
        switch platform {
        case .ios: iosBundleID = app
        case .android: androidPackage = app
        }
        hub.show(.success("\(app) is now the target app."))
    }

    // MARK: Rows

    @ViewBuilder
    private func installedRow(_ outcome: InstallSectionOutcome) -> some View {
        if let app = outcome.app {
            Text("Installed \(outcome.name) · \(app)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            HStack(spacing: 8) {
                Button {
                    launch(app)
                } label: {
                    Label("Launch", systemImage: "play.fill")
                }
                if targetIdentifier(for: outcome.platform) == app {
                    Label("Target app", systemImage: "checkmark")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Button {
                        setTarget(app, for: outcome.platform)
                    } label: {
                        Label("Use as Target App", systemImage: "scope")
                    }
                    .help("Deep links, permissions and app data will act on this app.")
                }
            }
            .controlSize(.small)
            .disabled(hub.isBusy)
        } else {
            let what = outcome.platform == .ios ? "bundle ID" : "package name"
            UnavailableNote("Installed \(outcome.name). SimDeck couldn't tell its \(what), so set it under Target app to open it from here.")
        }
    }

    @ViewBuilder
    private func uninstallRow(for device: Device) -> some View {
        let app = targetIdentifier(for: device.platform)
        if !app.isEmpty {
            Button(role: .destructive) {
                confirmingUninstall = true
            } label: {
                Label("Uninstall Target App…", systemImage: "trash")
            }
            .controlSize(.small)
            .disabled(hub.isBusy)
            .help("Removes \(app) from this device.")
            .confirmationDialog(
                "Uninstall \(app)?",
                isPresented: $confirmingUninstall,
                titleVisibility: .visible
            ) {
                Button("Uninstall", role: .destructive) {
                    uninstall(app)
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes the app and everything it saved from \(device.name). This can't be undone.")
            }
        }
    }
}
#endif
