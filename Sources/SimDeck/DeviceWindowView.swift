#if os(macOS)
import AppKit
import SimDeckCore
import SwiftUI

/// A device's own window: that device's tools only, compact and tall, kept above other
/// windows (such as the Simulator) unless "Keep on top" is turned off. One window per
/// device; several can be open side by side. Its actions always go to its own device,
/// and it shows its own results, because it works through a hub pinned to that device.
struct DeviceWindowView: View {
    /// The device ID this window was opened for.
    let deviceID: String?
    @Environment(DeviceHub.self) private var hub
    @SceneStorage("deviceWindow.featureGroup") private var featureGroup: FeatureGroup = .capture
    @SceneStorage("deviceWindow.keepOnTop") private var keepOnTop = true
    /// The device's name and OS, kept so the title still says which device it was after it stops.
    @SceneStorage("deviceWindow.title") private var lastTitle = ""

    init(deviceID: String?) {
        self.deviceID = deviceID
    }

    private var runningDevice: Device? {
        guard let deviceID else { return nil }
        return hub.devices.first { $0.id == deviceID }
    }

    var body: some View {
        content
            .environment(\.featureGroupSelection, $featureGroup)
            .frame(minWidth: 380, idealWidth: 420, minHeight: 480, idealHeight: 780)
            .background(WindowLevelSetter(floating: keepOnTop))
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Toggle(isOn: $keepOnTop) {
                        Label("Keep on Top", systemImage: keepOnTop ? "pin.fill" : "pin")
                    }
                    .toggleStyle(.button)
                    .help(keepOnTop
                        ? "Kept above other windows. Click to let other windows cover it."
                        : "Keep this window above other windows, such as the Simulator")
                }
            }
            .onChange(of: runningDevice, initial: true) { _, device in
                if let device {
                    lastTitle = Self.title(for: device)
                }
            }
            .onAppear { hub.startPolling() }
    }

    @ViewBuilder
    private var content: some View {
        if let deviceID {
            DeviceWindowContent(lastTitle: lastTitle)
                .environment(DeviceHub.pinned(to: deviceID, parent: hub))
        } else {
            ContentUnavailableView {
                Label("No device", systemImage: "iphone.slash")
            } description: {
                Text("Open a device's window from the sidebar of the SimDeck window or from the menu bar.")
            }
        }
    }

    private var title: String {
        if let device = runningDevice { return Self.title(for: device) }
        return lastTitle.isEmpty ? "Device" : lastTitle
    }

    static func title(for device: Device) -> String {
        "\(device.name) · \(device.osVersion)"
    }
}

/// The inside of a device window, reading the pinned hub: the device's tools, or a clear
/// note when the device isn't running (any more).
private struct DeviceWindowContent: View {
    let lastTitle: String
    @Environment(DeviceHub.self) private var hub
    @Environment(\.dismiss) private var dismiss

    init(lastTitle: String) {
        self.lastTitle = lastTitle
    }

    var body: some View {
        if let device = hub.selectedDevice {
            let peers = hub.devices.filter { $0.platform == device.platform }
            let ambiguous = device.platform == .ios && peers.contains {
                $0.id != device.id && $0.name == device.name
            }
            DevicePanelBody(device: device, layout: .compact)
                .modifier(PanelDocking(device: device, ambiguous: ambiguous, soleDevice: peers.count == 1))
        } else if !hub.hasScanned {
            ProgressView("Looking for the device…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ContentUnavailableView {
                Label(notRunningTitle, systemImage: "iphone.slash")
            } description: {
                Text("Boot it again and its tools come back here. You can also close this window.")
            } actions: {
                Button("Close Window") { dismiss() }
                    .simDeckButtonStyle()
            }
        }
    }

    private var notRunningTitle: String {
        let name = lastTitle.components(separatedBy: " · ").first ?? ""
        return name.isEmpty ? "This device isn't running" : "\(name) isn't running"
    }
}
#endif
