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

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            OnboardingView()
            VStack(alignment: .leading, spacing: 8) {
                DevicePicker()
                TargetAppFields()
            }
            FeatureTabBar()
            ScrollView {
                FeatureCards()
                    .padding(.bottom, 4)
            }
            .scrollIndicators(.automatic)
            // A fixed height: the menu bar window sizes itself to its content, and a
            // scroll view with only a maximum collapses to a sliver there.
            .frame(height: Self.cardsHeight)
            StatusLine()
            footer
        }
        .padding(12)
        .frame(width: 380)
        .animation(.smooth(duration: 0.25), value: hub.status)
        .onAppear {
            hub.startPolling()
            MainWindowOpener.shared.openWindow = openWindow
        }
    }

    /// Room for the cards: up to 560 pt, less on short screens so the whole panel fits.
    static var cardsHeight: CGFloat {
        let screen = NSScreen.main?.visibleFrame.height ?? 900
        return min(560, max(260, screen - 360))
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
        HStack {
            SettingsLink {
                Label("Settings", systemImage: "gearshape")
            }
            Spacer()
            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                Label("Quit", systemImage: "power")
            }
            .help("Quit SimDeck")
        }
        .controlSize(.small)
        .simDeckButtonStyle()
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

/// The app that deep links, permissions and app data act on.
struct TargetAppFields: View {
    @Environment(DeviceHub.self) private var hub
    @AppStorage(SettingsKey.iosBundleID) private var iosBundleID = ""
    @AppStorage(SettingsKey.androidPackage) private var androidPackage = ""

    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 6) {
                TextField("iOS bundle ID, such as com.example.app", text: $iosBundleID)
                TextField("Android package, such as com.example.app", text: $androidPackage)
            }
            .textFieldStyle(.roundedBorder)
            .padding(.top, 6)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "shippingbox")
                    .foregroundStyle(.secondary)
                Text("Target app")
                Spacer(minLength: 6)
                Text(summary)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .font(.callout)
        .padding(.horizontal, 4)
    }

    /// The identifier that applies to the picked device, so the row shows what actions will use.
    private var summary: String {
        let value: String
        switch hub.selectedDevice?.platform {
        case .android: value = androidPackage
        case .ios: value = iosBundleID
        case nil: value = iosBundleID.isEmpty ? androidPackage : iosBundleID
        }
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? "Not set" : trimmed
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
