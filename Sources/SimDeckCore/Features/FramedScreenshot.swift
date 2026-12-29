import Foundation

// Framed screenshots: a screenshot placed inside a plain, generic device frame
// on a colored background, with an optional caption, sized for store listings.
// The frame is drawn from simple shapes (rounded rectangles and a camera dot or
// pill). It is not a copy of any maker's device artwork and carries no logos.

/// A color in sRGB, read from and written as a hex string such as "#1E88E5".
public struct FramedScreenshotColor: Equatable, Hashable, Sendable, Codable {
    /// Each part goes from 0 to 1.
    public var red: Double
    public var green: Double
    public var blue: Double
    public var alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = Self.clamp(red)
        self.green = Self.clamp(green)
        self.blue = Self.clamp(blue)
        self.alpha = Self.clamp(alpha)
    }

    /// Reads "#RGB", "#RRGGBB" or "#RRGGBBAA" (the "#" is optional, any letter case).
    public init(hex: String) throws {
        var text = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("#") { text.removeFirst() }
        let digits = text.unicodeScalars.compactMap { Self.hexValue($0) }
        guard digits.count == text.unicodeScalars.count else {
            throw CommandError.invalidInput("\"\(hex)\" isn't a color. Use a hex color such as #1E88E5.")
        }
        func pair(_ index: Int) -> Double { Double(digits[index] * 16 + digits[index + 1]) / 255 }
        switch digits.count {
        case 3:
            self.init(
                red: Double(digits[0] * 17) / 255,
                green: Double(digits[1] * 17) / 255,
                blue: Double(digits[2] * 17) / 255)
        case 6:
            self.init(red: pair(0), green: pair(2), blue: pair(4))
        case 8:
            self.init(red: pair(0), green: pair(2), blue: pair(4), alpha: pair(6))
        default:
            throw CommandError.invalidInput("\"\(hex)\" isn't a color. Use a hex color such as #1E88E5.")
        }
    }

    /// "#RRGGBB", or "#RRGGBBAA" when the color is see-through.
    public var hexString: String {
        func byte(_ value: Double) -> String {
            let number = Int((value * 255).rounded())
            let text = String(number, radix: 16, uppercase: true)
            return text.count == 1 ? "0" + text : text
        }
        let base = "#" + byte(red) + byte(green) + byte(blue)
        return byte(alpha) == "FF" ? base : base + byte(alpha)
    }

    /// How bright the color looks (WCAG relative luminance, 0 is black and 1 is white).
    public var luminance: Double {
        func linear(_ c: Double) -> Double {
            c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// True when dark text reads better on this color than white text.
    public var isLight: Bool {
        // Contrast with black is (L + 0.05) / 0.05, with white 1.05 / (L + 0.05); they're equal near L = 0.179.
        luminance > 0.179
    }

    public static let black = FramedScreenshotColor(red: 0, green: 0, blue: 0)
    public static let white = FramedScreenshotColor(red: 1, green: 1, blue: 1)

    private static func clamp(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(max(value, 0), 1)
    }

    private static func hexValue(_ scalar: Unicode.Scalar) -> Int? {
        switch scalar {
        case "0"..."9": return Int(scalar.value - 48)
        case "a"..."f": return Int(scalar.value - 97 + 10)
        case "A"..."F": return Int(scalar.value - 65 + 10)
        default: return nil
        }
    }

    // Stored as a hex string so saved styles stay readable.
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        try self.init(hex: container.decode(String.self))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(hexString)
    }
}

/// The color of the generic device body.
public enum FramedScreenshotFrameColor: String, CaseIterable, Sendable, Codable, Identifiable {
    case black
    case silver
    case white

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .black: return "Black"
        case .silver: return "Silver"
        case .white: return "White"
        }
    }

    /// The outer body.
    public var body: FramedScreenshotColor {
        switch self {
        case .black: return FramedScreenshotColor(red: 0.13, green: 0.13, blue: 0.14)
        case .silver: return FramedScreenshotColor(red: 0.80, green: 0.81, blue: 0.83)
        case .white: return FramedScreenshotColor(red: 0.95, green: 0.95, blue: 0.96)
        }
    }

    /// The thin band around the screen, inside the body.
    public var bezel: FramedScreenshotColor {
        switch self {
        case .black, .silver: return FramedScreenshotColor(red: 0.02, green: 0.02, blue: 0.02)
        case .white: return FramedScreenshotColor(red: 0.99, green: 0.99, blue: 0.99)
        }
    }

    /// The camera dot or pill.
    public var camera: FramedScreenshotColor {
        FramedScreenshotColor(red: 0.04, green: 0.04, blue: 0.05)
    }
}

