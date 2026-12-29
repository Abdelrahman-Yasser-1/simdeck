import Foundation
import Testing
@testable import SimDeckCore

@Suite struct FramedScreenshotTests {
    // MARK: Hex colors

    @Test func readsSixDigitHex() throws {
        let color = try FramedScreenshotColor(hex: "#1E88E5")
        #expect(color.red == 30.0 / 255)
        #expect(color.green == 136.0 / 255)
        #expect(color.blue == 229.0 / 255)
        #expect(color.alpha == 1)
        #expect(color.hexString == "#1E88E5")
    }

    @Test func readsShortLowercaseAndNoHash() throws {
        #expect(try FramedScreenshotColor(hex: "fff") == .white)
        #expect(try FramedScreenshotColor(hex: "  #000  ") == .black)
        #expect(try FramedScreenshotColor(hex: "#abc").hexString == "#AABBCC")
        #expect(try FramedScreenshotColor(hex: "1e88e5").hexString == "#1E88E5")
    }

    @Test func readsAlphaAndWritesItBack() throws {
        let color = try FramedScreenshotColor(hex: "#11223380")
        #expect(color.alpha == 128.0 / 255)
        #expect(color.hexString == "#11223380")
        #expect(try FramedScreenshotColor(hex: "#112233FF").hexString == "#112233")
    }

    @Test(arguments: ["", "#", "#12", "#1234", "#12345", "#1234567", "#GGGGGG", "red", "#12 34 56", "#１２３"])
    func rejectsBadHex(_ text: String) {
        #expect(throws: CommandError.self) { try FramedScreenshotColor(hex: text) }
    }

    @Test func badHexMessageIsPlain() {
        do {
            _ = try FramedScreenshotColor(hex: "blue")
            Issue.record("expected an error")
        } catch {
            #expect(error.localizedDescription == "\"blue\" isn't a color. Use a hex color such as #1E88E5.")
        }
    }

    @Test func componentsAreClamped() {
        let color = FramedScreenshotColor(red: 2, green: -1, blue: .nan, alpha: 5)
        #expect(color == FramedScreenshotColor(red: 1, green: 0, blue: 0, alpha: 1))
        #expect(color.hexString == "#FF0000")
    }

    @Test func lightAndDarkColors() throws {
        #expect(FramedScreenshotColor.white.isLight)
        #expect(!FramedScreenshotColor.black.isLight)
        #expect(try FramedScreenshotColor(hex: "#FFEB3B").isLight)  // yellow
        #expect(try !FramedScreenshotColor(hex: "#1A237E").isLight)  // navy
        #expect(abs(FramedScreenshotColor.white.luminance - 1) < 0.0001)
    }

    // MARK: Style

    @Test func styleRoundTripsThroughJSON() throws {
        let style = FramedScreenshotStyle(
            background: try FramedScreenshotColor(hex: "#101010"),
            gradientEnd: try FramedScreenshotColor(hex: "#FF8800"),
            frameColor: .silver,
            camera: .dot,
            canvas: .googlePlayPhone,
            caption: "Track every expense",
            captionPosition: .bottom,
            captionColor: .white)
        let json = style.jsonString
        #expect(json.contains("\"background\":\"#101010\""))
        #expect(json.contains("\"canvas\":\"googlePlayPhone\""))
        #expect(FramedScreenshotStyle(jsonString: json) == style)
    }

    @Test func unreadableStyleGivesDefaults() {
        #expect(FramedScreenshotStyle(jsonString: "") == FramedScreenshotStyle())
        #expect(FramedScreenshotStyle(jsonString: "not json") == FramedScreenshotStyle())
    }

