#if os(macOS)
import AppKit
import SimDeckCore
import SwiftUI

/// Renders the panel to PNG files with sample devices, for the README and for
/// reviewing the UI without a Mac. Used by `SimDeckAppTests` when
/// `SIMDECK_RENDER_DIR` is set; nothing in the app calls it.
@MainActor
enum ScreenshotRendering {
    static let sampleDevices = [
        Device(id: "8C1F0E6A-2B7D-4D5E-9A10-1F2E3D4C5B6A", name: "iPhone 16 Pro", osVersion: "iOS 18.2", platform: .ios),
        Device(id: "emulator-5554", name: "Pixel 8 API 35", osVersion: "Android 15", platform: .android, apiLevel: 35),
    ]

    /// More devices for the window renders, so the sidebar shows both groups with a few rows.
    static let windowSampleDevices = [
        Device(id: "A41C77D2-5E0B-4C8A-B1F3-6D2E9F0A1B2C", name: "iPhone 17 Pro", osVersion: "iOS 26.0", platform: .ios),
        sampleDevices[0],
        Device(id: "3E9B1D4F-7A62-4F0C-8D15-2B6C9E0F1A3D", name: "iPad Air 11-inch (M3)", osVersion: "iOS 26.0", platform: .ios),
        sampleDevices[1],
        Device(id: "emulator-5556", name: "Pixel 9 API 36", osVersion: "Android 16", platform: .android, apiLevel: 36),
    ]

    /// Writes one PNG per panel group and per full group, in light and dark, then the
    /// main window and a device's own window.
    /// Returns the files written.
    @discardableResult
    static func renderAll(to folder: URL) throws -> [URL] {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let defaults = AppSettings.defaults
        defaults.set("com.example.shop", forKey: SettingsKey.iosBundleID)
        defaults.set("com.example.shop", forKey: SettingsKey.androidPackage)
        var written: [URL] = []

        for (modeName, appearance) in [("light", NSAppearance.Name.aqua), ("dark", NSAppearance.Name.darkAqua)] {
            for device in sampleDevices {
                let platform = device.platform == .ios ? "ios" : "android"
                let hub = DeviceHub.preview(
                    devices: sampleDevices,
                    selected: device.id,
                    tools: (URL(fileURLWithPath: "/usr/bin/xcrun"),
                            URL(fileURLWithPath: "/Users/me/Library/Android/sdk/platform-tools/adb")))

                // The welcome card, once.
                defaults.set(false, forKey: "onboardingDone")
                defaults.set(FeatureGroup.captures.rawValue, forKey: "selectedFeatureGroup")
                written.append(try render(SetupAssistant().environment(hub), appearance: appearance,
                                          to: folder.appendingPathComponent("welcome-\(platform)-\(modeName).png")))
                defaults.set(true, forKey: "onboardingDone")

                for group in FeatureGroup.allCases {
                    defaults.set(group.rawValue, forKey: "selectedFeatureGroup")
                    let name = slug(for: group)
                    if group == .networking { try seedMonitor(hub, device: device) }
                    // A sample result on the Captures panel, so the status toast shows up too.
                    hub.previewStatus(group == .captures
                        ? .success("Saved \(device.name) screenshot and copied it")
                        : nil)
                    // The panel as it opens from the menu bar.
                    written.append(try render(PanelView(showTools: true).environment(hub), appearance: appearance,
                                              to: folder.appendingPathComponent("panel-\(name)-\(platform)-\(modeName).png")))
                    hub.previewStatus(nil)
                    // Every card of the group, without the panel's scroll limit.
                    let cards = FeatureSections()
                        .padding(12)
                        .frame(width: 380)
                        .environment(hub)
                    written.append(try render(cards, appearance: appearance,
                                              to: folder.appendingPathComponent("cards-\(name)-\(platform)-\(modeName).png")))
                }
            }
        }
        written += try renderWindows(to: folder)
        return written
    }

