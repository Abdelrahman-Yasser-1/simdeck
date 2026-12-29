#if os(macOS)
import AppKit
import SimDeckCore
import SwiftUI

struct SettingsView: View {
    @Environment(DeviceHub.self) private var hub
    @AppStorage(SettingsKey.xcrunPath) private var xcrunPath = ""
    @AppStorage(SettingsKey.adbPath) private var adbPath = ""
    @AppStorage(SettingsKey.saveFolder) private var saveFolder = ""

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    SimDeckAppGlyph(size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("SimDeck").font(.title3.weight(.semibold))
                        Text("iOS simulators and Android emulators, from the menu bar.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }
            Section {
                TextField("xcrun path (leave empty to find it)", text: $xcrunPath)
                found(hub.xcrunURL, missing: "xcrun not found")
                TextField("adb path (leave empty to find it)", text: $adbPath)
                found(hub.adbURL, missing: "adb not found. SimDeck looks in ANDROID_HOME, ANDROID_SDK_ROOT, ~/Library/Android/sdk and Homebrew.")
            } header: {
                SettingsHeader(title: "Tools", systemImage: "hammer.fill", color: .blue)
            }
            Section {
                HStack {
                    Text(AppSettings.saveFolder.path)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Choose…", action: chooseFolder)
                }
            } header: {
                SettingsHeader(title: "Saving", systemImage: "folder.fill", color: .orange)
            } footer: {
                Text("Screenshots, recordings and framed images are saved here.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .onChange(of: xcrunPath) { _, _ in hub.reloadTools() }
        .onChange(of: adbPath) { _, _ in hub.reloadTools() }
    }

    @ViewBuilder
    private func found(_ url: URL?, missing: String) -> some View {
        if let url {
            Label("Using \(url.path)", systemImage: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.green)
        } else {
            Label(missing, systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.orange)
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Use Folder"
        if panel.runModal() == .OK, let url = panel.url {
            saveFolder = url.path
        }
    }
}

/// A section title with a small coloured icon tile, as in System Settings.
private struct SettingsHeader: View {
    let title: String
    let systemImage: String
    let color: Color

    var body: some View {
        HStack(spacing: 6) {
            SimDeckIconTile(systemImage: systemImage, color: color, size: 18)
            Text(title)
        }
    }
}
#endif
