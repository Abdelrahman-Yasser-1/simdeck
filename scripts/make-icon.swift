// Draws SimDeck's 1024 x 1024 app icon as a PNG: a blue rounded square with the
// same phone symbol the menu bar uses. Usage: make-icon <output.png>
import AppKit

let arguments = CommandLine.arguments
guard arguments.count == 2 else {
    FileHandle.standardError.write("Usage: make-icon <output.png>\n".data(using: .utf8)!)
    exit(2)
}

let side = 1024
guard let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
    let context = NSGraphicsContext(bitmapImageRep: bitmap)
else {
    FileHandle.standardError.write("Couldn't create the drawing surface.\n".data(using: .utf8)!)
    exit(1)
}

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = context

// macOS icon grid: an 824 pt rounded square centred on a 1024 pt canvas.
let tile = NSRect(x: 100, y: 100, width: 824, height: 824)
let shape = NSBezierPath(roundedRect: tile, xRadius: 185, yRadius: 185)
let gradient = NSGradient(
    starting: NSColor(srgbRed: 0.20, green: 0.55, blue: 1.00, alpha: 1),
    ending: NSColor(srgbRed: 0.10, green: 0.25, blue: 0.75, alpha: 1))
gradient?.draw(in: shape, angle: -90)

let config = NSImage.SymbolConfiguration(pointSize: 460, weight: .medium)
    .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
if let symbol = NSImage(systemSymbolName: "iphone.gen3.radiowaves.left.and.right", accessibilityDescription: nil)?
    .withSymbolConfiguration(config) {
    let size = symbol.size
    let scale = min(600 / size.width, 600 / size.height)
    let drawn = NSSize(width: size.width * scale, height: size.height * scale)
    let origin = NSPoint(x: (CGFloat(side) - drawn.width) / 2, y: (CGFloat(side) - drawn.height) / 2)
    symbol.draw(in: NSRect(origin: origin, size: drawn), from: .zero, operation: .sourceOver, fraction: 1)
}

NSGraphicsContext.restoreGraphicsState()

guard let png = bitmap.representation(using: .png, properties: [:]) else {
    FileHandle.standardError.write("Couldn't encode the PNG.\n".data(using: .utf8)!)
    exit(1)
}
do {
    try png.write(to: URL(fileURLWithPath: arguments[1]))
} catch {
    FileHandle.standardError.write("Couldn't write \(arguments[1]): \(error.localizedDescription)\n".data(using: .utf8)!)
    exit(1)
}
