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
            Section("Tools") {
                TextField("xcrun path (leave empty to find it)", text: $xcrunPath)
                found(hub.xcrunURL, missing: "xcrun not found")
                TextField("adb path (leave empty to find it)", text: $adbPath)
                found(hub.adbURL, missing: "adb not found. SimDeck looks in ANDROID_HOME, ANDROID_SDK_ROOT, ~/Library/Android/sdk and Homebrew.")
            }
            Section("Saving") {
                HStack {
                    Text(AppSettings.saveFolder.path)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Choose…", action: chooseFolder)
                }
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
            Label("Using \(url.path)", systemImage: "checkmark.circle")
                .font(.caption)
                .foregroundStyle(.green)
        } else {
            Label(missing, systemImage: "exclamationmark.triangle")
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
#endif
