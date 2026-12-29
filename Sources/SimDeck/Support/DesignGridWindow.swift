#if os(macOS)
import AppKit
import Observation
import SimDeckCore
import SwiftUI

/// Owns the grid and ruler window. One shared instance, so the grid stays on screen
/// after the menu bar panel closes.
@MainActor
@Observable
final class DesignGridController {
    static let shared = DesignGridController()

    /// Read by the grid view, so changes show straight away.
    var spacing: Double = 8
    var color: DesignGridColor = .magenta
    var showsRulers = true

    private(set) var size = DesignSize(width: 402, height: 874)
    private(set) var clickThrough = false
    private(set) var locked = false
    private(set) var isVisible = false
    /// Where the mouse is, from the window's top-left. Nil when it's outside.
    private(set) var pointer: DesignPoint?
    /// The point marked with Option-click, to measure from.
    private(set) var mark: DesignPoint?

    @ObservationIgnored private var panel: DesignFloatingPanel?
    @ObservationIgnored private var inputView: DesignPanelInputView?

    private init() {}

    var spec: DesignGridSpec { DesignGridSpec(spacing: spacing, majorEvery: 4) }

    func setClickThrough(_ newValue: Bool) {
        clickThrough = newValue
        panel?.ignoresMouseEvents = newValue
        if newValue { pointer = nil }
    }

    func setLocked(_ newValue: Bool) {
        locked = newValue
        inputView?.isLocked = newValue
    }

    func setSize(_ newValue: DesignSize) {
        size = DesignSize(width: max(80, newValue.width), height: max(80, newValue.height))
        if let panel {
            panel.setFrame(NSRect(DesignResize.keepingTopLeft(panel.frame.designRect, size: size)), display: true)
        }
    }

    func clearMark() {
        mark = nil
    }

    func show() {
        let panel = self.panel ?? makePanel()
        panel.ignoresMouseEvents = clickThrough
        panel.orderFrontRegardless()
        isVisible = true
    }

    func hide() {
        panel?.orderOut(nil)
        pointer = nil
        isVisible = false
    }

    func toggleVisible() {
        isVisible ? hide() : show()
    }

    private func makePanel() -> DesignFloatingPanel {
        let panel = DesignFloatingPanel(size: NSSize(width: size.width, height: size.height))
        let input = DesignPanelInputView(rootView: DesignGridContentView(controller: self))
        input.isLocked = locked
        input.allowsResize = true
        input.onPointerMoved = { [weak self] point in self?.pointer = point }
        input.onMark = { [weak self] point in self?.mark = point }
        input.onEscape = { [weak self] in self?.mark = nil }
        input.onResize = { [weak self] newSize in
            self?.size = DesignSize(width: Double(newSize.width), height: Double(newSize.height))
        }
        panel.contentView = input
        panel.center()
        self.panel = panel
        inputView = input
        return panel
    }
}

/// What the grid window draws: grid lines, rulers along the top and left, the crosshair and
/// its readout, and a resize grip. Everything is measured from the window's top-left corner.
struct DesignGridContentView: View {
    let controller: DesignGridController

