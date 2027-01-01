#if os(macOS)
import AppKit
import SimDeckCore
import SwiftUI

struct SettingsView: View {
    @Environment(DeviceHub.self) private var hub
    @AppStorage(SettingsKey.xcrunPath) private var xcrunPath = ""
    @AppStorage(SettingsKey.adbPath) private var adbPath = ""
    @AppStorage(SettingsKey.saveFolder) private var saveFolder = ""
    @AppStorage(SettingsKey.showInMenuBar) private var showInMenuBar = true
    @AppStorage(SettingsKey.showInDock) private var showInDock = true

    @State private var page: String? = "General"
    @AppStorage("followActiveDevice") private var active = true
    @AppStorage("deviceWindow.gap") private var gap = 18.0
    @AppStorage("reduceGlass") private var reduced = false
    @AppStorage("appMotion") private var motion = false
    @AppStorage("appTheme") private var theme = "System"
    @AppStorage("slowRequest") private var threshold = 500
    @AppStorage("trafficType") private var scope = "All"
    @AppStorage("hideBodies") private var hidden = false
    @AppStorage("screenshotCopyToClipboard") private var copy = true

    var body: some View {
        NavigationSplitView {
            List(selection: $page) {
                ForEach(["General", "Device panel", "Network", "Captures", "Shortcuts", "Developer tools"], id: \.self)
                { name in
                    Label(name, systemImage: icon(name)).tag(name)
                }
            }.navigationSplitViewColumnWidth(175)
        } detail: {
            preferences.navigationTitle(page ?? "General")
        }.frame(width: 710, height: 540)
    }

    private func icon(_ name: String) -> String {
        switch name {
        case "General": "gear"
        case "Device panel": "sidebar.right"
        case "Network": "waveform.path.ecg"
        case "Captures": "camera"
        case "Shortcuts": "keyboard"
        default: "hammer"
        }
    }

    private var preferences: some View {
        Form {
            switch page ?? "General" {
            case "General":
                Section {
                    HStack(spacing: 12) {
                        SimDeckAppGlyph(size: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("SimDeck").font(.title3.weight(.semibold))
                            Text("Tools for iOS simulators and Android emulators.")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
                Section {
                    Toggle(
                        "Show in menu bar",
                        isOn: Binding(
                            get: { showInMenuBar },
                            set: { AppVisibility.setShowInMenuBar($0) }))
                    Toggle(
                        "Show in Dock",
                        isOn: Binding(
                            get: { showInDock },
                            set: { AppVisibility.setShowInDock($0) }))
                } header: {
                    SettingsHeader(title: "Where SimDeck shows", systemImage: "macwindow", color: .purple)
                } footer: {
                    Text(
                        "One of the two always stays on, so you can always get back to SimDeck. Without the Dock icon, open the SimDeck window from the menu bar icon."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
                Section("Appearance") {
                    Picker("Theme", selection: $theme) {
                        ForEach(["System", "Light", "Dark"], id: \.self) { Text($0) }
                    }
                    Toggle("Reduce transparency", isOn: $reduced)
                    Toggle("Reduce motion", isOn: $motion)
                }
            case "Device panel":
                Section("Selection") {
                    Toggle("Follow active device", isOn: $active)
                    Text(
                        "Switch the workspace and menu bar to the focused device. Each separate panel keeps its own target."
                    )
                    .font(.caption).foregroundStyle(.secondary)
                    if !hub.devices.isEmpty { DevicePicker() }
                }
                if let device = hub.selectedDevice {
                    PanelPreferences(id: device.id, name: device.name).id(device.id)
                } else {
                    Text("Start a device to adjust its placement and pinning.")
                }
                Section("All panels") {
                    HStack {
                        Slider(value: $gap, in: 6...56, step: 1) { Text("Gap") }
                        Text("\(Int(gap)) pt").monospacedDigit()
                    }
                    Button("Restore panel defaults") {
                        active = true
                        gap = 18
                        if let id = hub.selectedDeviceID {
                            UserDefaults.standard.removeObject(forKey: "deviceWindow.placement." + id)
                            UserDefaults.standard.removeObject(forKey: "deviceWindow.pin." + id)
                        }
                    }
                }
            case "Network":
                Section("Inspector") {
                    Picker("Slow request", selection: $threshold) {
                        ForEach([250, 500, 1000], id: \.self) { Text("\($0) ms") }
                    }
                    Picker("Show requests", selection: $scope) {
                        ForEach(["All", "Non-images", "Images"], id: \.self) { Text($0) }
                    }
                    Toggle("Hide response bodies", isOn: $hidden)
                    Text(
                        "Reports omit credentials in URLs, query strings and authorization headers. Bodies can contain private information. Hide them to exclude them from reports."
                    )
                    .font(.caption).foregroundStyle(.secondary)
                }
                if let device = hub.selectedDevice {
                    Section(device.name) {
                        let session = hub.traffic.session(device.id)
                        if session.sample {
                            Toggle("Pause sample traffic", isOn: Bindable(session).paused)
                        }
                        Button("Clear requests") { session.clear() }.disabled(session.rows.isEmpty)
                    }
                }
            case "Captures":
                Section("Screenshots") { Toggle("Copy to clipboard", isOn: $copy) }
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
            case "Shortcuts":
                ShortcutsSection()
            default:
                Section {
                    TextField("xcrun path (leave empty to find it)", text: $xcrunPath)
                    found(hub.xcrunURL, missing: "xcrun not found")
                    TextField("adb path (leave empty to find it)", text: $adbPath)
                    found(
                        hub.adbURL,
                        missing:
                            "adb not found. SimDeck looks in ANDROID_HOME, ANDROID_SDK_ROOT, ~/Library/Android/sdk and Homebrew."
                    )
                } header: {
                    SettingsHeader(title: "Tools", systemImage: "hammer.fill", color: .blue)
                }
                Section("Window detection") {
                    Button("Screen Recording settings…") {
                        if let url = URL(
                            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
                        {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    Text("Window titles help distinguish devices when several are running.").font(.caption)
                }
            }
        }
        .formStyle(.grouped)
        .toggleStyle(.switch)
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

private struct PanelPreferences: View {
    let id: String
    let name: String
    @Environment(\.openWindow) private var openWindow
    @AppStorage var placement: PanelPlacement
    @AppStorage var pinned: Bool
    @AppStorage var previous: PanelPlacement

    init(id: String, name: String) {
        self.id = id
        self.name = name
        _placement = AppStorage(wrappedValue: .automatic, "deviceWindow.placement." + id)
        _previous = AppStorage(wrappedValue: .automatic, "deviceWindow.previous." + id)
        _pinned = AppStorage(wrappedValue: false, "deviceWindow.pin." + id)
    }

    var body: some View {
        Section(name) {
            Toggle(
                "Follow device",
                isOn: Binding(
                    get: { placement != .free },
                    set: { follow in
                        if !follow { previous = placement }
                        placement = follow ? previous : .free
                    }))
            Toggle("Pin above other windows", isOn: $pinned)
            Picker("Position", selection: $placement) {
                ForEach(PanelPlacement.allCases, id: \.self) { Text($0.rawValue) }
            }
            Button("Open device panel") { SimDeckWindows.showDevice(id, using: openWindow) }
        }
    }
}
#endif
