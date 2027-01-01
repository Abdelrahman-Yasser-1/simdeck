#if os(macOS)
import AppKit
import SimDeckCore
import SwiftUI

/// Slows down or cuts the network on Android emulators. iOS simulators share the Mac's
/// network, so they get the steps for Apple's Network Link Conditioner instead of buttons.
struct NetworkSection: View {
    @Environment(DeviceHub.self) private var hub
    @AppStorage("networkSpeedProfile") private var profile: NetworkProfile = .umts

    var workspace = false

    var body: some View {
        if let device = hub.selectedDevice {
            @Bindable var session = hub.traffic.session(device.id)
            if workspace {
                HStack {
                    Label(device.name, systemImage: DevicePicker.symbol(for: device))
                        .lineLimit(1)
                    Spacer()
                    Button("Device speed", systemImage: "speedometer") { showSpeed.toggle() }
                        .popover(isPresented: $showSpeed) { speed.frame(width: 330).padding() }
                }
                Picker("Source", selection: $session.showMonitor) {
                    Text("Network Monitor").tag(true)
                    Text("HAR & Samples").tag(false)
                }.labelsHidden().pickerStyle(.segmented)
                if session.showMonitor {
                    NetworkMonitorSection(workspace: true)
                } else {
                    TrafficInspector(session: session)
                }
            } else {
                SectionCard(title: "HAR & Samples", systemImage: "waveform.path.ecg") {
                    TrafficInspector(session: session, compact: true)
                }
                speed
            }
        } else { speed }
    }

    @State private var showSpeed = false
    private var speed: some View {
        SectionCard(title: "Network speed", systemImage: "antenna.radiowaves.left.and.right") {
            switch hub.selectedDevice?.platform {
            case .android?:
                androidControls
            case .ios?:
                DisclosureGroup("Network Link Conditioner") { iosHowTo }
            case nil:
                UnavailableNote("Pick a running simulator or emulator first.")
            }
        }
    }

    private var androidControls: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Picker("Speed", selection: $profile) {
                    ForEach(NetworkProfile.allCases) { item in
                        Text(item.displayName).tag(item)
                    }
                }
                .labelsHidden()
                Button("Apply") { apply(profile) }
                    .simDeckProminentButton()
            }
            UnavailableNote(profile.detail)
            HStack {
                Button("Go offline") {
                    profile = .offline
                    apply(.offline)
                }
                Button("Back to full speed") {
                    profile = .full
                    apply(.full)
                }
            }
            .controlSize(.small)
        }
        .disabled(hub.isBusy)
    }

    private var iosHowTo: some View {
        VStack(alignment: .leading, spacing: 6) {
            UnavailableNote(NetworkSupport.iosUnsupportedReason
                + " To test a slow or missing connection, use Apple's Network Link Conditioner:")
            ForEach(Array(NetworkSupport.iosHowTo.enumerated()), id: \.offset) { index, step in
                Text(String(index + 1) + ". " + step)
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Link("Open Apple's developer downloads", destination: NetworkSupport.iosDownloadsPage)
                .font(.caption)
            if let pane = installedLinkConditioner {
                Button("Open Network Link Conditioner") {
                    _ = NSWorkspace.shared.open(pane)
                }
                .controlSize(.small)
            }
        }
    }

    /// The installed Network Link Conditioner, if any.
    private var installedLinkConditioner: URL? {
        NetworkSupport.linkConditionerPaths(home: FileManager.default.homeDirectoryForCurrentUser)
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }

    private func apply(_ chosen: NetworkProfile) {
        hub.perform("Setting the network to \(chosen.displayName)…") { device, controller in
            guard let network = controller as? any NetworkCapable else {
                throw CommandError.unsupported("This device's network speed can't be changed from here.")
            }
            try await network.applyNetworkProfile(chosen, on: device)
            return chosen == .offline
                ? "Offline: Wi-Fi and mobile data are off."
                : "Network set to \(chosen.displayName)."
        }
    }
}
#endif
