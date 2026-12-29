import Foundation
import Testing
@testable import SimDeckCore

@Suite struct DesignToolsTests {
    // MARK: Formatting and opacity

    @Test func formatsPoints() {
        #expect(DesignFormat.points(12) == "12")
        #expect(DesignFormat.points(12.5) == "12.5")
        #expect(DesignFormat.points(12.04) == "12")
        #expect(DesignFormat.points(17.888) == "17.9")
        #expect(DesignFormat.points(-0.02) == "0")
        #expect(DesignFormat.points(-8) == "-8")
        #expect(DesignFormat.points(.nan) == "–")
        #expect(DesignFormat.points(.infinity) == "–")
    }

    @Test func clampsOpacity() {
        #expect(DesignOpacity.clamped(0.4) == 0.4)
        #expect(DesignOpacity.clamped(-1) == 0)
        #expect(DesignOpacity.clamped(3) == 1)
        #expect(DesignOpacity.clamped(.nan) == 1)
        #expect(DesignOpacity.clamped(.infinity) == 1)
        #expect(DesignOpacity.clamped(-.infinity) == 0)
        #expect(DesignOpacity.percentText(0.5) == "50%")
        #expect(DesignOpacity.percentText(0.333) == "33%")
        #expect(DesignOpacity.percentText(2) == "100%")
    }

    // MARK: Grid

    @Test func gridLinesIncludeBothEdgesAndMarkMajors() {
        let spec = DesignGridSpec(spacing: 8, majorEvery: 4)
        let lines = spec.lines(along: 40)
        #expect(lines.map(\.position) == [0, 8, 16, 24, 32, 40])
        #expect(lines.map(\.isMajor) == [true, false, false, false, true, false])
        #expect(spec.majorSpacing == 32)
    }

    @Test func gridLinesStopBeforeAPartialStep() {
        let lines = DesignGridSpec(spacing: 16, majorEvery: 2).lines(along: 50)
        #expect(lines.map(\.position) == [0, 16, 32, 48])
        #expect(lines.map(\.isMajor) == [true, false, true, false])
    }

    @Test func gridLinesForAWholeScreen() {
        let grid = DesignGridSpec(spacing: 4).lines(width: 402, height: 874)
        #expect(grid.vertical.count == 101) // 0...400
        #expect(grid.vertical.last?.position == 400)
        #expect(grid.horizontal.count == 219) // 0...872
        #expect(grid.horizontal.last?.position == 872)
    }

    @Test func gridKeepsSpacingAndMajorsSane() {
        #expect(DesignGridSpec(spacing: 0).spacing == DesignGridSpec.minimumSpacing)
        #expect(DesignGridSpec(spacing: -4).spacing == DesignGridSpec.minimumSpacing)
        #expect(DesignGridSpec(spacing: .nan).spacing == 8)
        #expect(DesignGridSpec(spacing: 8, majorEvery: 0).majorEvery == 1)
        #expect(DesignGridSpec().lines(along: -5).isEmpty)
        #expect(DesignGridSpec().lines(along: .infinity).isEmpty)
        #expect(DesignGridSpec().lines(along: 0).map(\.position) == [0])
        let huge = DesignGridSpec(spacing: 2).lines(along: 1_000_000)
        #expect(huge.count == DesignGridSpec.maximumLineCount + 1)
        #expect(DesignGridSpec.spacingChoices == [4, 8, 16])
    }

    @Test func gridColorsAreValid() {
        let names = Set(DesignGridColor.allCases.map(\.name))
        #expect(names.count == DesignGridColor.allCases.count)
        #expect(DesignGridColor.magenta.name == "Magenta")
        for color in DesignGridColor.allCases {
            for component in [color.red, color.green, color.blue] {
                #expect((0...1).contains(component))
            }
        }
        #expect(DesignGridColor(rawValue: "blue") == .blue)
    }

    @Test func screenPresetsHaveTitlesAndSizes() {
        #expect(!DesignScreenPreset.all.isEmpty)
        #expect(Set(DesignScreenPreset.all.map(\.id)).count == DesignScreenPreset.all.count)
        for preset in DesignScreenPreset.all {
            #expect(preset.size.width > 0 && preset.size.height > preset.size.width)
        }
        let pro = DesignScreenPreset.all.first { $0.name == "iPhone 16 Pro" }
        #expect(pro?.title == "iPhone 16 Pro · 402 × 874")
    }

    // MARK: Ruler

    @Test func rulerLabelsMajorTicksThatAreFarEnoughApart() {
        // 8 pt grid, majors every 32 pt: 32 >= 30, so every major gets a number (except 0).
        let ticks = DesignRuler.ticks(length: 100, spec: DesignGridSpec(spacing: 8, majorEvery: 4))
        #expect(ticks.count == 13) // 0...96
        #expect(ticks.compactMap(\.label) == ["32", "64", "96"])
        #expect(ticks[0].label == nil && ticks[0].isMajor)
        #expect(ticks[1].label == nil && !ticks[1].isMajor)
        #expect(ticks[4] == DesignRulerTick(position: 32, isMajor: true, label: "32"))
    }

