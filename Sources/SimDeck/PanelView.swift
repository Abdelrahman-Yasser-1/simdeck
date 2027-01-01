#if os(macOS)
import AppKit
import SimDeckCore
import SwiftUI

/// The menu bar window: header, device chip, target app, the tab bar, then the
/// picked group's cards. It paints no background of its own, so the menu bar
/// window's system material (glass on macOS 26) shows through. It shares the current
/// device and its messages with the main window.
struct PanelView: View {
    @Environment(DeviceHub.self) private var hub
    @Environment(\.openWindow) private var openWindow
    @Environment(\.accessibilityReduceMotion) private var systemMotion
    @AppStorage("appMotion") private var appMotion = false
    private var reduceMotion: Bool { systemMotion || appMotion }
    private var pick = FeatureGroupPick()
    @State private var allTools = false
    init(showTools: Bool = false) { _allTools = State(initialValue: showTools) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if hub.devices.isEmpty { OnboardingView() }
            VStack(alignment: .leading, spacing: 8) {
                DevicePicker()
                if allTools && pick.value.needsApp {
                    TargetAppFields()
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            if allTools {
                FeatureTabBar().frame(maxWidth: .infinity)
                contentCard
            } else if hub.selectedDevice != nil {
                quickActions
            }
            StatusLine()
            footer
        }
        .padding(12)
        .frame(width: 380)
        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: hub.status)
        .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: pick.value)
        .onAppear {
            hub.startPolling()
            MainWindowOpener.shared.openWindow = openWindow
        }
    }

    private var quickActions: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ScreenshotSection()
                Divider()
                RecordingSection()
                Divider()
                AppearanceSection()
                Divider()
                ForEach([FeatureSectionID.deepLinks, .network, .location]) { action in
                    if let group = FeatureGroup.allCases.first(where: { $0.sections.contains(action) }) {
                        Button {
                            hub.historyPage = nil
                            pick.value = group
                            hub.requestedSection = action
                            SimDeckWindows.showMain(using: openWindow)
                        } label: {
                            HStack {
                                Label(action.actionName, systemImage: group.systemImage)
                                Spacer()
                                Image(systemName: "arrow.up.right").foregroundStyle(.secondary)
                            }.padding(.vertical, 9).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
                if let id = hub.selectedDeviceID, let last = hub.captureFiles[id] {
                    Divider()
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([last])
                    } label: {
                        Label(last.lastPathComponent, systemImage: "photo").lineLimit(1).truncationMode(.middle)
                    }.buttonStyle(.plain).padding(.vertical, 10).help("Reveal last capture")
                }
            }.environment(\.sectionCardStyle, .plain).padding(.horizontal, 14)
        }
        .frame(height: min(Self.cardsHeight, 408))
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.9), in: RoundedRectangle(cornerRadius: 18))
    }

    /// One card for the picked group: its plain sections separated by hairlines.
    /// This replaces the old stack of nested cards so the panel reads as one surface.
    private var contentCard: some View {
        ScrollView {
            FeatureCards(spacing: 0)
                .environment(\.sectionCardStyle, .plain)
                .padding(.horizontal, 14)
                .padding(.vertical, 2)
        }
        .id(pick.value)
        .scrollIndicators(.automatic)
        // A fixed height: the menu bar window sizes itself to its content, and a
        // scroll view with only a maximum collapses to a sliver there.
        .frame(height: Self.cardsHeight)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .simDeckCard(cornerRadius: 16)
    }

    /// Room for the cards, leaving space for the header, picker, tabs, status and
    /// footer so the whole panel fits comfortably on short screens.
    static var cardsHeight: CGFloat {
        let screen = NSScreen.main?.visibleFrame.height ?? 900
        return min(470, max(220, screen - 430))
    }

    private var header: some View {
        HStack(spacing: 10) {
            SimDeckAppGlyph()
            VStack(alignment: .leading, spacing: 0) {
                Text("SimDeck")
                    .font(.system(size: 15, weight: .bold))
                Text(runningText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            SimDeckCircleButton(systemImage: "macwindow", help: "Open the SimDeck window") {
                SimDeckWindows.showMain(using: openWindow)
            }
            SimDeckCircleButton(systemImage: "arrow.clockwise", help: "Refresh the device list") {
                Task { await hub.refresh() }
            }
        }
    }

    private var runningText: String {
        switch hub.devices.count {
        case 0: return "No devices running"
        case 1: return "1 device running"
        default: return "\(hub.devices.count) devices running"
        }
    }

    private var footer: some View {
        HStack(spacing: 2) {
            SettingsLink {
                footerLabel("Settings", systemImage: "gearshape")
            }
            .buttonStyle(.plain)
            .help("Open SimDeck settings")
            Spacer()
            Button(allTools ? "Quick actions" : "All tools") { allTools.toggle() }
                .controlSize(.small).simDeckButtonStyle()
            Spacer()
            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                footerLabel("Quit", systemImage: "power")
            }
            .buttonStyle(.plain)
            .help("Quit SimDeck")
            .accessibilityLabel("Quit SimDeck")
        }
        .padding(.horizontal, 2)
    }

    private func footerLabel(_ title: String, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}

/// The app's mark: the menu bar symbol on a blue-to-violet rounded square.
struct SimDeckAppGlyph: View {
    var size: CGFloat = 30

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
            .fill(LinearGradient(
                // Same blue to cyan as the app icon (assets/AppIcon.svg).
                colors: [Color(red: 0.11, green: 0.31, blue: 0.85), Color(red: 0.02, green: 0.71, blue: 0.83)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing))
            .overlay {
                BrandMarkView(size: size * 0.74)
                    .foregroundStyle(.white)
            }
            .overlay {
                RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.5)
            }
            .shadow(color: Color(red: 0.15, green: 0.45, blue: 0.9).opacity(0.25), radius: 4, y: 2)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Picks which simulator or emulator every action goes to: a glass chip with the
/// platform, name and OS, which opens a menu of running devices.
struct DevicePicker: View {
    @Environment(DeviceHub.self) private var hub
    @Environment(\.openWindow) private var openWindow

    private let chipShape = RoundedRectangle(cornerRadius: 14, style: .continuous)

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if hub.devices.isEmpty {
                HStack(alignment: .top, spacing: 10) {
                    SimDeckIconTile(systemImage: "iphone.slash", color: .gray, size: 30)
                    Text("No simulator or emulator is running. Boot one and it shows up here within a few seconds.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .simDeckGlass(in: chipShape)
            } else {
                HStack(spacing: 8) {
                    menu
                    if let device = hub.selectedDevice {
                        SimDeckCircleButton(
                            systemImage: "macwindow.on.rectangle",
                            help: "Open \(device.name) in its own window"
                        ) {
                            SimDeckWindows.showDevice(device.id, using: openWindow)
                        }
                    }
                }
            }
            ForEach(DevicePlatform.allCases, id: \.self) { platform in
                if let problem = hub.problems[platform] {
                    Label(problem, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// The chip: opens a menu of running devices.
    private var menu: some View {
        @Bindable var hub = hub
        return Menu {
            Picker("Device", selection: $hub.selectedDeviceID) {
                ForEach(hub.devices) { device in
                    Text("\(device.name) · \(device.osVersion)")
                        .tag(Optional(device.id))
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            chip(hub.selectedDevice)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .accessibilityLabel("Device")
        .accessibilityValue(hub.selectedDevice.map { "\($0.name), \($0.osVersion)" } ?? "None picked")
        .help("Pick the simulator or emulator to work with")
    }

    private func chip(_ device: Device?) -> some View {
        HStack(spacing: 10) {
            SimDeckIconTile(
                systemImage: device.map(Self.symbol(for:)) ?? "questionmark",
                color: device.map(Self.color(for:)) ?? .gray,
                size: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(device?.name ?? "Pick a device")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(device?.osVersion ?? "\(hub.devices.count) running")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(chipShape)
        .simDeckGlass(in: chipShape, interactive: true)
    }

    /// There's no Android symbol in SF Symbols, so Android gets a generic phone.
    static func symbol(for device: Device) -> String {
        device.platform == .ios ? "applelogo" : "smartphone"
    }

    static func color(for device: Device) -> Color {
        device.platform == .ios ? .blue : .green
    }
}

/// The identifier that applies to the picked device, so the target app chip shows what
/// actions will use. Kept separate from the view so the selection rule is testable.
struct TargetAppSummary: Equatable {
    /// "iOS bundle ID", "Android package" or "Target app" when nothing is set.
    let label: String
    /// The trimmed identifier, or nil when nothing relevant is set.
    let identifier: String?
    /// The field that applies to the picked device, when one is picked.
    let relevantPlatform: DevicePlatform?

    var isSet: Bool { identifier != nil }
    var displayValue: String { identifier ?? "Not set" }

    static func resolve(platform: DevicePlatform?,
                        iosBundleID: String,
                        androidPackage: String) -> TargetAppSummary {
        let ios = iosBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        let android = androidPackage.trimmingCharacters(in: .whitespacesAndNewlines)
        let label: String
        let value: String
        switch platform {
        case .ios:
            label = "iOS bundle ID"
            value = ios
        case .android:
            label = "Android package"
            value = android
        case nil:
            if !ios.isEmpty {
                label = "iOS bundle ID"
                value = ios
            } else if !android.isEmpty {
                label = "Android package"
                value = android
            } else {
                label = "Target app"
                value = ""
            }
        }
        return TargetAppSummary(
            label: label,
            identifier: value.isEmpty ? nil : value,
            relevantPlatform: platform)
    }
}

/// The app that deep links, permissions and app data act on. A compact row shows the
/// identifier relevant to the picked device; expanding reveals both editable fields.
struct TargetAppFields: View {
    enum Presentation {
        /// A standalone chip, as in the menu bar panel and the main window detail.
        case chip
        /// Inside the dedicated device panel's content card: no nested chip surface.
        case embedded
    }

    var presentation: Presentation = .chip
    @Environment(DeviceHub.self) private var hub
    @Environment(\.accessibilityReduceMotion) private var systemMotion
    @AppStorage("appMotion") private var appMotion = false
    private var reduceMotion: Bool { systemMotion || appMotion }
    @AppStorage(SettingsKey.iosBundleID) private var iosBundleID = ""
    @AppStorage(SettingsKey.androidPackage) private var androidPackage = ""
    @State private var isExpanded = false
    @State private var isHovered = false

    private var platform: DevicePlatform? { hub.selectedDevice?.platform }
    private var summary: TargetAppSummary {
        .resolve(platform: platform, iosBundleID: iosBundleID, androidPackage: androidPackage)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            summaryRow
            if isExpanded {
                VStack(alignment: .leading, spacing: 8) {
                    if platform != .android {
                        field(label: "iOS bundle ID", hint: "com.example.app",
                              text: $iosBundleID, isRelevant: platform == .ios)
                    }
                    if platform != .ios {
                        field(label: "Android package", hint: "com.example.app",
                              text: $androidPackage, isRelevant: platform == .android)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.top, 8)
                .padding(.bottom, 8)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .background {
            if presentation == .chip {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isHovered ? Color.primary.opacity(0.05) : Color.clear)
            }
        }
        .simDeckChipChrome(presentation == .chip)
        .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: isExpanded)
        .onHover { isHovered = $0 }
    }

    private var summaryRow: some View {
        Button {
            isExpanded.toggle()
        } label: {
            HStack(spacing: 8) {
                SimDeckSymbolBadge(systemImage: "shippingbox",
                                   color: summary.isSet ? .indigo : .gray,
                                   size: 21)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Text("Target app")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.primary)
                        if summary.label != "Target app" {
                            Text("· \(summary.label)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Text(summary.displayValue)
                        .font(.system(size: 11, weight: summary.isSet ? .medium : .regular,
                                      design: summary.isSet ? .monospaced : .default))
                        .foregroundStyle(summary.isSet ? Color.secondary : Color.secondary.opacity(0.75))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
            }
            .padding(.horizontal, presentation == .chip ? 8 : 2)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Target app")
        .accessibilityValue(summary.isSet ? "\(summary.label), \(summary.identifier ?? "")" : "\(summary.label), not set")
        .accessibilityHint(isExpanded ? "Collapse target app settings" : "Expand target app settings")
        .help("Bundle ID or Android package used by app actions")
    }

    private func field(label: String, hint: String, text: Binding<String>, isRelevant: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Text(label)
                    .font(.caption.weight(isRelevant ? .semibold : .regular))
                    .foregroundStyle(isRelevant ? Color.primary : Color.secondary)
                if isRelevant {
                    Text("In use")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.accentColor.opacity(0.12)))
                }
            }
            TextField(hint, text: text)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12, design: .monospaced))
                .accessibilityLabel(label)
                .help("The \(label.lowercased()) of the app on the \(label == "iOS bundle ID" ? "iOS" : "Android") device")
        }
    }
}

/// The result of the last action, in plain words, as a small toast.
struct StatusLine: View {
    @Environment(DeviceHub.self) private var hub

    var body: some View {
        if let status = hub.status {
            toast(status)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
        }
    }

    private func toast(_ status: DeviceHub.Status) -> some View {
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        return HStack(alignment: .firstTextBaseline, spacing: 7) {
            switch status {
            case .working(let text):
                ProgressView()
                    .controlSize(.mini)
                    .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
                Text(text)
            case .success(let text):
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Text(text)
                    .fixedSize(horizontal: false, vertical: true)
            case .failure(let text):
                Image(systemName: "xmark.octagon.fill")
                    .foregroundStyle(.red)
                Text(text)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            Spacer(minLength: 4)
            if status.isFinished {
                Button {
                    hub.dismissStatus()
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Hide this message")
                .accessibilityLabel("Hide this message")
            }
        }
        .font(.caption)
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .simDeckGlass(in: shape, tint: tint(status))
        .accessibilityElement(children: .combine)
    }

    private func tint(_ status: DeviceHub.Status) -> Color {
        switch status {
        case .working: return Color.accentColor.opacity(0.12)
        case .success: return Color.green.opacity(0.16)
        case .failure: return Color.red.opacity(0.16)
        }
    }
}
extension DeviceHub.Status {
    /// True once the action has ended, so its message can be closed.
    var isFinished: Bool {
        if case .working = self { return false }
        return true
    }
}
#endif