/// A generic camera cut-out drawn at the top of the screen.
public enum FramedScreenshotCamera: String, CaseIterable, Sendable, Codable, Identifiable {
    case none
    case dot
    case pill

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none: return "No camera"
        case .dot: return "Camera dot"
        case .pill: return "Camera pill"
        }
    }
}

public enum FramedScreenshotCaptionPosition: String, CaseIterable, Sendable, Codable, Identifiable {
    case top
    case bottom

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .top: return "Top"
        case .bottom: return "Bottom"
        }
    }
}

/// The picture's final size. Store presets use the sizes the stores accept;
/// `fit` makes the picture just big enough for the screenshot at full size.
public enum FramedScreenshotCanvas: String, CaseIterable, Sendable, Codable, Identifiable {
    case appStore69
    case appStore65
    case googlePlayPhone
    case fit

    public var id: String { rawValue }

    /// Width and height in pixels, or nil for `fit`.
    public var size: (width: Int, height: Int)? {
        switch self {
        case .appStore69: return (1320, 2868)
        case .appStore65: return (1284, 2778)
        case .googlePlayPhone: return (1080, 1920)
        case .fit: return nil
        }
    }

    public var displayName: String {
        switch self {
        case .appStore69: return "App Store 6.9\" (1320 × 2868)"
        case .appStore65: return "App Store 6.5\" (1284 × 2778)"
        case .googlePlayPhone: return "Google Play phone (1080 × 1920)"
        case .fit: return "Fit the screenshot"
        }
    }
}

/// How a framed screenshot looks. Saved as JSON, so missing keys fall back to defaults.
public struct FramedScreenshotStyle: Equatable, Sendable, Codable {
    public var background: FramedScreenshotColor
    /// When set, the background fades from `background` at the top to this color at the bottom.
    public var gradientEnd: FramedScreenshotColor?
    public var frameColor: FramedScreenshotFrameColor
    public var camera: FramedScreenshotCamera
    public var canvas: FramedScreenshotCanvas
    /// Empty means no caption.
    public var caption: String
    public var captionPosition: FramedScreenshotCaptionPosition
    /// nil picks black or white, whichever reads better on the background.
    public var captionColor: FramedScreenshotColor?

    public init(
        background: FramedScreenshotColor = FramedScreenshotColor(red: 0.12, green: 0.53, blue: 0.90),
        gradientEnd: FramedScreenshotColor? = nil,
        frameColor: FramedScreenshotFrameColor = .black,
        camera: FramedScreenshotCamera = .pill,
        canvas: FramedScreenshotCanvas = .appStore69,
        caption: String = "",
        captionPosition: FramedScreenshotCaptionPosition = .top,
        captionColor: FramedScreenshotColor? = nil
    ) {
        self.background = background
        self.gradientEnd = gradientEnd
        self.frameColor = frameColor
        self.camera = camera
        self.canvas = canvas
        self.caption = caption
        self.captionPosition = captionPosition
        self.captionColor = captionColor
    }

