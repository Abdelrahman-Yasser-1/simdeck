#if os(macOS)
import AppKit
import CoreGraphics
import Foundation
import ImageIO
import SimDeckCore
import SwiftUI

/// Draws a picture inside a plain, generic device frame on a colored background
/// and saves it as a PNG. The frame is made of simple rounded rectangles, with no
/// maker's artwork or logos.
@MainActor
enum FramedScreenshotRenderer {
    /// Reads the picture at `source`, frames it with `style` and writes a PNG to `destination`.
    static func render(imageAt source: URL, style: FramedScreenshotStyle, to destination: URL) throws {
        let image = try loadImage(at: source)
        let data = try pngData(for: image, style: style)
        do {
            try data.write(to: destination, options: .atomic)
        } catch {
            throw CommandError.invalidOutput(
                "Couldn't save the framed picture to \(destination.path): \(error.localizedDescription)")
        }
    }

    static func loadImage(at url: URL) throws -> CGImage {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else {
            throw CommandError.invalidInput("\(url.lastPathComponent) couldn't be opened as a picture.")
        }
        return image
    }

    static func pngData(for image: CGImage, style: FramedScreenshotStyle) throws -> Data {
        let layout = try FramedScreenshotLayout.make(
            screenshotWidth: image.width, screenshotHeight: image.height, style: style)
        let width = layout.canvasWidth
        let height = layout.canvasHeight
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else {
            throw CommandError.invalidOutput("Couldn't make a \(width) × \(height) picture to draw on.")
        }
        context.interpolationQuality = .high
        let canvasHeight = Double(height)

        // Core Graphics puts the origin at the bottom-left; the layout uses the top-left.
        func cgRect(_ r: FramedScreenshotRect) -> CGRect {
            CGRect(x: r.x, y: canvasHeight - r.y - r.height, width: r.width, height: r.height)
        }
        func roundedPath(_ r: FramedScreenshotRect, radius: Double) -> CGPath {
            let rect = cgRect(r)
            let corner = max(0, min(radius, Double(min(rect.width, rect.height)) / 2))
            return CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)
        }

        // 1. Background: one color, or a top-to-bottom fade between two.
        let full = CGRect(x: 0, y: 0, width: width, height: height)
        if let end = style.gradientEnd,
           let gradient = CGGradient(
            colorsSpace: space,
            colors: [style.background.cgColor, end.cgColor] as CFArray,
            locations: [0, 1])
        {
            context.drawLinearGradient(
                gradient, start: CGPoint(x: 0, y: full.maxY), end: CGPoint(x: 0, y: full.minY), options: [])
        } else {
            context.setFillColor(style.background.cgColor)
            context.fill(full)
        }

        // 2. Device body with a soft shadow.
        let framePath = roundedPath(layout.frameRect, radius: layout.frameCornerRadius)
        context.saveGState()
        context.setShadow(
            offset: CGSize(width: 0, height: -layout.frameRect.width * 0.012),
            blur: layout.frameRect.width * 0.05,
            color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.35))
        context.addPath(framePath)
        context.setFillColor(style.frameColor.body.cgColor)
        context.fillPath()
        context.restoreGState()

        // A faint outline so a white or silver body still shows on a light background.
        context.addPath(framePath)
        context.setStrokeColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.18))
        context.setLineWidth(max(1, layout.frameRect.width * 0.002))
        context.strokePath()

        // 3. Bezel band.
        context.addPath(roundedPath(layout.bezelRect, radius: layout.bezelCornerRadius))
        context.setFillColor(style.frameColor.bezel.cgColor)
        context.fillPath()

        // 4. The screenshot, clipped to the rounded screen.
        context.saveGState()
        context.addPath(roundedPath(layout.screenRect, radius: layout.screenCornerRadius))
        context.clip()
        context.draw(image, in: cgRect(layout.screenRect))
        context.restoreGState()

        // 5. Camera dot or pill.
        if let camera = layout.cameraRect {
            context.addPath(roundedPath(camera, radius: camera.height / 2))
            context.setFillColor(style.frameColor.camera.cgColor)
            context.fillPath()
        }

        // 6. Caption.
        if let caption = style.trimmedCaption, let box = layout.captionRect {
            drawCaption(caption, in: cgRect(box), fontSize: layout.captionFontSize,
                        color: style.resolvedCaptionColor, context: context)
        }

        guard let output = context.makeImage() else {
            throw CommandError.invalidOutput("Couldn't finish drawing the framed picture.")
        }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data as CFMutableData, "public.png" as CFString, 1, nil)
        else {
            throw CommandError.invalidOutput("Couldn't make a PNG file.")
        }
        CGImageDestinationAddImage(destination, output, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw CommandError.invalidOutput("Couldn't write the framed picture as a PNG.")
        }
        return data as Data
    }

    /// Draws centered, wrapped, bold text, shrinking it until it fits in `box`.
    private static func drawCaption(
        _ text: String, in box: CGRect, fontSize: Double, color: FramedScreenshotColor, context: CGContext
    ) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byWordWrapping

        var size = CGFloat(max(fontSize, 8))
        var attributed = NSAttributedString()
        var bounds = CGRect.zero
        for _ in 0..<24 {
            attributed = NSAttributedString(string: text, attributes: [
                .font: NSFont.systemFont(ofSize: size, weight: .bold),
                .foregroundColor: color.nsColor,
                .paragraphStyle: paragraph,
            ])
            bounds = attributed.boundingRect(
                with: CGSize(width: box.width, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading])
            if bounds.height <= box.height || size <= 8 { break }
            size *= 0.9
        }
        let textHeight = min(ceil(bounds.height), box.height)
        let textRect = CGRect(x: box.minX, y: box.midY - textHeight / 2, width: box.width, height: textHeight)

        let previous = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        attributed.draw(with: textRect, options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine])
        NSGraphicsContext.current = previous
    }
}

extension FramedScreenshotColor {
    var cgColor: CGColor {
        CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }

    var nsColor: NSColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }

    var swiftUIColor: Color {
        Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
    }

    /// The sRGB parts of a SwiftUI color, such as one picked in a `ColorPicker`.
    init(swiftUIColor color: Color) {
        let ns = NSColor(color).usingColorSpace(.sRGB) ?? .black
        self.init(
            red: Double(ns.redComponent), green: Double(ns.greenComponent),
            blue: Double(ns.blueComponent), alpha: Double(ns.alphaComponent))
    }
}
#endif