    @Test func missingOrBadKeysFallBackOneByOne() {
        let style = FramedScreenshotStyle(
            jsonString: ##"{"frameColor":"white","background":"#zzz","canvas":"tablet","caption":"Hi"}"##)
        #expect(style.frameColor == .white)
        #expect(style.caption == "Hi")
        #expect(style.background == FramedScreenshotStyle().background)
        #expect(style.canvas == .appStore69)
        #expect(style.gradientEnd == nil)
    }

    @Test func captionColorFollowsBackground() throws {
        #expect(FramedScreenshotStyle(background: .white).resolvedCaptionColor == .black)
        #expect(FramedScreenshotStyle(background: .black).resolvedCaptionColor == .white)
        // Black to white averages to mid grey (luminance about 0.22), which reads best with black text.
        #expect(FramedScreenshotStyle(background: .black, gradientEnd: .white).resolvedCaptionColor == .black)
        let red = try FramedScreenshotColor(hex: "#FF0000")
        #expect(FramedScreenshotStyle(background: .white, captionColor: red).resolvedCaptionColor == red)
    }

    @Test func blankCaptionCountsAsNone() {
        #expect(FramedScreenshotStyle(caption: "  \n ").trimmedCaption == nil)
        #expect(FramedScreenshotStyle(caption: " Hello ").trimmedCaption == "Hello")
    }

    // MARK: Layout

    @Test func canvasPresetSizes() {
        #expect(FramedScreenshotCanvas.appStore69.size?.width == 1320)
        #expect(FramedScreenshotCanvas.appStore69.size?.height == 2868)
        #expect(FramedScreenshotCanvas.appStore65.size?.width == 1284)
        #expect(FramedScreenshotCanvas.appStore65.size?.height == 2778)
        #expect(FramedScreenshotCanvas.googlePlayPhone.size?.width == 1080)
        #expect(FramedScreenshotCanvas.googlePlayPhone.size?.height == 1920)
        #expect(FramedScreenshotCanvas.fit.size == nil)
    }

    @Test func fitKeepsTheScreenshotAtFullSize() throws {
        let layout = try FramedScreenshotLayout.make(screenshotWidth: 1000, screenshotHeight: 2000, canvas: .fit)
        // Bezel 35 on each side: frame 1070 × 2070. Padding 8% of 1070 = 85.6, rounded to 86.
        #expect(layout.canvasWidth == 1070 + 172)
        #expect(layout.canvasHeight == 2070 + 172)
        #expect(close(layout.frameRect, FramedScreenshotRect(x: 86, y: 86, width: 1070, height: 2070)))
        #expect(close(layout.screenRect, FramedScreenshotRect(x: 121, y: 121, width: 1000, height: 2000)))
        #expect(abs(layout.screenCornerRadius - 90) < 0.0001)
        #expect(abs(layout.frameCornerRadius - 125) < 0.0001)
        #expect(close(layout.bezelRect, FramedScreenshotRect(x: 100, y: 100, width: 1042, height: 2042)))
        #expect(abs(layout.bezelCornerRadius - 111) < 0.0001)
        #expect(layout.captionRect == nil)
        #expect(layout.cameraRect == nil)
    }

    @Test func fitWithCaptionGrowsTheCanvas() throws {
        let top = try FramedScreenshotLayout.make(
            screenshotWidth: 1000, screenshotHeight: 2000, canvas: .fit, hasCaption: true, captionPosition: .top)
        // Caption box: 14% of 2070 = 289.8, rounded to 290.
        #expect(top.canvasHeight == 2070 + 172 + 290)
        #expect(close(top.captionRect, FramedScreenshotRect(x: 86, y: 86, width: 1070, height: 290)))
        #expect(abs(top.frameRect.y - (86 + 290)) < 0.0001)

        let bottom = try FramedScreenshotLayout.make(
            screenshotWidth: 1000, screenshotHeight: 2000, canvas: .fit, hasCaption: true, captionPosition: .bottom)
        #expect(abs(bottom.frameRect.y - 86) < 0.0001)
        #expect(close(bottom.captionRect, FramedScreenshotRect(x: 86, y: 86 + 2070, width: 1070, height: 290)))
    }

    @Test func presetScalesAndCentersTheFrame() throws {
        // An iPhone 16 Pro Max sized screenshot on the 6.9" canvas.
        let layout = try FramedScreenshotLayout.make(screenshotWidth: 1320, screenshotHeight: 2868, canvas: .appStore69)
        #expect(layout.canvasWidth == 1320)
        #expect(layout.canvasHeight == 2868)
        let frame = layout.frameRect
        // Everything fits inside the padding (8% of 1320 = 105.6).
        #expect(frame.x >= 105.6 - 0.001 && frame.maxX <= 1320 - 105.6 + 0.001)
        #expect(frame.y >= 105.6 - 0.001 && frame.maxY <= 2868 - 105.6 + 0.001)
        // Centered both ways.
        #expect(abs(frame.midX - 660) < 0.001)
        #expect(abs(frame.midY - 1434) < 0.001)
        // With the bezel added the frame is a little wider in shape than the canvas,
        // so width is the limit: the frame touches the left and right padding.
        #expect(abs(frame.x - 105.6) < 0.001)
        #expect(frame.y > 105.6)
        // The screen keeps the screenshot's shape.
        #expect(abs(layout.screenRect.width / layout.screenRect.height - 1320.0 / 2868.0) < 0.0001)
        // Same bezel on every side.
        let bezel = layout.screenRect.x - frame.x
        #expect(abs((layout.screenRect.y - frame.y) - bezel) < 0.001)
        #expect(abs((frame.maxX - layout.screenRect.maxX) - bezel) < 0.001)
        #expect(abs((frame.maxY - layout.screenRect.maxY) - bezel) < 0.001)
        #expect(abs(bezel - layout.screenRect.width * FramedScreenshotLayout.defaultBezelRatio) < 0.001)
    }

    @Test func wideScreenshotIsLimitedByWidth() throws {
        // A landscape picture on a portrait canvas.
        let layout = try FramedScreenshotLayout.make(screenshotWidth: 2000, screenshotHeight: 1000, canvas: .googlePlayPhone)
        let padding = 1080 * 0.08
        #expect(abs(layout.frameRect.x - padding) < 0.001)
        #expect(abs(layout.frameRect.maxX - (1080 - padding)) < 0.001)
        #expect(abs(layout.frameRect.midY - 960) < 0.001)
    }

    @Test func presetCaptionTakesSpaceFromTheFrame() throws {
        let plain = try FramedScreenshotLayout.make(screenshotWidth: 1080, screenshotHeight: 1920, canvas: .googlePlayPhone)
        let captioned = try FramedScreenshotLayout.make(
            screenshotWidth: 1080, screenshotHeight: 1920, canvas: .googlePlayPhone, hasCaption: true, captionPosition: .top)
        let padding = 1080 * 0.08
        let captionHeight = 1920 * 0.14
        #expect(close(captioned.captionRect, FramedScreenshotRect(
            x: padding, y: padding, width: 1080 - 2 * padding, height: captionHeight)))
        #expect(captioned.frameRect.height < plain.frameRect.height)
        #expect(captioned.frameRect.y >= padding + captionHeight - 0.001)
        #expect(captioned.frameRect.maxY <= 1920 - padding + 0.001)
        #expect(abs(captioned.captionFontSize - captionHeight * 0.3) < 0.001)

        let bottom = try FramedScreenshotLayout.make(
            screenshotWidth: 1080, screenshotHeight: 1920, canvas: .googlePlayPhone, hasCaption: true, captionPosition: .bottom)
        #expect(abs(bottom.captionRect!.maxY - (1920 - padding)) < 0.001)
        #expect(bottom.frameRect.maxY <= bottom.captionRect!.y + 0.001)
    }

    @Test func cornerRadiiGrowWithSize() throws {
        let small = try FramedScreenshotLayout.make(screenshotWidth: 500, screenshotHeight: 1000, canvas: .fit)
        let large = try FramedScreenshotLayout.make(screenshotWidth: 1000, screenshotHeight: 2000, canvas: .fit)
        #expect(abs(large.screenCornerRadius - 2 * small.screenCornerRadius) < 0.001)
        #expect(abs(large.frameCornerRadius - 2 * small.frameCornerRadius) < 0.001)
        #expect(large.frameCornerRadius > large.bezelCornerRadius)
        #expect(large.bezelCornerRadius > large.screenCornerRadius)
    }

    @Test func cameraShapesSitAtTheTopCenterOfTheScreen() throws {
        let pill = try FramedScreenshotLayout.make(screenshotWidth: 1000, screenshotHeight: 2000, canvas: .fit, camera: .pill)
        let rect = try #require(pill.cameraRect)
        #expect(abs(rect.midX - pill.screenRect.midX) < 0.001)
        #expect(abs(rect.width - 280) < 0.001)
        #expect(abs(rect.height - 80) < 0.001)
        #expect(abs(rect.y - (pill.screenRect.y + 30)) < 0.001)

        let dot = try FramedScreenshotLayout.make(screenshotWidth: 1000, screenshotHeight: 2000, canvas: .fit, camera: .dot)
        let dotRect = try #require(dot.cameraRect)
        #expect(dotRect.width == dotRect.height)
        #expect(abs(dotRect.midX - dot.screenRect.midX) < 0.001)
    }

    @Test func styleDrivesTheLayout() throws {
        let style = FramedScreenshotStyle(camera: .dot, canvas: .appStore65, caption: "Hello", captionPosition: .bottom)
        let layout = try FramedScreenshotLayout.make(screenshotWidth: 1284, screenshotHeight: 2778, style: style)
        #expect(layout.canvasWidth == 1284)
        #expect(layout.canvasHeight == 2778)
        #expect(layout.captionRect != nil)
        #expect(layout.cameraRect != nil)
        let noCaption = try FramedScreenshotLayout.make(
            screenshotWidth: 1284, screenshotHeight: 2778, style: FramedScreenshotStyle(caption: "   "))
        #expect(noCaption.captionRect == nil)
    }

    @Test func emptyPictureIsRejected() {
        #expect(throws: CommandError.invalidInput("The picture is empty, so there's nothing to frame.")) {
            try FramedScreenshotLayout.make(screenshotWidth: 0, screenshotHeight: 100, canvas: .fit)
        }
        #expect(throws: CommandError.self) {
            try FramedScreenshotLayout.make(screenshotWidth: 100, screenshotHeight: -5, canvas: .appStore69)
        }
        #expect(throws: CommandError.self) {
            try FramedScreenshotLayout.make(screenshotWidth: 100, screenshotHeight: 100, canvas: .fit, bezelRatio: 0.6)
        }
    }

    /// Rectangles match to within a ten-thousandth of a pixel (layout math uses Doubles).
    func close(_ a: FramedScreenshotRect?, _ b: FramedScreenshotRect) -> Bool {
        guard let a else { return false }
        return abs(a.x - b.x) < 0.0001 && abs(a.y - b.y) < 0.0001
            && abs(a.width - b.width) < 0.0001 && abs(a.height - b.height) < 0.0001
    }

    // MARK: Naming

    @Test func framedFileNames() {
        #expect(FramedScreenshotNaming.framedFileName(for: "SimDeck Pixel 8 2026-12-29 at 10.41.05.png")
            == "SimDeck Pixel 8 2026-12-29 at 10.41.05 framed.png")
        #expect(FramedScreenshotNaming.framedFileName(for: "photo.jpeg") == "photo framed.png")
        #expect(FramedScreenshotNaming.framedFileName(for: "no extension") == "no extension framed.png")
        #expect(FramedScreenshotNaming.framedFileName(for: ".png") == ".png framed.png")
    }
}