    private static func seedMonitor(_ hub: DeviceHub, device: Device) throws {
        let data = Data("""
            {"version":1,"platform":"\(device.platform.rawValue)","deviceID":"\(device.id)","appID":"com.example.shop",
             "events":[
                {"method":"GET","url":"https://images.example.test","status":200,"durationMs":86},
                {"method":"GET","url":"https://shop.example.test","status":200,"durationMs":124},
                {"method":"POST","url":"https://shop.example.test","status":201,"durationMs":93,"bytes":2048},
                {"method":"GET","url":"https://images.example.test","status":200,"durationMs":42,"bytes":51843},
                {"method":"GET","url":"https://shop.example.test","status":503,"durationMs":180,"bytes":320,
                 "timestamp":"2026-12-31T15:21:28Z"}
             ]}
            """.utf8)
        let session = try NetworkSession.decode(data)
        let monitor = hub.traffic.monitor(session.target)
        monitor.finish(.success(session), token: monitor.beginImport(), current: session.target)
    }

    /// The main window (iOS picked in light and dark, Android at the smallest size, and with
    /// no devices) and an Android
    /// device's own window (dark), each in a real titled window with its toolbar.
    static func renderWindows(to folder: URL) throws -> [URL] {
        let defaults = AppSettings.defaults
        let tools = (URL(fileURLWithPath: "/usr/bin/xcrun"),
                     URL(fileURLWithPath: "/Users/me/Library/Android/sdk/platform-tools/adb"))
        let mainSize = NSSize(width: 1000, height: 680)
        var written: [URL] = []
        defaults.set(true, forKey: "onboardingDone")

        for (modeName, appearance, group) in [("light", NSAppearance.Name.aqua, FeatureGroup.device),
                                               ("dark", NSAppearance.Name.darkAqua, FeatureGroup.app)] {
            defaults.set(group.rawValue, forKey: "selectedFeatureGroup")
            let hub = DeviceHub.preview(devices: windowSampleDevices, selected: windowSampleDevices[0].id, tools: tools)
            written.append(try renderWindow(MainWindowView().environment(hub), size: mainSize, appearance: appearance,
                                            to: folder.appendingPathComponent("window-main-ios-\(modeName).png")))
        }

        let workspace = DeviceHub.preview(devices: sampleDevices, selected: sampleDevices[0].id, tools: tools)
        written.append(try render(PanelView().environment(workspace), appearance: .aqua,
            to: folder.appendingPathComponent("menu-quick-actions.png")))
        let traffic = workspace.traffic.session(sampleDevices[0].id)
        traffic.showMonitor = false
        for _ in 0..<5 { traffic.simulate() }
        for group in [FeatureGroup.captures, .networking] {
            defaults.set(group.rawValue, forKey: "selectedFeatureGroup")
            written.append(try renderWindow(MainWindowView().environment(workspace),
                size: NSSize(width: 1160, height: 760), appearance: .aqua,
                to: folder.appendingPathComponent("workspace-\(slug(for: group)).png")))
        }
        traffic.showMonitor = true
        try seedMonitor(workspace, device: sampleDevices[0])
        written.append(try renderWindow(MainWindowView().environment(workspace),
            size: NSSize(width: 1160, height: 760), appearance: .aqua,
            to: folder.appendingPathComponent("workspace-network-monitor.png")))
        written.append(try renderWindow(SettingsView().environment(workspace),
            size: NSSize(width: 710, height: 540), appearance: .aqua,
            to: folder.appendingPathComponent("settings.png")))

        // At its smallest size the cards fall back to one column (Android picked).
        defaults.set(FeatureGroup.device.rawValue, forKey: "selectedFeatureGroup")
        let narrow = DeviceHub.preview(devices: windowSampleDevices, selected: windowSampleDevices[3].id, tools: tools)
        written.append(try renderWindow(MainWindowView().environment(narrow), size: NSSize(width: 760, height: 560),
                                        appearance: .aqua,
                                        to: folder.appendingPathComponent("window-main-android-narrow-light.png")))

        // No device running: the sidebar's empty state and the checks on the right.
        let empty = DeviceHub.preview(devices: [], selected: nil, tools: tools)
        written.append(try renderWindow(MainWindowView().environment(empty), size: mainSize, appearance: .aqua,
                                        to: folder.appendingPathComponent("window-main-empty-light.png")))

        // An Android device's own window, with a result showing.
        let android = windowSampleDevices[3]
        let hub = DeviceHub.preview(devices: windowSampleDevices, selected: windowSampleDevices[0].id, tools: tools)
        DeviceHub.pinned(to: android.id, parent: hub)
            .previewStatus(.success("Saved \(android.name) screenshot and copied it"))
        written.append(try renderWindow(DeviceWindowView(deviceID: android.id).environment(hub),
                                        size: NSSize(width: 380, height: 660), appearance: .darkAqua,
                                        to: folder.appendingPathComponent("window-device-android-dark.png")))
        // The smallest expanded window in light mode.
        let ios = windowSampleDevices[1]
        let iosHub = DeviceHub.preview(devices: windowSampleDevices, selected: ios.id, tools: tools)
        written.append(try renderWindow(DeviceWindowView(deviceID: ios.id).environment(iosHub),
                                        size: NSSize(width: 340, height: 660), appearance: .aqua,
                                        to: folder.appendingPathComponent("window-device-ios-narrow-light.png")))
        // The compact minimized panel, using the same row component as the live window.
        let collapsedActions = DevicePanelWindowActions(
            placement: .constant(.automatic),
            isCollapsed: .constant(true),
            keepOnTop: .constant(true),
            dockingStatus: "",
            ambiguous: false,
            requestScreenRecording: {},
            openMainWindow: {},
            closeWindow: {})
        let collapsed = CollapsedDevicePanel(device: android, actions: collapsedActions)
            .frame(width: DevicePanelMetrics.collapsedContentSize.width,
                   height: DevicePanelMetrics.collapsedContentSize.height)
            .padding(8)
        written.append(try renderWindow(collapsed,
                                        size: NSSize(width: DevicePanelMetrics.collapsedContentSize.width + 16,
                                                     height: DevicePanelMetrics.collapsedContentSize.height + 16),
                                        appearance: .aqua,
                                        to: folder.appendingPathComponent("window-device-collapsed-light.png")))
        // The same window after the emulator stopped.
        let stopped = DeviceHub.preview(devices: [windowSampleDevices[0]], selected: windowSampleDevices[0].id, tools: tools)
        written.append(try renderWindow(DeviceWindowView(deviceID: android.id).environment(stopped),
                                        size: NSSize(width: 380, height: 520), appearance: .darkAqua,
                                        to: folder.appendingPathComponent("window-device-stopped-dark.png")))
        defaults.set(FeatureGroup.captures.rawValue, forKey: "selectedFeatureGroup")
        return written
    }