    /// The caption without surrounding spaces, or nil when there is none.
    public var trimmedCaption: String? {
        let text = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    /// The color to draw the caption in.
    public var resolvedCaptionColor: FramedScreenshotColor {
        if let captionColor { return captionColor }
        // With a gradient, judge by the middle of the two colors.
        let base: FramedScreenshotColor
        if let end = gradientEnd {
            base = FramedScreenshotColor(
                red: (background.red + end.red) / 2,
                green: (background.green + end.green) / 2,
                blue: (background.blue + end.blue) / 2)
        } else {
            base = background
        }
        return base.isLight ? .black : .white
    }

    private enum CodingKeys: String, CodingKey {
        case background, gradientEnd, frameColor, camera, canvas, caption, captionPosition, captionColor
    }

    public init(from decoder: Decoder) throws {
        let defaults = FramedScreenshotStyle()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        background = (try? c.decodeIfPresent(FramedScreenshotColor.self, forKey: .background)) ?? defaults.background
        gradientEnd = (try? c.decodeIfPresent(FramedScreenshotColor.self, forKey: .gradientEnd)) ?? nil
        frameColor = (try? c.decodeIfPresent(FramedScreenshotFrameColor.self, forKey: .frameColor)) ?? defaults.frameColor
        camera = (try? c.decodeIfPresent(FramedScreenshotCamera.self, forKey: .camera)) ?? defaults.camera
        canvas = (try? c.decodeIfPresent(FramedScreenshotCanvas.self, forKey: .canvas)) ?? defaults.canvas
        caption = (try? c.decodeIfPresent(String.self, forKey: .caption)) ?? defaults.caption
        captionPosition = (try? c.decodeIfPresent(FramedScreenshotCaptionPosition.self, forKey: .captionPosition))
            ?? defaults.captionPosition
        captionColor = (try? c.decodeIfPresent(FramedScreenshotColor.self, forKey: .captionColor)) ?? nil
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(background, forKey: .background)
        try c.encodeIfPresent(gradientEnd, forKey: .gradientEnd)
        try c.encode(frameColor, forKey: .frameColor)
        try c.encode(camera, forKey: .camera)
        try c.encode(canvas, forKey: .canvas)
        try c.encode(caption, forKey: .caption)
        try c.encode(captionPosition, forKey: .captionPosition)
        try c.encodeIfPresent(captionColor, forKey: .captionColor)
    }

    /// The style as a JSON string, for `@AppStorage`.
    public var jsonString: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(self) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    /// Reads a style saved with `jsonString`; anything unreadable gives the default style.
    public init(jsonString: String) {
        guard let data = jsonString.data(using: .utf8), !data.isEmpty,
              let style = try? JSONDecoder().decode(FramedScreenshotStyle.self, from: data)
        else {
            self.init()
            return
        }
        self = style
    }
}

/// A rectangle with its origin at the top-left corner, in pixels.
public struct FramedScreenshotRect: Equatable, Sendable, Codable {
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

    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
    public var midX: Double { x + width / 2 }
    public var midY: Double { y + height / 2 }

    /// The same rectangle shrunk by `amount` on every side.
    public func inset(by amount: Double) -> FramedScreenshotRect {
        FramedScreenshotRect(x: x + amount, y: y + amount, width: width - 2 * amount, height: height - 2 * amount)
    }
}

/// Where everything goes on the canvas. All sizes are in pixels, origin at the top-left.
public struct FramedScreenshotLayout: Equatable, Sendable {
    public var canvasWidth: Int
    public var canvasHeight: Int
    /// The outer edge of the device body.
    public var frameRect: FramedScreenshotRect
    public var frameCornerRadius: Double
    /// The thin bezel band, inside the body edge.
    public var bezelRect: FramedScreenshotRect
    public var bezelCornerRadius: Double
    /// Where the screenshot goes; same shape as the screenshot.
    public var screenRect: FramedScreenshotRect
    public var screenCornerRadius: Double
    /// The camera dot or pill, if any. Its corner radius is half its height.
    public var cameraRect: FramedScreenshotRect?
    /// The box the caption is centered in, if there is a caption.
    public var captionRect: FramedScreenshotRect?
    /// A starting font size for the caption; the renderer may shrink it to fit.
    public var captionFontSize: Double

    /// Bezel thickness as a share of the screen width.
    public static let defaultBezelRatio = 0.035
    /// Space around the frame as a share of the canvas width.
    public static let defaultPaddingRatio = 0.08
    /// Height of the caption box as a share of the canvas height.
    public static let defaultCaptionRatio = 0.14
    /// Screen corner radius as a share of the screen width (today's phones have rounded screens).
    public static let screenCornerRatio = 0.09
    /// Share of the bezel that is body color; the rest is the bezel band.
    public static let bodyEdgeShare = 0.4

