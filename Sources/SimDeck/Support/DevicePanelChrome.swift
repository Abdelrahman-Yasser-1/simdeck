#if os(macOS)
import AppKit
import SimDeckCore
import SwiftUI

/// Geometry for the dedicated device panel's expanded and compact states.
/// Kept pure so preserving the top-left anchor can be tested.
enum DevicePanelMetrics {
    static let expandedMinimum = CGSize(width: 340, height: 460)
    static let collapsedContentSize = CGSize(width: 280, height: 52)
    static let defaultExpandedContentSize = CGSize(width: 380, height: 660)

    /// Restores a saved expanded size but never below the compact minimum.
    static func restoredContentSize(_ size: CGSize) -> CGSize {
        CGSize(width: max(size.width, expandedMinimum.width),
               height: max(size.height, expandedMinimum.height))
    }

    /// A frame with `size` anchored to the top-left corner of `current`.
    /// Cocoa window frames use a bottom-left origin, so the y changes with height.
    static func anchoringTopLeft(to current: CGRect, size: CGSize) -> CGRect {
        CGRect(x: current.minX,
               y: current.maxY - size.height,
               width: size.width,
               height: size.height)
    }
}

/// Everything the dedicated panel's More menu and compact tab need to control
/// their own window, supplied by `DeviceWindowContent`.
struct DevicePanelWindowActions {
    var placement: Binding<PanelPlacement>
    var isCollapsed: Binding<Bool>
    var keepOnTop: Binding<Bool>
    var dockingStatus: String
    var ambiguous: Bool
    var requestScreenRecording: () -> Void
    var openMainWindow: () -> Void
    var closeWindow: () -> Void
}

/// Window controls for the dedicated device panel: docking position and status,
/// pinning, compact mode, opening the main window, settings, close and quit.
struct DevicePanelMoreMenu: View {
    let actions: DevicePanelWindowActions

    var body: some View {
        Picker("Panel Position", selection: actions.placement) {
            ForEach(PanelPlacement.allCases, id: \.self) { option in
                Text(option.rawValue).tag(option)
            }
        }

        if !actions.dockingStatus.isEmpty {
            Divider()
            Text(actions.dockingStatus)
            if !actions.ambiguous && !CGPreflightScreenCaptureAccess() {
                Button("Request Screen Recording Access…") {
                    actions.requestScreenRecording()
                }
            }
        }

        Divider()
        Toggle("Keep on Top", isOn: actions.keepOnTop)
        Button {
            actions.isCollapsed.wrappedValue.toggle()
        } label: {
            Label(actions.isCollapsed.wrappedValue ? "Expand Panel" : "Minimize Panel",
                  systemImage: actions.isCollapsed.wrappedValue
                      ? "arrow.up.left.and.arrow.down.right"
                      : "arrow.down.right.and.arrow.up.left")
        }

        Divider()
        Button {
            actions.openMainWindow()
        } label: {
            Label("Open SimDeck Window", systemImage: "macwindow")
        }
        SettingsLink {
            Label("Settings…", systemImage: "gearshape")
        }

        Divider()
        Button {
            actions.closeWindow()
        } label: {
            Label("Close Window", systemImage: "xmark.circle")
        }
        Button {
            NSApplication.shared.terminate(nil)
        } label: {
            Label("Quit SimDeck", systemImage: "power")
        }
    }
}

/// The small ellipsis control that opens the device panel's More menu.
struct DevicePanelMoreButton: View {
    let actions: DevicePanelWindowActions
    var size: CGFloat = 28

    var body: some View {
        Menu {
            DevicePanelMoreMenu(actions: actions)
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: size, height: size)
                .contentShape(Circle())
                .simDeckGlass(in: Circle(), interactive: true)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .help("More window controls")
        .accessibilityLabel("More window controls")
    }
}