    /// A stable filename fragment for a feature group.
    static func slug(for group: FeatureGroup) -> String {
        group.rawValue.lowercased().replacingOccurrences(of: " ", with: "-")
    }

    /// Draws a SwiftUI view as a real titled window, with its title and toolbar, over a
    /// wallpaper window so the sidebar's material has something to show through.
    /// Off-screen drawing cannot show window-server glass or materials, so it
    /// renders the same views in the opaque Reduce Transparency presentation.
    /// That keeps the images readable everywhere and doubles as a check of the
    /// accessibility fallback. Screen capture keeps the real glass rendering.
    private static var canCaptureOnScreen: Bool {
        ProcessInfo.processInfo.environment["SIMDECK_RENDER_SCREEN"] != nil
            && CGPreflightScreenCaptureAccess()
    }

    static func renderWindow<V: View>(_ view: V, size: NSSize, appearance: NSAppearance.Name, to url: URL) throws -> URL {
        let opaque = !canCaptureOnScreen
        let hosting = NSHostingView(rootView: RenderWindowContent(opaque: opaque, content: view))
        hosting.appearance = NSAppearance(named: appearance)
        hosting.sceneBridgingOptions = [.title, .toolbars]
        let window = RenderWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false)
        window.appearance = NSAppearance(named: appearance)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        window.setContentSize(size)
        settle()