    var body: some View {
        let spec = controller.spec
        let lineColor = controller.color.color
        let showsRulers = controller.showsRulers
        let interactive = !controller.clickThrough
        let pointer = interactive ? controller.pointer : nil
        let mark = controller.mark
        let unlocked = !controller.locked

        Canvas { context, size in
            DesignGridDrawing.draw(
                in: &context, size: size, spec: spec, lineColor: lineColor, showsRulers: showsRulers,
                interactive: interactive, unlocked: unlocked, pointer: pointer, mark: mark)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The grid window's drawing, kept out of the view so the Canvas closure only touches plain values.
enum DesignGridDrawing {
    static let rulerWidth: CGFloat = 18
    static let crosshairColor = Color.orange

    static func draw(
        in context: inout GraphicsContext, size: CGSize, spec: DesignGridSpec, lineColor: Color,
        showsRulers: Bool, interactive: Bool, unlocked: Bool, pointer: DesignPoint?, mark: DesignPoint?
    ) {
        // A barely visible fill, so the whole window (not just the lines) catches the mouse.
        if interactive {
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color.black.opacity(0.01)))
        }
        drawGrid(spec: spec, color: lineColor, in: &context, size: size)
        context.stroke(
            Path(CGRect(origin: .zero, size: size).insetBy(dx: 0.5, dy: 0.5)),
            with: .color(lineColor.opacity(0.9)), lineWidth: 1)
        if showsRulers {
            drawRulers(spec: spec, in: &context, size: size)
        }
        if let mark {
            drawMark(mark, pointer: pointer, in: &context)
        }
        if let pointer {
            drawCrosshair(at: pointer, mark: mark, in: &context, size: size)
        }
        if interactive && unlocked {
            drawResizeGrip(color: lineColor, in: &context, size: size)
        }
    }

    private static func drawGrid(spec: DesignGridSpec, color: Color, in context: inout GraphicsContext, size: CGSize) {
        let lines = spec.lines(width: Double(size.width), height: Double(size.height))
        var minor = Path()
        var major = Path()
        for line in lines.vertical {
            // Half a point in, so a 1 pt line covers whole pixels.
            let x = CGFloat(line.position) + 0.5
            if line.isMajor {
                major.move(to: CGPoint(x: x, y: 0))
                major.addLine(to: CGPoint(x: x, y: size.height))
            } else {
                minor.move(to: CGPoint(x: x, y: 0))
                minor.addLine(to: CGPoint(x: x, y: size.height))
            }
        }
        for line in lines.horizontal {
            let y = CGFloat(line.position) + 0.5
            if line.isMajor {
                major.move(to: CGPoint(x: 0, y: y))
                major.addLine(to: CGPoint(x: size.width, y: y))
            } else {
                minor.move(to: CGPoint(x: 0, y: y))
                minor.addLine(to: CGPoint(x: size.width, y: y))
            }
        }
        context.stroke(minor, with: .color(color.opacity(0.3)), lineWidth: 1)
        context.stroke(major, with: .color(color.opacity(0.7)), lineWidth: 1)
    }

    private static func drawRulers(spec: DesignGridSpec, in context: inout GraphicsContext, size: CGSize) {
        let band = Color(nsColor: .windowBackgroundColor).opacity(0.85)
        context.fill(Path(CGRect(x: 0, y: 0, width: size.width, height: rulerWidth)), with: .color(band))
        context.fill(Path(CGRect(x: 0, y: rulerWidth, width: rulerWidth, height: max(0, size.height - rulerWidth))), with: .color(band))

        var ticks = Path()
        for tick in DesignRuler.ticks(length: Double(size.width), spec: spec) where tick.position > 0 {
            let x = CGFloat(tick.position) + 0.5
            let length: CGFloat = tick.isMajor ? 8 : 4
            ticks.move(to: CGPoint(x: x, y: rulerWidth - length))
            ticks.addLine(to: CGPoint(x: x, y: rulerWidth))
            if let label = tick.label {
                context.draw(rulerText(label), at: CGPoint(x: x + 2, y: 1), anchor: .topLeading)
            }
        }
        for tick in DesignRuler.ticks(length: Double(size.height), spec: spec) where tick.position > 0 {
            let y = CGFloat(tick.position) + 0.5
            let length: CGFloat = tick.isMajor ? 8 : 4
            ticks.move(to: CGPoint(x: rulerWidth - length, y: y))
            ticks.addLine(to: CGPoint(x: rulerWidth, y: y))
            if let label = tick.label, tick.position > Double(rulerWidth) {
                context.draw(rulerText(label), at: CGPoint(x: 1, y: y + 1), anchor: .topLeading)
            }
        }
        context.stroke(ticks, with: .color(Color.primary.opacity(0.7)), lineWidth: 1)
    }

    private static func rulerText(_ string: String) -> Text {
        Text(string)
            .font(.system(size: 8, weight: .medium).monospacedDigit())
            .foregroundStyle(Color.primary)
    }

    private static func drawMark(_ mark: DesignPoint, pointer: DesignPoint?, in context: inout GraphicsContext) {
        let center = CGPoint(x: mark.x, y: mark.y)
        context.stroke(
            Path(ellipseIn: CGRect(x: center.x - 4, y: center.y - 4, width: 8, height: 8)),
            with: .color(crosshairColor), lineWidth: 1.5)
        if let pointer {
            var line = Path()
            line.move(to: center)
            line.addLine(to: CGPoint(x: pointer.x, y: pointer.y))
            context.stroke(line, with: .color(crosshairColor), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
        }
    }

    private static func drawCrosshair(at pointer: DesignPoint, mark: DesignPoint?, in context: inout GraphicsContext, size: CGSize) {
        var cross = Path()
        cross.move(to: CGPoint(x: pointer.x, y: 0))
        cross.addLine(to: CGPoint(x: pointer.x, y: size.height))
        cross.move(to: CGPoint(x: 0, y: pointer.y))
        cross.addLine(to: CGPoint(x: size.width, y: pointer.y))
        context.stroke(cross, with: .color(crosshairColor.opacity(0.8)), lineWidth: 1)

        let text = context.resolve(
            Text(DesignMeasure.readout(pointer: pointer, mark: mark))
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(Color.white))
        let textSize = text.measure(in: CGSize(width: max(40, size.width - 16), height: 200))
        let padding: CGFloat = 4
        let labelSize = DesignSize(width: Double(textSize.width + padding * 2), height: Double(textSize.height + padding * 2))
        let origin = DesignMeasure.labelOrigin(
            pointer: pointer, labelSize: labelSize,
            in: DesignSize(width: Double(size.width), height: Double(size.height)))
        let box = CGRect(x: origin.x, y: origin.y, width: labelSize.width, height: labelSize.height)
        context.fill(Path(roundedRect: box, cornerRadius: 4), with: .color(Color.black.opacity(0.75)))
        context.draw(text, in: box.insetBy(dx: padding, dy: padding))
    }

    private static func drawResizeGrip(color: Color, in context: inout GraphicsContext, size: CGSize) {
        var grip = Path()
        for offset in [4.0, 8.0, 12.0] {
            grip.move(to: CGPoint(x: size.width - CGFloat(offset), y: size.height - 2))
            grip.addLine(to: CGPoint(x: size.width - 2, y: size.height - CGFloat(offset)))
        }
        context.stroke(grip, with: .color(color), lineWidth: 1.5)
    }
}
#endif