/// The compact minimized panel: one device row with an expand button and the
/// More menu. Docking keeps following the device using the collapsed frame.
struct CollapsedDevicePanel: View {
    let device: Device
    let actions: DevicePanelWindowActions

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                SimDeckIconTile(
                    systemImage: DevicePicker.symbol(for: device),
                    color: DevicePicker.color(for: device),
                    size: 24)
                VStack(alignment: .leading, spacing: 0) {
                    Text(device.name)
                        .font(.system(size: 12.5, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text(device.osVersion)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
            .background {
                PanelDragSurface()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(device.name), \(device.osVersion), running")
            SimDeckCircleButton(
                systemImage: "arrow.up.left.and.arrow.down.right",
                help: "Expand SimDeck panel"
            ) {
                actions.isCollapsed.wrappedValue = false
            }
            DevicePanelMoreButton(actions: actions)
        }
        // The chromeless panel has no traffic lights; the full capsule carries
        // the device row, expand button and More menu.
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .frame(maxWidth: .infinity, minHeight: DevicePanelMetrics.collapsedContentSize.height)
        .simDeckGlass(in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}

/// A transparent drag area for the chromeless device panel. Placing it behind
/// non-control regions lets the panel be dragged like a floating palette even
/// though it has no title bar.
struct PanelDragSurface: NSViewRepresentable {
    func makeNSView(context: Context) -> DragView {
        DragView()
    }

    func updateNSView(_ view: DragView, context: Context) {}

    final class DragView: NSView {
        override var acceptsFirstResponder: Bool { false }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
            true
        }

        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }
}

/// Configures the SwiftUI-created device window as a floating panel: transparent,
/// full-size content under the hidden titlebar, draggable by its background, and
/// resizable between its expanded and compact states. Respects Reduce
/// Transparency by making the window opaque, and Reduce Motion by resizing
/// immediately rather than animating.
struct DevicePanelWindowConfigurator: NSViewRepresentable {
    let collapsed: Bool
    let reduceTransparency: Bool
    let reduceMotion: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> ConfiguratorView {
        let view = ConfiguratorView()
        let coordinator = context.coordinator
        view.onWindowChange = { [weak coordinator, weak view] in
            coordinator?.windowDidChange(view?.window)
        }
        return view
    }

    func updateNSView(_ view: ConfiguratorView, context: Context) {
        context.coordinator.collapsed = collapsed
        context.coordinator.reduceTransparency = reduceTransparency
        context.coordinator.reduceMotion = reduceMotion
        context.coordinator.windowDidChange(view.window)
    }

    final class ConfiguratorView: NSView {
        var onWindowChange: (() -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            onWindowChange?()
        }
    }

    final class Coordinator {
        var collapsed = false
        var reduceTransparency = false
        var reduceMotion = false

        private weak var configuredWindow: NSWindow?
        private var lastCollapsed: Bool?
        private var restoredContentSize = DevicePanelMetrics.defaultExpandedContentSize

        func windowDidChange(_ window: NSWindow?) {
            guard let window else { return }
            configureChrome(window)

            if lastCollapsed != collapsed {
                let wasFirst = lastCollapsed == nil
                lastCollapsed = collapsed

                if collapsed {
                    let content = window.frame.size
                    if content.width > 0, content.height > 0 {
                        restoredContentSize = content
                    }
                    window.contentMinSize = NSSize(
                        width: DevicePanelMetrics.collapsedContentSize.width,
                        height: DevicePanelMetrics.collapsedContentSize.height)
                    resize(window,
                           toContentSize: DevicePanelMetrics.collapsedContentSize,
                           animate: !wasFirst && !reduceMotion)
                } else {
                    window.contentMinSize = NSSize(
                        width: DevicePanelMetrics.expandedMinimum.width,
                        height: DevicePanelMetrics.expandedMinimum.height)
                    if !wasFirst {
                        let restored = DevicePanelMetrics.restoredContentSize(restoredContentSize)
                        resize(window, toContentSize: restored, animate: !reduceMotion)
                    }
                }
            }
        }

        private func configureChrome(_ window: NSWindow) {
            if configuredWindow !== window {
                configuredWindow = window
                window.styleMask.insert(.fullSizeContentView)
                window.titlebarAppearsTransparent = true
                window.titleVisibility = .hidden
                window.titlebarSeparatorStyle = .none
                window.toolbar = nil
                window.isMovableByWindowBackground = true
                window.hasShadow = true
            }

            // The panel is chromeless: no traffic lights or title bar frame.
            // Close, minimize, pin and placement live in the More menu.
            for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                window.standardWindowButton(button)?.isHidden = true
            }

            if reduceTransparency {
                window.isOpaque = true
                window.backgroundColor = .windowBackgroundColor
            } else {
                window.isOpaque = false
                window.backgroundColor = .clear
            }
        }

        private func resize(_ window: NSWindow, toContentSize contentSize: CGSize, animate: Bool) {
            // With `.fullSizeContentView` the SwiftUI content fills the whole
            // window frame, including the hidden titlebar area.
            let target = DevicePanelMetrics.anchoringTopLeft(to: window.frame, size: contentSize)
            window.setFrame(target, display: true, animate: animate)
        }
    }
}
#endif