        let wallpaper = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: size.width + 160, height: size.height + 200),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false)
        wallpaper.isReleasedWhenClosed = false
        let wallpaperView = NSHostingView(rootView: RenderWallpaper())
        wallpaperView.appearance = NSAppearance(named: appearance)
        wallpaper.contentView = wallpaperView

        defer {
            window.orderOut(nil)
            window.close()
            wallpaper.orderOut(nil)
            wallpaper.close()
        }
        if canCaptureOnScreen {
            let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1920, height: 1080)
            print("SimDeck render: screen \(screen) for \(url.lastPathComponent)")
            wallpaper.setFrameTopLeftPoint(NSPoint(x: screen.minX, y: screen.maxY))
            wallpaper.level = .floating
            wallpaper.orderFrontRegardless()
            let above = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
            if captureOnScreen(window, to: url, level: above) { return url }
            print("SimDeck render: screencapture failed for \(url.lastPathComponent); drawing it off screen")
        }
        return try drawOffScreen(hosting, to: url)
    }

    /// Draws a SwiftUI view in a window, over a desktop-like backdrop so glass and
    /// materials have something to show through. The backdrop and the rounded
    /// window shape stand in for the desktop and the menu bar window; they aren't
    /// part of the app.
    ///
    /// When `SIMDECK_RENDER_SCREEN` is set (as in CI), the window is put on screen as
    /// the key window and captured with `screencapture`, so Liquid Glass and materials
    /// look the way the window server draws them. Otherwise, or if that capture fails,
    /// the view is drawn off screen, which leaves glass and materials out.
    static func render<V: View>(_ view: V, appearance: NSAppearance.Name, to url: URL) throws -> URL {
        let opaque = !canCaptureOnScreen
        let hosting = NSHostingView(rootView: RenderBackdrop { view }
            .environment(\.controlActiveState, .key)
            .environment(\.simDeckForceOpaque, opaque))
        hosting.appearance = NSAppearance(named: appearance)
        let window = RenderWindow(
            contentRect: NSRect(x: 0, y: 0, width: 380, height: 600),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false)
        window.appearance = NSAppearance(named: appearance)
        window.backgroundColor = .windowBackgroundColor
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        // Let SwiftUI lay out and run onAppear/task once.
        settle()
        let size = hosting.fittingSize
        window.setContentSize(NSSize(width: max(size.width, 1), height: max(size.height, 1)))
        hosting.frame = NSRect(origin: .zero, size: window.contentLayoutRect.size)
        hosting.layoutSubtreeIfNeeded()
        settle()

        defer {
            window.orderOut(nil)
            window.close()
        }
        if canCaptureOnScreen {
            if captureOnScreen(window, to: url) { return url }
            print("SimDeck render: screencapture failed for \(url.lastPathComponent); drawing it off screen")
        }

        return try drawOffScreen(hosting, to: url)
    }

    /// Draws the view without the window server, which leaves glass and materials out.
    private static func drawOffScreen(_ hosting: NSView, to url: URL) throws -> URL {
        let bounds = hosting.bounds
        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: bounds) else {
            throw CommandError.invalidOutput("Couldn't make an image for \(url.lastPathComponent).")
        }
        hosting.cacheDisplay(in: bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else {
            throw CommandError.invalidOutput("Couldn't encode \(url.lastPathComponent).")
        }
        try data.write(to: url)
        return url
    }

    /// Shows the window at the top left of the main screen as the key window (so
    /// buttons draw as they do in the open menu bar window) and captures just that window.
    private static func captureOnScreen(_ window: NSWindow, to url: URL, level: NSWindow.Level = .floating) -> Bool {
        let screen = NSScreen.main?.frame ?? NSRect(x: 0, y: 0, width: 1920, height: 1080)
        window.setFrameTopLeftPoint(NSPoint(x: screen.minX + 40, y: screen.maxY - 40))
        window.level = level
        activateRenderProcess()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        // No text field should show a caret in a screenshot.
        window.makeFirstResponder(nil)
        settle()
        settle()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-x", "-o", "-l", String(window.windowNumber), url.path]
        do {
            try process.run()
        } catch {
            return false
        }
        // Don't hang the job if the capture waits on a permission prompt.
        let deadline = Date().addingTimeInterval(15)
        while process.isRunning && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        if process.isRunning {
            process.terminate()
            return false
        }
        return process.terminationStatus == 0 && FileManager.default.fileExists(atPath: url.path)
    }

    /// Asks to make the test process the active app. On a CI runner macOS doesn't grant
    /// that to a background process, so prominent buttons render grey there instead of in
    /// the accent colour they have in the open menu bar window.
    private static func activateRenderProcess() {
        guard !NSApp.isActive else { return }
        NSApp.activate()
        settle()
    }

    private static func settle() {
        for _ in 0..<5 {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
    }
}

