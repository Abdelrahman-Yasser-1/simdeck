#if os(macOS)
import Foundation
import SimDeckCore
import SwiftUI

/// Resets the target app's cache, or deletes everything it saved, on the picked device.
struct AppDataSection: View {
    @Environment(DeviceHub.self) private var hub
    // Read here too so the card updates as soon as the target app fields change.
    @AppStorage(SettingsKey.iosBundleID) private var iosBundleID = ""
    @AppStorage(SettingsKey.androidPackage) private var androidPackage = ""
    @State private var confirmingDeleteAll = false

    private var targetApp: TargetApp {
        TargetApp(iosBundleID: iosBundleID, androidPackage: androidPackage)
    }

    var body: some View {
        SectionCard(title: "App data", systemImage: "trash") {
            if let device = hub.selectedDevice {
                if let app = targetApp.identifier(for: device.platform) {
                    content(app: app, device: device)
                } else {
                    let what = device.platform == .ios ? "bundle ID" : "package name"
                    UnavailableNote("Set the app's \(device.platform.displayName) \(what) under Target app to reset its cache or data.")
                }
            } else {
                UnavailableNote("Pick a running simulator or emulator first.")
            }
        }
    }

    @ViewBuilder
    private func content(app: String, device: Device) -> some View {
        Text("Acts on \(app)")
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.middle)

        HStack(spacing: 8) {
            Button {
                resetCache()
            } label: {
                Label("Reset app cache", systemImage: "arrow.counterclockwise")
            }
            .help("Removes only cached files. Sign-ins and saved data stay.")

            Button {
                confirmingDeleteAll = true
            } label: {
                Label("Delete all app data…", systemImage: "trash")
                    .foregroundStyle(.red)
            }
            .help("Deletes everything the app saved, as if it were freshly installed.")
        }
        .controlSize(.small)
        .simDeckButtonStyle()
        .disabled(hub.isBusy)
        .confirmationDialog(
            "Delete all data of \(app)?",
            isPresented: $confirmingDeleteAll,
            titleVisibility: .visible
        ) {
            Button("Delete All App Data", role: .destructive) {
                deleteAllData()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(deleteAllMessage(for: device.platform))
        }

        if device.platform == .android {
            UnavailableNote("On Android, the cache can be reset on its own only for debug builds, or when the emulator runs adb as root.")
        }
    }

    private func deleteAllMessage(for platform: DevicePlatform) -> String {
        switch platform {
        case .ios:
            return "This deletes everything the app saved on this simulator, including sign-ins, settings and files. "
                + "SimDeck uninstalls the app and installs it again. Keychain items stay. This can't be undone."
        case .android:
            return "This deletes everything the app saved on this emulator, including sign-ins, settings, files "
                + "and the permissions it was given. This can't be undone."
        }
    }

    private func resetCache() {
        let target = targetApp
        hub.perform("Resetting app cache…") { device, controller in
            guard let capable = controller as? any AppDataCapable else {
                throw CommandError.unsupported("Resetting the app cache isn't available for this device.")
            }
            let app = try target.requireIdentifier(for: device.platform)
            let report = try await capable.clearAppCache(app: app, on: device)
            return AppDataSection.summary(of: report)
        }
    }

    private func deleteAllData() {
        let target = targetApp
        hub.perform("Deleting all app data…") { device, controller in
            guard let capable = controller as? any AppDataCapable else {
                throw CommandError.unsupported("Deleting app data isn't available for this device.")
            }
            let app = try target.requireIdentifier(for: device.platform)
            try await capable.deleteAllAppData(app: app, on: device)
            if device.platform == .ios {
                return "Deleted all data of \(app) and installed it again."
            }
            return "Deleted all data of \(app)."
        }
    }

    static func summary(of report: AppDataCacheReport) -> String {
        guard let bytes = report.bytesFreed else {
            return "Cleared the cache of \(report.app)."
        }
        if report.itemsRemoved == 0 {
            return "The cache of \(report.app) was already empty."
        }
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return "Cleared \(formatter.string(fromByteCount: bytes)) of cache for \(report.app)."
    }
}
#endif
