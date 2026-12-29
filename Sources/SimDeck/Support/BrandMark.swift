#if os(macOS)
import AppKit
import SwiftUI

/// SimDeck's own mark: an Android phone outline behind an iPhone with three toggles.
/// It matches the app icon (assets/AppIcon.svg) and is drawn in code, so the menu bar
/// needs no image files and no SF Symbol (Apple's symbols can't be used as a logo).
enum BrandMark {
    /// A template image for the menu bar: macOS tints it for light, dark and highlighted bars.
    static let menuBarImage: NSImage = image(pointSize: 18)

    /// The mark at any size, as a template image (black on clear).
    static func image(pointSize: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: pointSize, height: pointSize), flipped: true) { _ in
            draw(scale: pointSize / 36)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "SimDeck"
        return image
    }

    /// Draws the mark on a 36 × 36 grid (top-left origin), scaled by `scale`.
    private static func draw(scale: CGFloat) {
        NSColor.black.setFill()
        NSColor.black.setStroke()

        // Back phone (Android): an outline, tilted left.
        let back = NSBezierPath(
            roundedRect: NSRect(x: 6, y: 8, width: 12, height: 21), xRadius: 2.5, yRadius: 2.5)
        back.lineWidth = 2
        back.lineJoinStyle = .round
        back.transform(using: rotation(degrees: -12, aroundX: 12, y: 19, scale: scale))
        back.stroke()

        // Front phone (iPhone): solid, tilted right, with three toggles cut out.
        let front = NSBezierPath(
            roundedRect: NSRect(x: 15, y: 6, width: 14, height: 24), xRadius: 3.8, yRadius: 3.8)
        for top in [11.0, 16.5, 22.0] as [CGFloat] {
            front.append(NSBezierPath(
                roundedRect: NSRect(x: 19, y: top, width: 6.5, height: 3.6), xRadius: 1.8, yRadius: 1.8))
        }
        front.windingRule = .evenOdd
        front.transform(using: rotation(degrees: 9, aroundX: 22, y: 18, scale: scale))
        front.fill()
    }

    private static func rotation(degrees: CGFloat, aroundX x: CGFloat, y: CGFloat, scale: CGFloat) -> AffineTransform {
        var transform = AffineTransform(scale: scale)
        transform.translate(x: x, y: y)
        transform.rotate(byDegrees: degrees)
        transform.translate(x: -x, y: -y)
        return transform
    }
}

/// The mark as a SwiftUI view, tinted with the current foreground style.
struct BrandMarkView: View {
    var size: CGFloat

    var body: some View {
        Image(nsImage: BrandMark.image(pointSize: size))
            .renderingMode(.template)
            .resizable()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
#endif
