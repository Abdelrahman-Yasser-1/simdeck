#if os(macOS)
import AppKit
import Observation
import SimDeckCore
import SwiftUI
import UniformTypeIdentifiers

/// Owns the design overlay window. One shared instance, so the overlay stays on screen
/// after the menu bar panel closes.
@MainActor
@Observable
final class DesignOverlayController {
    static let shared = DesignOverlayController()

    private(set) var image: NSImage?
    private(set) var imageName: String?
    private(set) var source: DesignOverlaySource?
    private(set) var scale: DesignOverlayScale = .x3
    private(set) var zoomPercent = 100
    private(set) var clickThrough = false
    private(set) var locked = false
    private(set) var isVisible = false
    private(set) var problem: String?
    /// Read by the overlay view, so moving the slider updates it straight away.
    var opacity = 0.5

    @ObservationIgnored private var panel: DesignFloatingPanel?
    @ObservationIgnored private var inputView: DesignPanelInputView?

    private init() {}

    /// The overlay's size on screen, in points.
    var displaySize: DesignSize? {
        source.map { DesignOverlayLayout.displaySize(source: $0, scale: scale, zoom: Double(zoomPercent) / 100) }
    }

    func chooseImage() {
        let openPanel = NSOpenPanel()
        openPanel.title = "Choose a design export"
        openPanel.prompt = "Use Image"
        openPanel.message = "Pick a PNG, JPG or PDF exported from Figma."
        openPanel.allowedContentTypes = [.png, .jpeg, .pdf]
        openPanel.allowsMultipleSelection = false
        openPanel.canChooseDirectories = false
        // A menu bar app has to come forward, or the open panel shows up behind other windows.
        NSApp.activate()
        guard openPanel.runModal() == .OK, let url = openPanel.url else { return }
        load(url)
    }

    func load(_ url: URL) {
        guard let image = NSImage(contentsOf: url) else {
            problem = "SimDeck couldn't open \(url.lastPathComponent) as an image."
            return
        }
        let newSource: DesignOverlaySource
        if let bitmap = image.representations.compactMap({ $0 as? NSBitmapImageRep }).first, bitmap.pixelsWide > 0 {
            newSource = DesignOverlaySource(
                pixelWidth: Double(bitmap.pixelsWide), pixelHeight: Double(bitmap.pixelsHigh), isVector: false)
        } else {
            // A PDF (or other vector image): its size is already in points.
            newSource = DesignOverlaySource(
                pixelWidth: Double(image.size.width), pixelHeight: Double(image.size.height), isVector: true)
        }
        guard newSource.isUsable else {
            problem = "\(url.lastPathComponent) has no size SimDeck can use."
            return
        }
        problem = nil
        self.image = image
        imageName = url.lastPathComponent
        source = newSource
        if !newSource.isVector, let guess = DesignOverlayScale.suggested(forPixelWidth: newSource.pixelWidth) {
            scale = guess
        }
        show()
    }

    func setScale(_ newValue: DesignOverlayScale) {
        scale = newValue
        applySize()
    }

    func setZoomPercent(_ newValue: Int) {
        zoomPercent = Int((DesignOverlayLayout.clampedZoom(Double(newValue) / 100) * 100).rounded())
        applySize()
    }

    func setClickThrough(_ newValue: Bool) {
        clickThrough = newValue
        panel?.ignoresMouseEvents = newValue
    }

    func setLocked(_ newValue: Bool) {
        locked = newValue
        inputView?.isLocked = newValue
    }

    func show() {
        guard image != nil, let size = displaySize else { return }
        let panel = self.panel ?? makePanel(size: size)
        applySize()
        panel.ignoresMouseEvents = clickThrough
        panel.orderFrontRegardless()
        isVisible = true
    }

    func hide() {
        panel?.orderOut(nil)
        isVisible = false
    }

    func toggleVisible() {
        isVisible ? hide() : show()
    }

    private func makePanel(size: DesignSize) -> DesignFloatingPanel {
        let panel = DesignFloatingPanel(size: NSSize(width: size.width, height: size.height))
        let input = DesignPanelInputView(rootView: DesignOverlayContentView(controller: self))
        input.isLocked = locked
        input.allowsResize = false
        panel.contentView = input
        panel.center()
        self.panel = panel
        inputView = input
        return panel
    }

    /// Resizes the window to the image's point size, keeping its top-left corner in place.
    private func applySize() {
        guard let panel, let size = displaySize else { return }
        let frame = DesignResize.keepingTopLeft(panel.frame.designRect, size: size)
        panel.setFrame(NSRect(frame), display: true)
    }
}

/// What the overlay window shows: the design at the chosen opacity, stretched to the window.
struct DesignOverlayContentView: View {
    let controller: DesignOverlayController

    var body: some View {
        if let image = controller.image {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .opacity(DesignOpacity.clamped(controller.opacity))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Color.clear
        }
    }
}
#endif