/// Hosts a rendered window's content with the active-window appearance and,
/// when off-screen, an opaque window background so transparent areas are readable.
struct RenderWindowContent<Content: View>: View {
    let opaque: Bool
    let content: Content

    var body: some View {
        content
            .environment(\.controlActiveState, .key)
            .environment(\.simDeckForceOpaque, opaque)
            .background {
                if opaque {
                    Color(nsColor: .windowBackgroundColor).ignoresSafeArea()
                }
            }
    }
}

/// A borderless window that draws its controls as active. The test process can't
/// make itself the active app on a CI runner, so the window also reports itself as
/// key and main; otherwise glass buttons draw dimmed, as in a background window.
final class RenderWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
}

/// A stand-in for the desktop and the menu bar window behind the panel in renders:
/// a soft wallpaper gradient, then the panel in a rounded window with the system
/// material and a shadow. Only the renderer uses it.
struct RenderBackdrop<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.simDeckForceOpaque) private var forceOpaque
    let content: () -> Content

    init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    var body: some View {
        let window = RoundedRectangle(cornerRadius: 18, style: .continuous)
        let opaque = reduceTransparency || forceOpaque
        content()
            .background {
                if opaque {
                    window.fill(Color(nsColor: .windowBackgroundColor))
                } else {
                    window.fill(.regularMaterial)
                }
            }
            .clipShape(window)
            .overlay { window.strokeBorder(Color.primary.opacity(opaque ? 0.18 : 0.12), lineWidth: opaque ? 1 : 0.5) }
            .shadow(color: .black.opacity(colorScheme == .dark ? 0.5 : 0.18), radius: 18, y: 8)
            .padding(28)
            .background { RenderWallpaper() }
    }
}

/// The soft gradient "desktop" behind renders.
struct RenderWallpaper: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = colorScheme == .dark
        return ZStack {
            LinearGradient(
                colors: dark
                    ? [Color(red: 0.10, green: 0.13, blue: 0.30), Color(red: 0.22, green: 0.11, blue: 0.34), Color(red: 0.05, green: 0.17, blue: 0.22)]
                    : [Color(red: 0.62, green: 0.73, blue: 0.96), Color(red: 0.88, green: 0.73, blue: 0.91), Color(red: 0.98, green: 0.85, blue: 0.72)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing)
            RadialGradient(
                colors: [(dark ? Color(red: 0.25, green: 0.45, blue: 0.95) : Color.white).opacity(0.45), .clear],
                center: UnitPoint(x: 0.85, y: 0.12),
                startRadius: 0,
                endRadius: 320)
            RadialGradient(
                colors: [(dark ? Color(red: 0.75, green: 0.30, blue: 0.55) : Color(red: 0.55, green: 0.65, blue: 1.0)).opacity(0.35), .clear],
                center: UnitPoint(x: 0.1, y: 0.8),
                startRadius: 0,
                endRadius: 360)
        }
    }
}
#endif