    @Test func rulerSkipsMajorsWhenLabelsWouldCrowd() {
        // 4 pt grid, majors every 16 pt: labels every second major (32 pt).
        let ticks = DesignRuler.ticks(length: 100, spec: DesignGridSpec(spacing: 4, majorEvery: 4))
        #expect(ticks.compactMap(\.label) == ["32", "64", "96"])
        #expect(ticks.filter(\.isMajor).map(\.position) == [0, 16, 32, 48, 64, 80, 96])
    }

    @Test func rulerWithWideGapAndOddInputs() {
        let spec = DesignGridSpec(spacing: 16, majorEvery: 4) // majors every 64
        #expect(DesignRuler.ticks(length: 300, spec: spec, minimumLabelGap: 100).compactMap(\.label) == ["128", "256"])
        #expect(DesignRuler.ticks(length: 300, spec: spec, minimumLabelGap: 0).compactMap(\.label) == ["64", "128", "192", "256"])
        #expect(DesignRuler.ticks(length: 300, spec: spec, minimumLabelGap: .nan).compactMap(\.label) == ["64", "128", "192", "256"])
        #expect(DesignRuler.ticks(length: -1, spec: spec).isEmpty)
    }

    // MARK: Overlay

    @Test func overlayShowsExportsAtPointSize() {
        let source = DesignOverlaySource(pixelWidth: 1206, pixelHeight: 2622, isVector: false)
        #expect(DesignOverlayLayout.displaySize(source: source, scale: .x3) == DesignSize(width: 402, height: 874))
        #expect(DesignOverlayLayout.displaySize(source: source, scale: .x2) == DesignSize(width: 603, height: 1311))
        #expect(DesignOverlayLayout.displaySize(source: source, scale: .x1) == DesignSize(width: 1206, height: 2622))
        #expect(DesignOverlayLayout.displaySize(source: source, scale: .x3, zoom: 0.5) == DesignSize(width: 201, height: 437))
    }

    @Test func overlayTreatsPDFAsPoints() {
        let pdf = DesignOverlaySource(pixelWidth: 393, pixelHeight: 852, isVector: true)
        #expect(DesignOverlayLayout.displaySize(source: pdf, scale: .x3) == DesignSize(width: 393, height: 852))
        #expect(DesignOverlayLayout.displaySize(source: pdf, scale: .x2, zoom: 2) == DesignSize(width: 786, height: 1704))
    }

    @Test func overlayClampsZoomAndOddSizes() {
        let source = DesignOverlaySource(pixelWidth: 400, pixelHeight: 800, isVector: false)
        #expect(DesignOverlayLayout.displaySize(source: source, scale: .x1, zoom: 100) == DesignSize(width: 1600, height: 3200))
        #expect(DesignOverlayLayout.displaySize(source: source, scale: .x1, zoom: 0) == DesignSize(width: 100, height: 200))
        #expect(DesignOverlayLayout.displaySize(source: source, scale: .x1, zoom: .nan) == DesignSize(width: 400, height: 800))
        let tiny = DesignOverlaySource(pixelWidth: 1, pixelHeight: 1, isVector: false)
        #expect(DesignOverlayLayout.displaySize(source: tiny, scale: .x3) == DesignSize(width: 1, height: 1))
        #expect(DesignOverlaySource(pixelWidth: 0, pixelHeight: 10, isVector: false).isUsable == false)
        #expect(DesignOverlaySource(pixelWidth: .nan, pixelHeight: 10, isVector: false).isUsable == false)
        #expect(source.isUsable)
    }

    @Test func overlayGuessesTheExportScale() {
        #expect(DesignOverlayScale.suggested(forPixelWidth: 1179) == .x3) // 393 @3x
        #expect(DesignOverlayScale.suggested(forPixelWidth: 1080) == .x3) // 360 @3x
        #expect(DesignOverlayScale.suggested(forPixelWidth: 750) == .x2)  // 375 @2x
        #expect(DesignOverlayScale.suggested(forPixelWidth: 828) == .x2)  // 414 @2x
        #expect(DesignOverlayScale.suggested(forPixelWidth: 375) == .x1)
        #expect(DesignOverlayScale.suggested(forPixelWidth: 1440) == nil)
        #expect(DesignOverlayScale.suggested(forPixelWidth: 0) == nil)
        #expect(DesignOverlayScale.suggested(forPixelWidth: .nan) == nil)
        #expect(DesignOverlayScale.allCases.map(\.title) == ["@1x", "@2x", "@3x"])
        #expect(DesignOverlayScale(rawValue: 2) == .x2)
    }

    // MARK: Moving and resizing

