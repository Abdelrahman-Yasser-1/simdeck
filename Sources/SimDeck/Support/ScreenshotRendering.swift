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
                    // The panel as it opens from the menu bar.
                    written.append(try render(PanelView().environment(hub), appearance: appearance,
                                              to: folder.appendingPathComponent("panel-\(name)-\(platform)-\(modeName).png")))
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

    /// Draws a SwiftUI view in an off-screen window, so AppKit controls render too.
    static func render<V: View>(_ view: V, appearance: NSAppearance.Name, to url: URL) throws -> URL {
        let hosting = NSHostingView(rootView: view)
        hosting.appearance = NSAppearance(named: appearance)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 380, height: 600),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false)
        window.appearance = NSAppearance(named: appearance)
        window.backgroundColor = .windowBackgroundColor
        window.contentView = hosting
        // Let SwiftUI lay out and run onAppear/task once.
        settle()
        let size = hosting.fittingSize
        window.setContentSize(NSSize(width: max(size.width, 1), height: max(size.height, 1)))
        hosting.frame = NSRect(origin: .zero, size: window.contentLayoutRect.size)
        hosting.layoutSubtreeIfNeeded()
        settle()

        // Paint the window background behind the view, as the menu bar window does.
        let bounds = hosting.bounds
        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: bounds) else {
            throw CommandError.invalidOutput("Couldn't make an image for \(url.lastPathComponent).")
        }
        NSGraphicsContext.saveGraphicsState()
        if let context = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.current = context
            hosting.effectiveAppearance.performAsCurrentDrawingAppearance {
                NSColor.windowBackgroundColor.setFill()
                bounds.fill()
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        hosting.cacheDisplay(in: bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else {
            throw CommandError.invalidOutput("Couldn't encode \(url.lastPathComponent).")
        }
        try data.write(to: url)
        window.close()
        return url
    }

    private static func settle() {
        for _ in 0..<5 {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
    }
}
#endif
