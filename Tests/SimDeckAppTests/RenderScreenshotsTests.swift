#if os(macOS)
import AppKit
import Foundation
import Testing
@testable import SimDeck

/// Renders the panel to PNGs with sample devices. Runs only when
/// SIMDECK_RENDER_DIR is set (see .github/workflows/screenshots.yml).
@Suite struct RenderScreenshotsTests {
    static var folder: String? { ProcessInfo.processInfo.environment["SIMDECK_RENDER_DIR"] }

    @MainActor
    @Test(.enabled(if: folder != nil, "Set SIMDECK_RENDER_DIR to render screenshots"))
    func renderPanel() throws {
        _ = NSApplication.shared
        let files = try ScreenshotRendering.renderAll(to: URL(fileURLWithPath: Self.folder!))
        #expect(!files.isEmpty)
        for file in files {
            let size = (try FileManager.default.attributesOfItem(atPath: file.path)[.size] as? NSNumber)?.intValue ?? 0
            #expect(size > 1_000, "\(file.lastPathComponent) looks empty")
        }
    }
}
#else
// The app target is macOS only; nothing to test on Linux.
#endif
