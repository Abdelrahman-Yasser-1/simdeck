#if os(macOS)
import AppKit
import SimDeckCore
import SwiftUI

/// A device's own window: that device's tools only, compact and tall, kept above other
/// windows (such as the Simulator) unless "Keep on Top" is turned off. One window per
/// device; several can be open side by side. Its actions always go to its own device,
/// and it shows its own results, because it works through a hub pinned to that device.
struct DeviceWindowView: View {
    /// The device ID this window was opened for.
    let deviceID: String?
    @Environment(DeviceHub.self) private var hub
    @Environment(\.accessibilityReduceMotion) private var systemMotion
    @AppStorage("appMotion") private var appMotion = false
    private var reduceMotion: Bool { systemMotion || appMotion }
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.simDeckForceOpaque) private var forceOpaque
    @SceneStorage("deviceWindow.featureGroup") private var featureGroup: FeatureGroup = .captures
    @AppStorage private var keepOnTop: Bool
    @SceneStorage("deviceWindow.isCollapsed") private var isCollapsed = false
    /// The device's name and OS, kept so the title still says which device it was after it stops.
    @SceneStorage("deviceWindow.title") private var lastTitle = ""
    @AppStorage private var placement: PanelPlacement
    @State private var dockingStatus = ""

    init(deviceID: String?) {
        self.deviceID = deviceID
        _keepOnTop = AppStorage(wrappedValue: false, "deviceWindow.pin.\(deviceID ?? "none")")
        _placement = AppStorage(wrappedValue: .automatic, "deviceWindow.placement.\(deviceID ?? "none")")
    }

    private var runningDevice: Device? {
        guard let deviceID else { return nil }
        return hub.devices.first { $0.id == deviceID }
    }

    /// A collapsed saved state only applies while the device is running; when it stops,
    /// the window returns to its normal size so the not-running message has room.
    private var collapsed: Bool {
        isCollapsed && runningDevice != nil
    }

    var body: some View {
        content
            .environment(\.featureGroupSelection, $featureGroup)
            .frame(
                minWidth: collapsed ? DevicePanelMetrics.collapsedContentSize.width
                    : DevicePanelMetrics.expandedMinimum.width,
                idealWidth: collapsed ? DevicePanelMetrics.collapsedContentSize.width
                    : DevicePanelMetrics.defaultExpandedContentSize.width,
                minHeight: collapsed ? DevicePanelMetrics.collapsedContentSize.height
                    : DevicePanelMetrics.expandedMinimum.height,
                idealHeight: collapsed ? DevicePanelMetrics.collapsedContentSize.height
                    : DevicePanelMetrics.defaultExpandedContentSize.height)
            .background(WindowLevelSetter(floating: keepOnTop))
            .background(DevicePanelWindowConfigurator(
                collapsed: collapsed,
                reduceTransparency: reduceTransparency || forceOpaque,
                reduceMotion: reduceMotion))
            .navigationTitle(title)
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
            DeviceWindowContent(
                lastTitle: lastTitle,
                keepOnTop: $keepOnTop,
                isCollapsed: $isCollapsed,
                collapsed: collapsed,
                placement: $placement,
                dockingStatus: $dockingStatus)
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
    @Binding var keepOnTop: Bool
    @Binding var isCollapsed: Bool
    let collapsed: Bool
    @Binding var placement: PanelPlacement
    @Binding var dockingStatus: String
    @Environment(DeviceHub.self) private var hub
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openWindow) private var openWindow

    init(lastTitle: String,
         keepOnTop: Binding<Bool>,
         isCollapsed: Binding<Bool>,
         collapsed: Bool,
         placement: Binding<PanelPlacement>,
         dockingStatus: Binding<String>) {
        self.lastTitle = lastTitle
        _keepOnTop = keepOnTop
        _isCollapsed = isCollapsed
        self.collapsed = collapsed
        _placement = placement
        _dockingStatus = dockingStatus
    }

    var body: some View {
        if let device = hub.selectedDevice {
            let peers = hub.devices.filter { $0.platform == device.platform }
            let ambiguous = device.platform == .ios && peers.contains {
                $0.id != device.id && $0.name == device.name
            }
            let actions = DevicePanelWindowActions(
                placement: $placement,
                isCollapsed: $isCollapsed,
                keepOnTop: $keepOnTop,
                dockingStatus: dockingStatus,
                ambiguous: ambiguous,
                requestScreenRecording: { _ = CGRequestScreenCaptureAccess() },
                openMainWindow: { SimDeckWindows.showMain(using: openWindow) },
                closeWindow: { dismiss() })
            Group {
                if collapsed {
                    CollapsedDevicePanel(device: device, actions: actions)
                } else {
                    DevicePanelBody(device: device, layout: .compact, windowActions: actions)
                }
            }
            .ignoresSafeArea(.container, edges: .top)
            .modifier(PanelDocking(
                device: device,
                ambiguous: ambiguous,
                soleDevice: peers.count == 1,
                keepOnTop: keepOnTop,
                placement: $placement,
                status: $dockingStatus))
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
