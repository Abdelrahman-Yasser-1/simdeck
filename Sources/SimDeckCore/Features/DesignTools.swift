import Foundation

// Math for the Design tools: the image overlay and the grid and ruler.
// Both are floating windows the user places over a simulator or emulator,
// so nothing here talks to a device. Foundation only, so it is tested on Linux.

// MARK: - Geometry

/// A point in points. Which way y grows is stated where it matters.
public struct DesignPoint: Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

public struct DesignSize: Equatable, Sendable {
    public var width: Double
    public var height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }
}

/// A window frame in screen coordinates, where y grows upwards (as on the Mac).
public struct DesignRect: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var maxY: Double { y + height }
    public var size: DesignSize { DesignSize(width: width, height: height) }
}

// MARK: - Numbers on screen

public enum DesignFormat {
    /// "12" for whole numbers, "12.5" otherwise (one decimal at most).
    public static func points(_ value: Double) -> String {
        guard value.isFinite, abs(value) < 1_000_000_000 else { return "–" }
        let rounded = (value * 10).rounded() / 10
        if rounded == rounded.rounded() {
            return String(Int(rounded))
        }
        return String(format: "%.1f", rounded)
    }
}

/// Keeps an opacity inside 0...1. Anything that isn't a number counts as fully visible.
public enum DesignOpacity {
    public static func clamped(_ value: Double) -> Double {
        guard !value.isNaN else { return 1 }
        return min(1, max(0, value))
    }

    /// "50%".
    public static func percentText(_ value: Double) -> String {
        "\(Int((clamped(value) * 100).rounded()))%"
    }
}

// MARK: - Grid

/// One grid line, `position` points from the left (vertical lines) or the top (horizontal lines).
public struct DesignGridLine: Equatable, Sendable {
    public var position: Double
    public var isMajor: Bool

    public init(position: Double, isMajor: Bool) {
        self.position = position
        self.isMajor = isMajor
    }
}

public struct DesignGridLines: Equatable, Sendable {
    /// Lines that run top to bottom, by x.
    public var vertical: [DesignGridLine]
    /// Lines that run left to right, by y (from the top).
    public var horizontal: [DesignGridLine]
}

/// A square grid: a line every `spacing` points, every `majorEvery`-th one stronger.
public struct DesignGridSpec: Equatable, Sendable {
    /// The spacings the panel offers.
    public static let spacingChoices: [Double] = [4, 8, 16]
    public static let minimumSpacing: Double = 2
    /// Caps the work for absurd sizes.
    public static let maximumLineCount = 5_000

    public private(set) var spacing: Double
    public private(set) var majorEvery: Int

    public init(spacing: Double = 8, majorEvery: Int = 4) {
        self.spacing = spacing.isFinite ? max(Self.minimumSpacing, spacing) : 8
        self.majorEvery = max(1, majorEvery)
    }

    /// Distance between two major lines.
    public var majorSpacing: Double { spacing * Double(majorEvery) }

    /// Line positions from 0 up to and including `length`.
    public func lines(along length: Double) -> [DesignGridLine] {
        guard length.isFinite, length >= 0 else { return [] }
        // A small tolerance so 800 / 8 still includes the line at 800.
        let last = min(Self.maximumLineCount, Int(((length + 1e-9) / spacing).rounded(.down)))
        return (0...last).map { index in
            DesignGridLine(position: Double(index) * spacing, isMajor: index % majorEvery == 0)
        }
    }

    public func lines(width: Double, height: Double) -> DesignGridLines {
        DesignGridLines(vertical: lines(along: width), horizontal: lines(along: height))
    }
}

/// Grid line colors the panel offers, as red/green/blue in 0...1.
public enum DesignGridColor: String, CaseIterable, Identifiable, Sendable {
    case magenta, red, blue, green, black, white

    public var id: String { rawValue }

    public var name: String { rawValue.capitalized }

    public var red: Double {
        switch self {
        case .magenta: 1
        case .red: 1
        case .blue: 0.1
        case .green: 0.1
        case .black: 0
        case .white: 1
        }
    }

    public var green: Double {
        switch self {
        case .magenta: 0.2
        case .red: 0.23
        case .blue: 0.45
        case .green: 0.75
        case .black: 0
        case .white: 1
        }
    }

    public var blue: Double {
        switch self {
        case .magenta: 0.8
        case .red: 0.19
        case .blue: 1
        case .green: 0.3
        case .black: 0
        case .white: 1
        }
    }
}

/// Common screen sizes in points, to size the grid window over a device's screen.
public struct DesignScreenPreset: Equatable, Sendable, Identifiable {
    public var name: String
    public var size: DesignSize

