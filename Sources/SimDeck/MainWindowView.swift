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

    @State private var searching = false
    @State private var setup = false
    @AppStorage("onboardingDone") private var completed = false
    @State private var query = ""
    private var pick = FeatureGroupPick()

    var body: some View {
        @Bindable var hub = hub
        NavigationSplitView {
            DeviceSidebar(selection: $hub.selectedDeviceID)
                .navigationSplitViewColumnWidth(min: 210, ideal: 240, max: 320)
        } detail: {
            switch hub.historyPage {
            case .library: CaptureLibrary()
            case .builds: BuildHistory()
            case nil: DeviceDetail()
            }
        }
        .navigationTitle(hub.historyPage?.rawValue ?? (hub.selectedDevice == nil ? "SimDeck" : pick.value.title))
        .navigationSubtitle(subtitle)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button("Find action", systemImage: "magnifyingglass") { searching.toggle() }
                    .keyboardShortcut("k")
                    .popover(isPresented: $searching) {
                        VStack(alignment: .leading, spacing: 10) {
                            TextField("Find a tool or action", text: $query).textFieldStyle(.roundedBorder)
                            ScrollView {
                                ForEach(FeatureGroup.allCases) { group in
                                    ForEach(group.sections.filter {
                                        query.isEmpty || ($0.actionName + " " + group.title).localizedCaseInsensitiveContains(query)
                                    }) { action in
                                        Button {
                                            pick.value = group
                                            hub.historyPage = nil
                                            hub.requestedSection = action
                                            query = ""
                                            searching = false
                                        } label: {
                                            HStack {
                                                Label(action.actionName, systemImage: group.systemImage)
                                                Spacer()
                                                Text(group.title).foregroundStyle(.secondary)
                                            }.padding(6).contentShape(Rectangle())
                                        }.buttonStyle(.plain)
                                    }
                                }
                            }
                        }.padding().frame(width: 350, height: 360)
                    }.disabled(hub.selectedDevice == nil)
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
                    Label("Dock panel", systemImage: "sidebar.right")
                }
                .help("Open this device in a separate panel")
                .disabled(hub.selectedDevice == nil)

                Button("Setup", systemImage: "checklist") { setup = true }
                SettingsLink {
                    Label("Settings", systemImage: "gearshape")
                }
                .help("Settings")
            }
        }
        .frame(minWidth: 760, minHeight: 560)
        .sheet(isPresented: $setup) {
            SetupAssistant().environment(hub)
        }
        .onChange(of: hub.hasScanned, initial: true) {
            if hub.hasScanned && !completed && !hub.isPreview && AppVisibility.showInDock { setup = true }
        }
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
    private var pick = FeatureGroupPick()
    @Binding var selection: String?

    init(selection: Binding<String?>) {
        _selection = selection
    }

    /// Clicking empty space in a list clears its selection; keep the current device instead.
    private var keptSelection: Binding<String?> {
        Binding(
            get: { selection },
            set: { newValue in
                if let newValue { hub.historyPage = nil; selection = newValue }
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
            if !hub.devices.isEmpty {
                Section("Tools") {
                    ForEach(Array(FeatureGroup.allCases.enumerated()), id: \.element) { index, group in
                        sidebarButton(group.title, group.systemImage, selected: hub.historyPage == nil && pick.value == group) {
                            hub.historyPage = nil
                            pick.value = group
                        }.keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: [.command, .option])
                    }
                }
            }
            Section("History") {
                ForEach(HistoryPage.allCases, id: \.self) { page in
                    sidebarButton(page.rawValue, page.symbol, selected: hub.historyPage == page) { hub.historyPage = page }
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            problems
            SettingsLink { Label("Settings", systemImage: "gearshape") }
                .buttonStyle(.plain).frame(maxWidth: .infinity, alignment: .leading).padding(16)
        }
    }

    private func sidebarButton(_ title: String, _ icon: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Image(systemName: icon).frame(width: 22)
                Text(title)
                Spacer()
            }
            .foregroundStyle(selected ? Color.accentColor : .primary)
            .padding(.vertical, 6).padding(.horizontal, 8)
            .background(Color.accentColor.opacity(selected ? 0.14 : 0), in: Capsule())
            .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? [.isSelected] : [])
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
                Label("Dock panel", systemImage: "sidebar.right")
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
        /// A device's own window: floating identity header, navigation capsule and one
        /// content card holding the plain sections.
        case compact
    }

    let device: Device
    let layout: Style
    let windowActions: DevicePanelWindowActions?
    @Environment(DeviceHub.self) private var hub
    @Environment(\.accessibilityReduceMotion) private var systemMotion
    @AppStorage("appMotion") private var appMotion = false
    private var reduceMotion: Bool { systemMotion || appMotion }
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.simDeckForceOpaque) private var forceOpaque

    init(device: Device, layout: Style, windowActions: DevicePanelWindowActions? = nil) {
        self.device = device
        self.layout = layout
        self.windowActions = windowActions
    }

    private var pick = FeatureGroupPick()
    @State private var output = FeatureSectionID.screenshot
    private var padding: CGFloat { layout == .wide ? 20 : 8 }

    var body: some View {
        Group {
            if layout == .wide {
                wide
            } else {
                compact
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            if layout == .compact && (reduceTransparency || forceOpaque) {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color(nsColor: .windowBackgroundColor))
                    .ignoresSafeArea()
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: hub.status)
    }

    // MARK: Wide (main window detail)

    private var wide: some View {
        VStack(alignment: .leading, spacing: 14) {
            if pick.value == .networking {
                NetworkSection(workspace: true).id(device.id).onAppear { hub.requestedSection = nil }
            } else {
                HStack {
                    header
                    if pick.value.needsApp { TargetAppFields().frame(maxWidth: 420) }
                }
                GeometryReader { geometry in
                    HStack(alignment: .top, spacing: 20) {
                        if geometry.size.width >= 665 && [.captures, .design, .accessibility].contains(pick.value) {
                            CaptureCanvas(device: device).id(device.id)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                            inspector.frame(width: 330)
                        } else { inspector }
                    }
                }
            }
        }.padding(padding)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            StatusLine()
                .frame(maxWidth: 560)
                .padding(.horizontal, padding)
                .padding(.bottom, 12)
                .frame(maxWidth: .infinity)
        }
    }

    private var inspector: some View {
        ScrollViewReader { proxy in
            ScrollView {
                if pick.value == .captures {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Output").font(.title3.bold())
                        Picker("Output", selection: $output) {
                            Text("Screenshot").tag(FeatureSectionID.screenshot)
                            Text("Frame").tag(FeatureSectionID.framedScreenshot)
                            Text("Video & GIF").tag(FeatureSectionID.screenRecording)
                        }.labelsHidden().pickerStyle(.segmented)
                        output.view.environment(\.sectionCardStyle, .plain)
                        if output != .screenRecording && RecordingSectionModel.shared.session != nil {
                            RecordingSection()
                        }
                    }.padding(16).background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 20))
                } else {
                    FeatureCards().padding(.bottom, padding)
                }
            }
            .id(pick.value)
            .task(id: hub.requestedSection) {
                if let section = hub.requestedSection, pick.value.sections.contains(section) {
                    await Task.yield()
                    if pick.value == .captures { output = section }
                    else { proxy.scrollTo(section, anchor: .top) }
                    hub.requestedSection = nil
                }
            }
        }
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
                HStack(spacing: 5) {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 6, height: 6)
                        .accessibilityHidden(true)
                    Text(device.osVersion)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(device.name), \(device.osVersion), running")
    }

    // MARK: Compact (dedicated device panel)

    private var compact: some View {
        VStack(spacing: 8) {
            HStack(spacing: 4) {
                compactDeviceInfoRow
                if let actions = windowActions {
                    Button { actions.keepOnTop.wrappedValue.toggle() } label: {
                        Image(systemName: actions.keepOnTop.wrappedValue ? "pin.fill" : "pin")
                            .foregroundStyle(actions.keepOnTop.wrappedValue ? Color.accentColor : .primary)
                            .frame(width: 28, height: 28)
                    }.help(actions.keepOnTop.wrappedValue ? "Unpin" : "Keep on top")
                    Button { actions.isCollapsed.wrappedValue = true } label: {
                        Image(systemName: "minus").frame(width: 28, height: 28)
                    }.help("Collapse panel")
                }
            }.buttonStyle(.plain).padding(.trailing, 10)
            tabBar
            contentCard
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 8)
        .background {
            PanelDragSurface()
        }
        .simDeckCard(cornerRadius: 24)
        // Sit under the hidden titlebar so the floating capsule starts right at
        // the top edge, without an empty strip above it.
        .ignoresSafeArea(.container, edges: .top)
    }

    /// Drag the device label when the panel is free floating.
    private var compactDeviceInfoRow: some View {
        HStack(spacing: 8) {
            SimDeckIconTile(systemImage: DevicePicker.symbol(for: device),
                            color: DevicePicker.color(for: device), size: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(device.name)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                HStack(spacing: 4) {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 5.5, height: 5.5)
                        .accessibilityHidden(true)
                    Text(device.osVersion + (windowActions?.placement.wrappedValue == .free ? " · Free floating" : windowActions?.dockingStatus.isEmpty == false ? " · Waiting" : " · Following"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .background {
            PanelDragSurface()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(device.name), \(device.osVersion), running")
    }

    @ViewBuilder
    private var tabBar: some View {
        if let windowActions {
            FeatureTabBar {
                DevicePanelMoreMenu(actions: windowActions)
            }
        } else {
            FeatureTabBar()
        }
    }

    /// One card for all of the picked group's sections: target app selector,
    /// scrolling plain sections, and the result toast at the bottom.
    private var contentCard: some View {
        VStack(spacing: 0) {

            if pick.value.needsApp {
                TargetAppFields(presentation: .embedded)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                SimDeckHairline()
                    .padding(.horizontal, 10)
            }
            ScrollView {
                FeatureCards(spacing: 0)
                    .environment(\.sectionCardStyle, .plain)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 2)
            }
            .id(pick.value)
            .scrollIndicators(.automatic)
            if hub.status != nil {
                SimDeckHairline()
                    .padding(.horizontal, 10)
                StatusLine()
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.93), in: RoundedRectangle(cornerRadius: 16))
    }
}
#endif