    /// Works out the layout for a screenshot `screenshotWidth` × `screenshotHeight` pixels.
    public static func make(
        screenshotWidth: Int,
        screenshotHeight: Int,
        canvas: FramedScreenshotCanvas,
        camera: FramedScreenshotCamera = .none,
        hasCaption: Bool = false,
        captionPosition: FramedScreenshotCaptionPosition = .top,
        bezelRatio: Double = defaultBezelRatio,
        paddingRatio: Double = defaultPaddingRatio,
        captionRatio: Double = defaultCaptionRatio
    ) throws -> FramedScreenshotLayout {
        guard screenshotWidth > 0, screenshotHeight > 0 else {
            throw CommandError.invalidInput("The picture is empty, so there's nothing to frame.")
        }
        guard bezelRatio >= 0, bezelRatio < 0.5, paddingRatio >= 0, paddingRatio < 0.4,
              captionRatio >= 0, captionRatio < 0.5
        else {
            throw CommandError.invalidInput("The frame settings are out of range.")
        }
        let sw = Double(screenshotWidth)
        let sh = Double(screenshotHeight)
        // Frame size in screenshot pixels: the bezel is the same on every side.
        let bezel0 = sw * bezelRatio
        let frameW0 = sw + 2 * bezel0
        let frameH0 = sh + 2 * bezel0

        let canvasW: Double
        let canvasH: Double
        let padding: Double
        let captionHeight: Double
        let scale: Double
        if let size = canvas.size {
            canvasW = Double(size.width)
            canvasH = Double(size.height)
            padding = canvasW * paddingRatio
            captionHeight = hasCaption ? canvasH * captionRatio : 0
            let availableW = canvasW - 2 * padding
            let availableH = canvasH - 2 * padding - captionHeight
            scale = min(availableW / frameW0, availableH / frameH0)
        } else {
            // Fit: keep the screenshot at full size and grow the canvas around it.
            scale = 1
            padding = (frameW0 * paddingRatio).rounded()
            captionHeight = hasCaption ? (frameH0 * captionRatio).rounded() : 0
            canvasW = (frameW0 + 2 * padding).rounded()
            canvasH = (frameH0 + 2 * padding + captionHeight).rounded()
        }

        let frameW = frameW0 * scale
        let frameH = frameH0 * scale
        let bezel = bezel0 * scale
        // The frame is centered in the space left over after padding and caption.
        let regionTop = padding + (hasCaption && captionPosition == .top ? captionHeight : 0)
        let regionHeight = canvasH - 2 * padding - captionHeight
        let frameRect = FramedScreenshotRect(
            x: (canvasW - frameW) / 2,
            y: regionTop + (regionHeight - frameH) / 2,
            width: frameW,
            height: frameH)
        let screenRect = frameRect.inset(by: bezel)
        let screenRadius = screenRect.width * screenCornerRatio
        let bodyEdge = bezel * bodyEdgeShare
        let bezelRect = frameRect.inset(by: bodyEdge)

        var cameraRect: FramedScreenshotRect?
        switch camera {
        case .none:
            cameraRect = nil
        case .dot:
            let size = screenRect.width * 0.035
            cameraRect = FramedScreenshotRect(
                x: screenRect.midX - size / 2, y: screenRect.y + screenRect.width * 0.03, width: size, height: size)
        case .pill:
            let width = screenRect.width * 0.28
            let height = screenRect.width * 0.08
            cameraRect = FramedScreenshotRect(
                x: screenRect.midX - width / 2, y: screenRect.y + screenRect.width * 0.03, width: width, height: height)
        }

        var captionRect: FramedScreenshotRect?
        if hasCaption {
            let y = captionPosition == .top ? padding : canvasH - padding - captionHeight
            captionRect = FramedScreenshotRect(x: padding, y: y, width: canvasW - 2 * padding, height: captionHeight)
        }

        return FramedScreenshotLayout(
            canvasWidth: Int(canvasW),
            canvasHeight: Int(canvasH),
            frameRect: frameRect,
            frameCornerRadius: screenRadius + bezel,
            bezelRect: bezelRect,
            bezelCornerRadius: screenRadius + bezel - bodyEdge,
            screenRect: screenRect,
            screenCornerRadius: screenRadius,
            cameraRect: cameraRect,
            captionRect: captionRect,
            captionFontSize: captionHeight * 0.3)
    }

    /// The layout for `style`.
    public static func make(screenshotWidth: Int, screenshotHeight: Int, style: FramedScreenshotStyle) throws
        -> FramedScreenshotLayout
    {
        try make(
            screenshotWidth: screenshotWidth,
            screenshotHeight: screenshotHeight,
            canvas: style.canvas,
            camera: style.camera,
            hasCaption: style.trimmedCaption != nil,
            captionPosition: style.captionPosition)
    }
}

/// File names for framed pictures.
public enum FramedScreenshotNaming {
    /// "shot.png" becomes "shot framed.png"; any other extension also becomes ".png".
    public static func framedFileName(for original: String) -> String {
        var base = (original as NSString).deletingPathExtension
        if base.isEmpty { base = "Screenshot" }
        return base + " framed.png"
    }
}
