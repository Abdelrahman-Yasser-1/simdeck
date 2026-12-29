#if os(macOS)
import AppKit
import SimDeckCore
import SwiftUI

/// A borderless, see-through panel that floats above the simulator on every Space,
/// without taking focus away from the app the user is working in.
final class DesignFloatingPanel: NSPanel {
    convenience init(size: NSSize) {
        self.init(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false)
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        // Dragging is done by DesignPanelInputView so "Lock position" can stop it.
        isMovableByWindowBackground = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        becomesKeyOnlyIfNeeded = false
        acceptsMouseMovedEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    }

    // Borderless panels refuse key status by default; the arrow keys need it.
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// The panel's content view. It takes every mouse and key event (the SwiftUI view inside only
/// draws): drag to move, drag the bottom-right corner to resize, Option-click (or any click while
/// locked) to mark a point, arrow keys to nudge 1 pt (10 pt with Shift), Escape to clear the mark.
/// Coordinates handed out are from the view's top-left corner, y growing downwards.
final class DesignPanelInputView: NSView {
    var isLocked = false
    var allowsResize = false
    var minimumSize = NSSize(width: 80, height: 80)

    var onPointerMoved: (@MainActor (DesignPoint?) -> Void)?
    var onMark: (@MainActor (DesignPoint) -> Void)?
    var onEscape: (@MainActor () -> Void)?
    var onResize: (@MainActor (NSSize) -> Void)?

    private var trackingArea: NSTrackingArea?

    init<Content: View>(rootView: Content) {
        super.init(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
        let hosting = NSHostingView(rootView: rootView)
        hosting.sizingOptions = []
        hosting.frame = bounds
        hosting.autoresizingMask = [.width, .height]
        addSubview(hosting)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // Keep clicks here instead of letting the SwiftUI view inside swallow them.
        super.hitTest(point) == nil ? nil : self
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        onPointerMoved?(designPoint(for: event))
    }

    override func mouseEntered(with event: NSEvent) {
        onPointerMoved?(designPoint(for: event))
    }

    override func mouseExited(with event: NSEvent) {
        onPointerMoved?(nil)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        window?.makeFirstResponder(self)
        let point = designPoint(for: event)
        let size = DesignSize(width: Double(bounds.width), height: Double(bounds.height))
        if allowsResize, !isLocked, DesignResize.isOnResizeGrip(point, in: size) {
            trackResize()
            return
        }
        if isLocked || event.modifierFlags.contains(.option) {
            onMark?(point)
            return
        }
        window?.performDrag(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Escape
            onEscape?()
            return
        }
        guard !isLocked, let window, let direction = DesignNudgeDirection(macKeyCode: event.keyCode) else {
            super.keyDown(with: event)
            return
        }
        let delta = direction.delta(step: DesignNudge.step(large: event.modifierFlags.contains(.shift)))
        window.setFrameOrigin(NSPoint(
            x: window.frame.origin.x + CGFloat(delta.x),
            y: window.frame.origin.y + CGFloat(delta.y)))
    }

    private func designPoint(for event: NSEvent) -> DesignPoint {
        let local = convert(event.locationInWindow, from: nil) // flipped: from the top-left
        return DesignPoint(x: Double(local.x), y: Double(local.y))
    }

    /// Follows the mouse until the button is released, resizing from the bottom-right corner.
    private func trackResize() {
        guard let window else { return }
        let start = NSEvent.mouseLocation
        let startFrame = window.frame
        let startRect = startFrame.designRect
        let minimum = DesignSize(width: Double(minimumSize.width), height: Double(minimumSize.height))
        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            let now = NSEvent.mouseLocation
            let rect = DesignResize.draggingBottomRight(
                startRect, dx: Double(now.x - start.x), dy: Double(now.y - start.y), minimum: minimum)
            window.setFrame(NSRect(rect), display: true)
            if next.type == .leftMouseUp { break }
        }
        onResize?(window.frame.size)
    }
}

extension DesignGridColor {
    var color: Color { Color(red: red, green: green, blue: blue) }
}

extension NSRect {
    init(_ rect: DesignRect) {
        self.init(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
    }

    var designRect: DesignRect {
        DesignRect(x: Double(origin.x), y: Double(origin.y), width: Double(width), height: Double(height))
    }
}
#endif
