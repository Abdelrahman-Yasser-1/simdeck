#if os(macOS)
import AppKit
import SimDeckCore
import SwiftUI

@main
struct SimDeckApp: App {
    @NSApplicationDelegateAdaptor(SimDeckAppDelegate.self) private var appDelegate
    @State private var hub: DeviceHub
    @AppStorage(SettingsKey.showInMenuBar) private var showInMenuBar = true

    @AppStorage("appTheme") private var theme = "System"
    @AppStorage("reduceGlass") private var reduced = false

    init() {
        // A normal app with a Dock icon, unless "Show in Dock" was turned off in Settings;
        // then it lives in the menu bar only.
        AppVisibility.applyDockPolicy(activate: false)
        _ = AppVisibility.launchDate
        let hub = DeviceHub()
        _hub = State(initialValue: hub)
        // The device list and the global hot keys work from launch.
        hub.startPolling()
        ShortcutsManager.shared.start(hub: hub)
    }

    var body: some Scene {
        // First, so it's the window SimDeck opens at launch.
        Window("SimDeck", id: SimDeckWindowID.main) {
            MainWindowView()
                .environment(hub)
                .environment(\.simDeckForceOpaque, reduced)
                .preferredColorScheme(theme == "System" ? nil : theme == "Dark" ? .dark : .light)
        }
        .defaultSize(width: 1160, height: 760)
        .windowResizability(.contentMinSize)

        // A device's own window, one per device ID.
        WindowGroup("Device", id: SimDeckWindowID.device, for: String.self) { $deviceID in
            DeviceWindowView(deviceID: deviceID)
                .environment(hub)
                .environment(\.simDeckForceOpaque, reduced)
                .preferredColorScheme(theme == "System" ? nil : theme == "Dark" ? .dark : .light)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 380, height: 660)
        .windowResizability(.contentMinSize)
        // No File › New for it: a device window only makes sense for a picked device.
        .commandsRemoved()

        MenuBarExtra(isInserted: menuBarInserted) {
            PanelView()
                .environment(hub)
                .environment(\.simDeckForceOpaque, reduced)
                .preferredColorScheme(theme == "System" ? nil : theme == "Dark" ? .dark : .light)
        } label: {
            Image(nsImage: BrandMark.menuBarImage)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environment(hub)
                .environment(\.simDeckForceOpaque, reduced)
                .preferredColorScheme(theme == "System" ? nil : theme == "Dark" ? .dark : .light)
        }
    }

    /// The menu bar icon's setting. Removing the icon (in Settings, or by dragging it out
    /// of the menu bar with ⌘) turns the Dock icon on, so SimDeck stays reachable.
    private var menuBarInserted: Binding<Bool> {
        Binding(
            get: { showInMenuBar },
            set: { AppVisibility.setShowInMenuBar($0) })
    }
}
#endif
