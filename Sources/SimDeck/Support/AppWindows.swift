#if os(macOS)
import AppKit
import SwiftUI

/// The IDs of SimDeck's window scenes, for `openWindow`.
enum SimDeckWindowID {
    /// The main window: device sidebar and the picked device's tools.
    static let main = "main"
    /// A device's own window, opened with the device ID as its value.
    static let device = "device"
}

/// Opens SimDeck's windows and brings the app forward, so a window opened from the menu
/// bar shows up in front even when SimDeck has no Dock icon.
@MainActor
enum SimDeckWindows {
    static func showMain(using openWindow: OpenWindowAction) {
        openWindow(id: SimDeckWindowID.main)
        NSApplication.shared.activate()
    }

    static func showNetwork(monitor: Bool, hub: DeviceHub, using openWindow: OpenWindowAction) {
        guard let device = hub.selectedDevice else { return }
        hub.traffic.session(device.id).showMonitor = monitor
        hub.workspace.historyPage = nil
        hub.parent?.selectedDeviceID = device.id
        AppSettings.defaults.set(FeatureGroup.networking.rawValue, forKey: "selectedFeatureGroup")
        showMain(using: openWindow)
    }

    /// Opens the device's own window, or brings it forward if it is already open.
    static func showDevice(_ deviceID: String, using openWindow: OpenWindowAction) {
        openWindow(id: SimDeckWindowID.device, value: deviceID)
        NSApplication.shared.activate()
    }
}

/// Keeps a way to open the main window for the Dock icon: clicking it with no window
/// open brings the main window back. Views that have `openWindow` hand it over here.
@MainActor
final class MainWindowOpener {
    static let shared = MainWindowOpener()

    var openWindow: OpenWindowAction?

    func open() {
        guard let openWindow else { return }
        SimDeckWindows.showMain(using: openWindow)
    }
}

/// Where SimDeck shows: a Dock icon (a normal app), a menu bar icon, or both.
/// One of them always stays on, so SimDeck can always be reached.
@MainActor
enum AppVisibility {
    private static var defaults: UserDefaults { AppSettings.defaults }

    /// When the app started, so the main window can tell a launch from a later open.
    static let launchDate = Date()

    static var showInMenuBar: Bool {
        defaults.object(forKey: SettingsKey.showInMenuBar) as? Bool ?? true
    }

    static var showInDock: Bool {
        defaults.object(forKey: SettingsKey.showInDock) as? Bool ?? true
    }

    /// Turns the menu bar icon on or off. Turning it off also turns the Dock icon on.
    static func setShowInMenuBar(_ on: Bool) {
        defaults.set(on, forKey: SettingsKey.showInMenuBar)
        if !on && !showInDock {
            defaults.set(true, forKey: SettingsKey.showInDock)
            applyDockPolicy(activate: true)
        }
    }

    /// Turns the Dock icon on or off. Turning it off also turns the menu bar icon on.
    static func setShowInDock(_ on: Bool) {
        defaults.set(on, forKey: SettingsKey.showInDock)
        if !on && !showInMenuBar {
            defaults.set(true, forKey: SettingsKey.showInMenuBar)
        }
        applyDockPolicy(activate: true)
    }

    /// A regular app with a Dock icon, or an accessory app that lives in the menu bar.
    /// Activating afterwards keeps SimDeck's windows in front: changing the policy can
    /// send them behind other apps.
    static func applyDockPolicy(activate: Bool) {
        let app = NSApplication.shared
        let policy: NSApplication.ActivationPolicy = showInDock ? .regular : .accessory
        if app.activationPolicy() != policy {
            app.setActivationPolicy(policy)
        }
        if activate {
            app.activate()
        }
    }
}

/// Brings the main window back when the Dock icon is clicked and no window is open.
@MainActor
final class SimDeckAppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            MainWindowOpener.shared.open()
        }
        return true
    }

    /// SimDeck keeps running in the menu bar when its windows are closed.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

/// Puts the window it sits in above other apps' windows, or back to normal.
/// Done through AppKit so it works on macOS 14 too (SwiftUI's `windowLevel` is macOS 15+).
struct WindowLevelSetter: NSViewRepresentable {
    var floating: Bool

    func makeNSView(context: Context) -> LevelView {
        let view = LevelView()
        view.floating = floating
        return view
    }

    func updateNSView(_ nsView: LevelView, context: Context) {
        nsView.floating = floating
    }

    final class LevelView: NSView {
        var floating = false {
            didSet { apply() }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            apply()
        }

        private func apply() {
            guard let window else { return }
            let level: NSWindow.Level = floating ? .floating : .normal
            if window.level != level {
                window.level = level
            }
        }
    }
}
#endif