    @Test func arrowKeysNudge() {
        #expect(DesignNudgeDirection(macKeyCode: 123) == .left)
        #expect(DesignNudgeDirection(macKeyCode: 124) == .right)
        #expect(DesignNudgeDirection(macKeyCode: 125) == .down)
        #expect(DesignNudgeDirection(macKeyCode: 126) == .up)
        #expect(DesignNudgeDirection(macKeyCode: 0) == nil)
        #expect(DesignNudge.step(large: false) == 1)
        #expect(DesignNudge.step(large: true) == 10)
        #expect(DesignNudgeDirection.up.delta(step: 1) == DesignPoint(x: 0, y: 1))
        #expect(DesignNudgeDirection.down.delta(step: 10) == DesignPoint(x: 0, y: -10))
        #expect(DesignNudgeDirection.left.delta(step: 1) == DesignPoint(x: -1, y: 0))
        #expect(DesignNudgeDirection.right.delta(step: 10) == DesignPoint(x: 10, y: 0))
    }

    @Test func resizingKeepsTheTopLeftCorner() {
        let frame = DesignRect(x: 100, y: 200, width: 400, height: 800) // top at 1000
        let grown = DesignResize.keepingTopLeft(frame, size: DesignSize(width: 402, height: 874))
        #expect(grown == DesignRect(x: 100, y: 126, width: 402, height: 874))
        #expect(grown.maxY == frame.maxY)
    }

    @Test func draggingTheCornerResizes() {
        let start = DesignRect(x: 100, y: 200, width: 400, height: 800)
        let minimum = DesignSize(width: 80, height: 80)
        // Drag right 20 and down 30 (screen y goes down by 30).
        let bigger = DesignResize.draggingBottomRight(start, dx: 20, dy: -30, minimum: minimum)
        #expect(bigger == DesignRect(x: 100, y: 170, width: 420, height: 830))
        // Drag far up-left: stops at the minimum, top-left still fixed.
        let smallest = DesignResize.draggingBottomRight(start, dx: -1000, dy: 1000, minimum: minimum)
        #expect(smallest == DesignRect(x: 100, y: 920, width: 80, height: 80))
        #expect(DesignResize.draggingBottomRight(start, dx: .nan, dy: .nan, minimum: minimum) == start)
    }

    @Test func findsTheResizeGrip() {
        let size = DesignSize(width: 200, height: 100)
        #expect(DesignResize.isOnResizeGrip(DesignPoint(x: 195, y: 95), in: size))
        #expect(DesignResize.isOnResizeGrip(DesignPoint(x: 184, y: 84), in: size))
        #expect(!DesignResize.isOnResizeGrip(DesignPoint(x: 180, y: 95), in: size))
        #expect(!DesignResize.isOnResizeGrip(DesignPoint(x: 10, y: 10), in: size))
        #expect(!DesignResize.isOnResizeGrip(DesignPoint(x: 201, y: 95), in: size))
    }

    // MARK: Measuring

    @Test func measuresDistance() {
        #expect(DesignMeasure.distance(a: DesignPoint(x: 0, y: 0), b: DesignPoint(x: 3, y: 4)) == 5)
        #expect(DesignMeasure.distance(a: DesignPoint(x: 10, y: 10), b: DesignPoint(x: 10, y: 10)) == 0)
        #expect(DesignMeasure.distance(a: DesignPoint(x: 5, y: 1), b: DesignPoint(x: -3, y: 7)) == 10)
    }

    @Test func readoutInPlainWords() {
        #expect(DesignMeasure.readout(pointer: DesignPoint(x: 120, y: 48)) == "x 120, y 48")
        #expect(DesignMeasure.readout(pointer: DesignPoint(x: 120.25, y: 48)) == "x 120.3, y 48")
        let fromMark = DesignMeasure.readout(pointer: DesignPoint(x: 120, y: 48), mark: DesignPoint(x: 104, y: 40))
        #expect(fromMark == "x 120, y 48 · from mark 16 right, 8 down (17.9 pt)")
        let backwards = DesignMeasure.readout(pointer: DesignPoint(x: 0, y: 0), mark: DesignPoint(x: 3, y: 4))
        #expect(backwards == "x 0, y 0 · from mark 3 left, 4 up (5 pt)")
    }

    @Test func placesTheReadoutLabelInsideTheWindow() {
        let container = DesignSize(width: 400, height: 800)
        let label = DesignSize(width: 100, height: 20)
        #expect(DesignMeasure.labelOrigin(pointer: DesignPoint(x: 10, y: 10), labelSize: label, in: container) == DesignPoint(x: 22, y: 22))
        // Near the bottom-right corner the label flips to the other side.
        #expect(DesignMeasure.labelOrigin(pointer: DesignPoint(x: 390, y: 790), labelSize: label, in: container) == DesignPoint(x: 278, y: 758))
        // A label wider than the window sticks to the left edge.
        #expect(DesignMeasure.labelOrigin(pointer: DesignPoint(x: 10, y: 10), labelSize: DesignSize(width: 500, height: 20), in: container) == DesignPoint(x: 0, y: 22))
    }
}
