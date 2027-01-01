#if os(macOS)
import Foundation
import SimDeckCore
import Testing
@testable import SimDeck

@Suite struct PanelTests {
    let screen = CGRect(x: 0, y: 40, width: 1600, height: 960)
    let size = CGSize(width: 400, height: 500)

    @Test func spacesSwipeDoesNotMoveThePanelThroughIntermediatePositions() {
        var gate = PanelMotionGate()
        func allow(_ dx: CGFloat, _ time: TimeInterval, drag: Bool = false) -> Bool {
            gate.accept(screen.offsetBy(dx: dx, dy: 0), at: time, dragging: drag)
        }
        #expect(allow(0, 0))
        #expect(!allow(100, 0.1))
        #expect(!allow(500, 0.2))
        gate.suspend()
        #expect(!allow(-900, 1))
        #expect(!allow(-500, 1.05))
        #expect(!allow(-100, 1.12))
        #expect(!allow(0, 1.16))
        #expect(allow(0, 1.3))
        #expect(allow(1, 1.31, drag: true))
        #expect(allow(10, 1.32, drag: true))
    }

    @Test func cancelledSwipeAndProgrammaticMovesSettleWithoutLosingDragTracking() {
        var gate = PanelMotionGate()
        func allow(_ x: CGFloat, _ t: TimeInterval) -> Bool {
            gate.accept(screen.offsetBy(dx: x, dy: 0), at: t, dragging: false)
        }
        #expect(allow(0, 0))
        #expect(!allow(200, 0.1))
        #expect(!allow(0, 0.18))
        #expect(allow(0, 0.32))
        #expect(!allow(300, 0.5))
        #expect(allow(300, 0.64))
        gate.suspend()
        #expect(!allow(300, 3))
        gate.suspend()
        #expect(!allow(300, 4))
        #expect(allow(300, 4.15))
    }

    @Test func trackingSamplesEveryMovingFrameAndBacksOffWhenStill() {
        var cadence = PanelCadence()
        func sample(at time: TimeInterval, pressed: Bool) -> Bool {
            cadence.shouldSample(at: time, pressed: pressed)
        }
        #expect(sample(at: 0, pressed: false))
        cadence.record(screen, at: 0)
        #expect(!sample(at: 0.01, pressed: false))
        #expect(sample(at: 0.02, pressed: true))
        cadence.record(screen.offsetBy(dx: 1, dy: 0), at: 0.02)
        #expect(sample(at: 0.028, pressed: true))
        #expect(sample(at: 0.036, pressed: false))
        cadence.record(screen, at: 0.04)
        #expect(sample(at: 0.048, pressed: false))
        cadence.record(screen, at: 0.3)
        #expect(!sample(at: 0.31, pressed: false))
        #expect(sample(at: 0.43, pressed: false))
        cadence.record(nil, at: 0.43)
        #expect(!sample(at: 0.9, pressed: false))
        #expect(sample(at: 1.44, pressed: false))
    }

    @Test func followsRoomierSideWithoutJitter() {
        var target = CGRect(x: 100, y: 200, width: 400, height: 700)
        var layout = PanelLayout()
        func origin() -> CGPoint {
            layout.origin(for: .automatic, target: target, panel: size, screen: screen)
        }
        #expect(origin() == CGPoint(x: 508, y: 400))
        target.origin.x = 610
        #expect(origin().x == 1018)
        target.origin.x = 630
        #expect(origin().x == 222)
        target.origin.x = 600
        #expect(origin().x == 192)
    }

    @Test func pinnedAndFallbackPlacementOnSecondDisplay() {
        let display = screen.offsetBy(dx: -1600, dy: -200)
        var layout = PanelLayout()
        let target = CGRect(x: -1150, y: 400, width: 700, height: 300)
        #expect(layout.origin(for: .bottom, target: target, panel: size, screen: display)
                == CGPoint(x: -1000, y: -108))
        #expect(layout.origin(for: .left, target: target, panel: size, screen: display).x == -1558)
        #expect(layout.origin(for: .right, target: target, panel: size, screen: display).x == -442)
        let wide = target.insetBy(dx: -100, dy: 0)
        #expect(layout.origin(for: .automatic, target: wide, panel: size, screen: display).y == -108)
        let restored = layout.origin(for: .bottom, target: target, panel: size, screen: screen)
        #expect(screen.contains(CGRect(origin: restored, size: size)))
    }

    @Test func deviceHubMatchesOnlyTheRequestedDevice() {
        let phone = Device(id: "a", name: "iPhone 13 mini", osVersion: "iOS 26.3", platform: .ios)
        let hub = PanelTarget(owner: "Device Hub", title: phone.name, frame: screen)
        let other = PanelTarget(owner: "Device Hub", title: "iPhone 13", frame: .zero)
        let settings = PanelTarget(owner: "Device Hub", title: "Settings", frame: screen)
        #expect(PanelTarget.find(phone, in: [other, settings, hub]) == screen)
        #expect(PanelTarget.find(phone, in: [settings, other], soleDevice: true) == nil)
        #expect(PanelTarget.find(phone, in: [hub, hub]) == nil)
        let hidden = PanelTarget(owner: "DeviceHub", title: "", frame: screen)
        #expect(PanelTarget.find(phone, in: [hidden], soleDevice: true) == screen)
    }

    @Test func hiddenTitlesRequireOneDeviceAndOneCandidate() {
        let phone = Device(id: "a", name: "iPhone 16", osVersion: "iOS 18", platform: .ios)
        let hidden = PanelTarget(owner: "Simulator", title: "", frame: screen)
        let unrelated = PanelTarget(owner: "Finder", title: "", frame: screen)
        let small = PanelTarget(owner: "Simulator", title: "", frame: CGRect(x: 0, y: 0, width: 80, height: 60))
        #expect(PanelTarget.find(phone, in: [hidden, unrelated, small], soleDevice: true) == screen)
        #expect(PanelTarget.find(phone, in: [hidden], soleDevice: false) == nil)
        #expect(PanelTarget.find(phone, in: [hidden, hidden], soleDevice: true) == nil)
        #expect(PanelTarget.find(phone, in: [unrelated, small], soleDevice: true) == nil)
        let wrong = PanelTarget(owner: "Simulator", title: "iPhone 16 Pro", frame: screen)
        #expect(PanelTarget.find(phone, in: [wrong], soleDevice: true) == nil)
        let versioned = PanelTarget(owner: "Simulator", title: "iPhone 16 — iOS 18", frame: screen)
        #expect(PanelTarget.find(phone, in: [versioned]) == screen)
    }

    @Test func windowMatchingRequiresOneUnambiguousTarget() {
        let phone = Device(id: "a", name: "iPhone 16", osVersion: "iOS 18", platform: .ios)
        let match = PanelTarget(owner: "Simulator", title: "iPhone 16", frame: screen)
        let other = PanelTarget(owner: "Simulator", title: "iPhone 16 Pro", frame: .zero)
        #expect(PanelTarget.find(phone, in: [other, match]) == screen)
        #expect(PanelTarget.find(phone, in: [match, match]) == nil)
        #expect(PanelTarget.find(phone, in: [other]) == nil)
        let pixel = Device(id: "emulator-5554", name: "Pixel", osVersion: "Android 15", platform: .android)
        let emulator = PanelTarget(owner: "qemu-system-aarch64", title: "Android Emulator - Pixel:5554", frame: screen)
        #expect(PanelTarget.find(pixel, in: [emulator]) == screen)
        #expect(PanelTarget.find(phone, in: [emulator]) == nil)
    }
}
#endif