    public var id: String { name }

    public init(name: String, width: Double, height: Double) {
        self.name = name
        self.size = DesignSize(width: width, height: height)
    }

    /// "iPhone 16 Pro · 402 × 874".
    public var title: String {
        "\(name) · \(DesignFormat.points(size.width)) × \(DesignFormat.points(size.height))"
    }

    public static let all: [DesignScreenPreset] = [
        DesignScreenPreset(name: "iPhone SE", width: 375, height: 667),
        DesignScreenPreset(name: "iPhone 16", width: 393, height: 852),
        DesignScreenPreset(name: "iPhone 16 Pro", width: 402, height: 874),
        DesignScreenPreset(name: "iPhone 16 Plus", width: 430, height: 932),
        DesignScreenPreset(name: "iPhone 16 Pro Max", width: 440, height: 956),
        DesignScreenPreset(name: "Android small", width: 360, height: 800),
        DesignScreenPreset(name: "Android (Pixel)", width: 412, height: 915),
    ]
}

// MARK: - Ruler

public struct DesignRulerTick: Equatable, Sendable {
    public var position: Double
    public var isMajor: Bool
    /// Only some major ticks carry a number, so labels never crowd.
    public var label: String?

    public init(position: Double, isMajor: Bool, label: String?) {
        self.position = position
        self.isMajor = isMajor
        self.label = label
    }
}

public enum DesignRuler {
    /// Ticks along a ruler of `length` points: one per grid line, majors where the grid has them,
    /// and a number on major ticks at least `minimumLabelGap` points apart. 0 gets no number
    /// (it sits in the corner where the two rulers meet).
    public static func ticks(length: Double, spec: DesignGridSpec, minimumLabelGap: Double = 30) -> [DesignRulerTick] {
        let gap = minimumLabelGap.isFinite ? max(0, minimumLabelGap) : 0
        let majorsPerLabel = max(1, Int((gap / spec.majorSpacing).rounded(.up)))
        let linesPerLabel = spec.majorEvery * majorsPerLabel
        return spec.lines(along: length).enumerated().map { index, line in
            let labeled = index > 0 && index % linesPerLabel == 0
            return DesignRulerTick(
                position: line.position,
                isMajor: line.isMajor,
                label: labeled ? DesignFormat.points(line.position) : nil)
        }
    }
}

// MARK: - Image overlay

/// How the design was exported. Figma exports at @1x, @2x or @3x; the simulator shows points,
/// so a @3x image is drawn at a third of its pixel size.
public enum DesignOverlayScale: Int, CaseIterable, Identifiable, Sendable {
    case x1 = 1
    case x2 = 2
    case x3 = 3

    public var id: Int { rawValue }
    public var factor: Double { Double(rawValue) }
    public var title: String { "@\(rawValue)x" }

    /// Phone screen widths in points, used to guess the export scale from an image's width.
    public static let commonPointWidths: [Double] = [320, 360, 375, 390, 393, 402, 412, 414, 428, 430, 440]

    /// The scale that turns `pixelWidth` into a common phone width, preferring @3x, then @2x, then @1x.
    /// Nil when no scale fits (the user picks one).
    public static func suggested(forPixelWidth pixelWidth: Double) -> DesignOverlayScale? {
        guard pixelWidth.isFinite, pixelWidth > 0 else { return nil }
        for scale in [DesignOverlayScale.x3, .x2, .x1] {
            let points = pixelWidth / scale.factor
            if commonPointWidths.contains(where: { abs($0 - points) < 0.01 }) {
                return scale
            }
        }
        return nil
    }
}

/// The picked image's size: pixels for PNG/JPG, points for a PDF (vector, already 1x).
public struct DesignOverlaySource: Equatable, Sendable {
    public var pixelWidth: Double
    public var pixelHeight: Double
    public var isVector: Bool

    public init(pixelWidth: Double, pixelHeight: Double, isVector: Bool) {
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.isVector = isVector
    }

    public var isUsable: Bool {
        pixelWidth.isFinite && pixelHeight.isFinite && pixelWidth >= 1 && pixelHeight >= 1
    }
}

public enum DesignOverlayLayout {
    /// The zoom the panel allows, as a fraction (1 = 100%).
    public static let zoomRange: ClosedRange<Double> = 0.25...4

    public static func clampedZoom(_ zoom: Double) -> Double {
        guard zoom.isFinite else { return 1 }
        return min(zoomRange.upperBound, max(zoomRange.lowerBound, zoom))
    }

