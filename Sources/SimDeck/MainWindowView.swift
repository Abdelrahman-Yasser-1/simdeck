#if os(macOS)
import AppKit
import SimDeckCore
import SwiftUI

/// The main window: running devices in a sidebar, grouped iOS and Android, and the picked
/// device's tools on the right. The sidebar pick is the same "current device" the menu bar
/// panel and the global shortcuts use, so the three always agree.
struct MainWindowView: View {
    @Environment(DeviceHub.self) private var hub
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        @Bindable var hub = hub
        NavigationSplitView {
            DeviceSidebar(selection: $hub.selectedDeviceID)
                .navigationSplitViewColumnWidth(min: 210, ideal: 240, max: 320)
        } detail: {
            DeviceDetail()
        }
        .navigationTitle("SimDeck")
        .navigationSubtitle(subtitle)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    Task { await hub.refresh() }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .help("Refresh the device list")

                Button {
                    if let id = hub.selectedDevice?.id {
                        SimDeckWindows.showDevice(id, using: openWindow)
                    }
                } label: {
                    Label("Open in Its Own Window", systemImage: "macwindow.on.rectangle")
                }
                .help("Open this device in its own small window that stays on top")
                .disabled(hub.selectedDevice == nil)

                SettingsLink {
                    Label("Settings", systemImage: "gearshape")
                }
                .help("Settings")
            }
        }
        .frame(minWidth: 760, minHeight: 560)
        .onAppear {
            MainWindowOpener.shared.openWindow = openWindow
            hub.startPolling()
            // Without a Dock icon SimDeck is a menu bar app: don't greet the user with a
            // window at launch. Opening it later from the menu bar works as usual.
            if !AppVisibility.showInDock, Date().timeIntervalSince(AppVisibility.launchDate) < 3 {
                dismissWindow(id: SimDeckWindowID.main)
            }
        }
    }

    private var subtitle: String {
        switch hub.devices.count {
        case 0: return "No devices running"
        case 1: return "1 device running"
        default: return "\(hub.devices.count) devices running"
        }
    }
}

/// Running devices, grouped by platform, with a button to open each in its own window.
struct DeviceSidebar: View {
    @Environment(DeviceHub.self) private var hub
    @Binding var selection: String?

    init(selection: Binding<String?>) {
        _selection = selection
    }

    /// Clicking empty space in a list clears its selection; keep the current device instead.
    private var keptSelection: Binding<String?> {
        Binding(
            get: { selection },
            set: { newValue in
                if let newValue { selection = newValue }
            })
    }

    var body: some View {
        List(selection: keptSelection) {
            ForEach(DevicePlatform.allCases, id: \.self) { platform in
                let devices = hub.devices.filter { $0.platform == platform }
                if !devices.isEmpty {
                    Section(platform.displayName) {
                        ForEach(devices) { device in
                            DeviceSidebarRow(device: device, isSelected: selection == device.id)
                                .tag(device.id)
                        }
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .overlay {
            if hub.devices.isEmpty {
                // Small, because the detail beside it already explains what to do.
                VStack(spacing: 6) {
                    Image(systemName: "iphone.slash")
                        .font(.system(size: 22, weight: .regular))
                        .foregroundStyle(.tertiary)
                    Text("No devices running")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text("Booted simulators and emulators show up here.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 16)
                .accessibilityElement(children: .combine)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            problems
        }
    }

    /// Missing tools, such as no adb, in plain words under the list.
    @ViewBuilder
    private var problems: some View {
        if !hub.problems.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(DevicePlatform.allCases, id: \.self) { platform in
                    if let problem = hub.problems[platform] {
                        Label(problem, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// One device in the sidebar: platform tile, name and OS, and a pop-out button that
/// shows on hover and on the picked row.
struct DeviceSidebarRow: View {
    let device: Device
    let isSelected: Bool
    @Environment(\.openWindow) private var openWindow
    @State private var isHovering = false

    init(device: Device, isSelected: Bool) {
        self.device = device
        self.isSelected = isSelected
    }

    var body: some View {
        HStack(spacing: 10) {
            SimDeckIconTile(
                systemImage: DevicePicker.symbol(for: device),
                color: DevicePicker.color(for: device),
                size: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(device.name)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(device.osVersion)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Button {
                SimDeckWindows.showDevice(device.id, using: openWindow)
            } label: {
                Image(systemName: "macwindow.on.rectangle")
                    .font(.system(size: 12, weight: .medium))
            }
            .buttonStyle(.borderless)
            .help("Open \(device.name) in its own window")
            .accessibilityLabel("Open \(device.name) in its own window")
            .opacity(isHovering || isSelected ? 1 : 0)
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .contextMenu {
            Button {
                SimDeckWindows.showDevice(device.id, using: openWindow)
            } label: {
                Label("Open in Its Own Window", systemImage: "macwindow.on.rectangle")
            }
        }
    }
}

/// The right side of the main window: the picked device's tools, the welcome checks
/// when nothing runs, or a hint to pick a device.
struct DeviceDetail: View {
    @Environment(DeviceHub.self) private var hub

    var body: some View {
        if let device = hub.selectedDevice {
            DevicePanelBody(device: device, layout: .wide)
        } else if hub.devices.isEmpty {
            GeometryReader { proxy in
                ScrollView {
                    VStack(spacing: 18) {
                        SimDeckAppGlyph(size: 56)
                        OnboardingView(alwaysShown: true)
                            .frame(maxWidth: 520)
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                }
            }
        } else {
            ContentUnavailableView {
                Label("Pick a device", systemImage: "sidebar.left")
            } description: {
                Text("Choose a simulator or an emulator in the sidebar to see its tools.")
            }
        }
    }
}

/// A device's tools in a window: target app, the tab bar, the cards, and the result
/// toast. The main window shows it wide, with a header; a device's own window shows it
/// compact. Cards go side by side when there's room.
struct DevicePanelBody: View {
    enum Style {
        /// The main window's detail: a header with the device, roomier padding.
        case wide
        /// A device's own window: no header (the title bar names the device).
        case compact
    }

    let device: Device
    let layout: Style
    @Environment(DeviceHub.self) private var hub

    init(device: Device, layout: Style) {
        self.device = device
        self.layout = layout
    }

    private var padding: CGFloat { layout == .wide ? 20 : 12 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                if layout == .wide {
                    header
                }
                TargetAppFields()
                    .frame(maxWidth: layout == .wide ? 560 : .infinity, alignment: .leading)
                FeatureTabBar()
                    .frame(maxWidth: layout == .wide ? 560 : .infinity, alignment: .leading)
            }
            .padding(.horizontal, padding)
            .padding(.top, layout == .wide ? 16 : 12)
            .padding(.bottom, 12)

            ScrollView {
                FeatureCards()
                    .padding(.horizontal, padding)
                    .padding(.bottom, padding)
            }
            .scrollIndicators(.automatic)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            StatusLine()
                .frame(maxWidth: 560)
                .padding(.horizontal, padding)
                .padding(.bottom, 12)
                .frame(maxWidth: .infinity)
        }
        .animation(.smooth(duration: 0.25), value: hub.status)
    }

    private var header: some View {
        HStack(spacing: 12) {
            SimDeckIconTile(
                systemImage: DevicePicker.symbol(for: device),
                color: DevicePicker.color(for: device),
                size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(device.name)
                    .font(.title2.weight(.semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(device.osVersion)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}
#endif
