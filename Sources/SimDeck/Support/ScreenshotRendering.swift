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

    /// Writes one PNG per panel group and per full group, in light and dark.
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
                defaults.set(FeatureGroup.capture.rawValue, forKey: "selectedFeatureGroup")
                written.append(try render(PanelView().environment(hub), appearance: appearance,
                                          to: folder.appendingPathComponent("welcome-\(platform)-\(modeName).png")))
                defaults.set(true, forKey: "onboardingDone")

                for group in FeatureGroup.allCases {
                    defaults.set(group.rawValue, forKey: "selectedFeatureGroup")
                    let name = group.rawValue.lowercased()
                    // A sample result on the Capture panel, so the status toast shows up too.
                    hub.previewStatus(group == .capture
                        ? .success("Saved \(device.name) screenshot and copied it")
                        : nil)
                    // The panel as it opens from the menu bar.
                    written.append(try render(PanelView().environment(hub), appearance: appearance,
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
        return written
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
        let hosting = NSHostingView(rootView: RenderBackdrop { view }.environment(\.controlActiveState, .key))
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
        if ProcessInfo.processInfo.environment["SIMDECK_RENDER_SCREEN"] != nil {
            if captureOnScreen(window, to: url) { return url }
            print("SimDeck render: screencapture failed for \(url.lastPathComponent); drawing it off screen")
        }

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
    private static func captureOnScreen(_ window: NSWindow, to url: URL) -> Bool {
        let screen = NSScreen.main?.frame ?? NSRect(x: 0, y: 0, width: 1920, height: 1080)
        window.setFrameTopLeftPoint(NSPoint(x: screen.minX + 40, y: screen.maxY - 40))
        window.level = .floating
        activateRenderProcess()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        // No text field should show a caret in a screenshot.
        window.makeFirstResponder(nil)
        settle()
        settle()
        if !NSApp.isActive {
            print("SimDeck render: \(url.lastPathComponent) was captured while SimDeck wasn't the active app")
        }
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

    /// Asks to make the test process the active app, so prominent buttons draw in the
    /// accent colour as in the open menu bar window. `NSApp.activate()` is only a request
    /// that a background process doesn't get, so the older call that forces it is used
    /// too, through a protocol so it doesn't warn about deprecation.
    private static var triedSystemEvents = false

    private static func activateRenderProcess() {
        guard !NSApp.isActive else { return }
        if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
        }
        NSApp.activate()
        if !NSApp.isActive {
            unsafeBitCast(NSApp as AnyObject, to: RenderLegacyActivation.self).activate(ignoringOtherApps: true)
            settle()
        }
        if !NSApp.isActive && !triedSystemEvents {
            triedSystemEvents = true
            // Last try: ask System Events to bring this process to the front.
            let pid = ProcessInfo.processInfo.processIdentifier
            let script = "tell application \"System Events\" to set frontmost of (first process whose unix id is \(pid)) to true"
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", script]
            if (try? process.run()) != nil {
                let deadline = Date().addingTimeInterval(10)
                while process.isRunning && Date() < deadline {
                    RunLoop.current.run(until: Date().addingTimeInterval(0.1))
                }
                if process.isRunning { process.terminate() }
            }
        }
        settle()
    }

    private static func settle() {
        for _ in 0..<5 {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
    }
}

/// The pre-macOS 14 activation call, declared here so calling it doesn't warn.
@objc private protocol RenderLegacyActivation {
    @objc(activateIgnoringOtherApps:)
    func activate(ignoringOtherApps flag: Bool)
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
    let content: () -> Content

    init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    var body: some View {
        let window = RoundedRectangle(cornerRadius: 18, style: .continuous)
        content()
            .background(.regularMaterial, in: window)
            .clipShape(window)
            .overlay { window.strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5) }
            .shadow(color: .black.opacity(colorScheme == .dark ? 0.5 : 0.18), radius: 18, y: 8)
            .padding(28)
            .background { wallpaper }
    }

    private var wallpaper: some View {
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