    /// The overlay's size on screen in points. `zoom` matches a simulator window shown larger or
    /// smaller than point-for-point (1 = Simulator's Window › Point Accurate).
    public static func displaySize(source: DesignOverlaySource, scale: DesignOverlayScale, zoom: Double = 1) -> DesignSize {
        let factor = source.isVector ? 1 : scale.factor
        let zoom = clampedZoom(zoom)
        let width = source.pixelWidth.isFinite ? source.pixelWidth : 1
        let height = source.pixelHeight.isFinite ? source.pixelHeight : 1
        return DesignSize(
            width: max(1, width / factor * zoom),
            height: max(1, height / factor * zoom))
    }
}

// MARK: - Moving and resizing the floating windows

public enum DesignNudgeDirection: Sendable, CaseIterable {
    case up, down, left, right

    /// The Mac's virtual key codes for the arrow keys.
    public init?(macKeyCode: UInt16) {
        switch macKeyCode {
        case 123: self = .left
        case 124: self = .right
        case 125: self = .down
        case 126: self = .up
        default: return nil
        }
    }

    /// How far a window moves, in screen coordinates (y grows upwards).
    public func delta(step: Double) -> DesignPoint {
        switch self {
        case .up: DesignPoint(x: 0, y: step)
        case .down: DesignPoint(x: 0, y: -step)
        case .left: DesignPoint(x: -step, y: 0)
        case .right: DesignPoint(x: step, y: 0)
        }
    }
}

public enum DesignNudge {
    /// 1 pt per arrow key press, 10 pt with Shift.
    public static func step(large: Bool) -> Double { large ? 10 : 1 }
}

public enum DesignResize {
    /// The same window with a new size, its top-left corner left where it was.
    public static func keepingTopLeft(_ frame: DesignRect, size: DesignSize) -> DesignRect {
        DesignRect(x: frame.x, y: frame.maxY - size.height, width: size.width, height: size.height)
    }

    /// Dragging the bottom-right corner by (dx, dy) in screen coordinates (y grows upwards):
    /// the top-left corner stays put and the size never drops below `minimum`.
    public static func draggingBottomRight(_ start: DesignRect, dx: Double, dy: Double, minimum: DesignSize) -> DesignRect {
        let width = max(minimum.width, start.width + (dx.isFinite ? dx : 0))
        let height = max(minimum.height, start.height - (dy.isFinite ? dy : 0))
        return keepingTopLeft(start, size: DesignSize(width: width, height: height))
    }

    /// Whether a point measured from the window's top-left is on the bottom-right resize grip.
    public static func isOnResizeGrip(_ point: DesignPoint, in size: DesignSize, grip: Double = 16) -> Bool {
        point.x >= size.width - grip && point.x <= size.width
            && point.y >= size.height - grip && point.y <= size.height
    }
}

// MARK: - Measuring

public enum DesignMeasure {
    /// Straight-line distance in points.
    public static func distance(a: DesignPoint, b: DesignPoint) -> Double {
        let dx = b.x - a.x
        let dy = b.y - a.y
        return (dx * dx + dy * dy).squareRoot()
    }

    /// The crosshair text, with points measured from the window's top-left (y grows downwards):
    /// "x 120, y 48", or with a mark "x 120, y 48 · from mark 16 right, 8 down (17.9 pt)".
    public static func readout(pointer: DesignPoint, mark: DesignPoint? = nil) -> String {
        let position = "x \(DesignFormat.points(pointer.x)), y \(DesignFormat.points(pointer.y))"
        guard let mark else { return position }
        let dx = pointer.x - mark.x
        let dy = pointer.y - mark.y
        let across = "\(DesignFormat.points(abs(dx))) \(dx < 0 ? "left" : "right")"
        let down = "\(DesignFormat.points(abs(dy))) \(dy < 0 ? "up" : "down")"
        let total = DesignFormat.points(distance(a: mark, b: pointer))
        return "\(position) · from mark \(across), \(down) (\(total) pt)"
    }

    /// Where to put a label of `labelSize` next to the pointer (top-left origin, y down):
    /// below-right of it, flipped to the other side near an edge, never outside the window.
    public static func labelOrigin(pointer: DesignPoint, labelSize: DesignSize, in container: DesignSize, offset: Double = 12) -> DesignPoint {
        var x = pointer.x + offset
        if x + labelSize.width > container.width { x = pointer.x - offset - labelSize.width }
        var y = pointer.y + offset
        if y + labelSize.height > container.height { y = pointer.y - offset - labelSize.height }
        x = max(0, min(x, container.width - labelSize.width))
        y = max(0, min(y, container.height - labelSize.height))
        return DesignPoint(x: x, y: y)
    }
}
