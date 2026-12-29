#if os(macOS)
import AppKit
import SimDeckCore
import SwiftUI

@main
struct SimDeckApp: App {
    @State private var hub: DeviceHub

    init() {
        // A menu bar app: no Dock icon, even when run with `swift run`.
        NSApplication.shared.setActivationPolicy(.accessory)
        let hub = DeviceHub()
        _hub = State(initialValue: hub)
        // Global hot keys work from launch, before the panel is ever opened.
        ShortcutsManager.shared.start(hub: hub)
    }

    var body: some Scene {
        MenuBarExtra {
            PanelView()
                .environment(hub)
        } label: {
            Image(systemName: "iphone.gen3.radiowaves.left.and.right")
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environment(hub)
        }
    }
}
#endif
