#if os(macOS)
import Testing
import Foundation
@testable import SimDeck

@Suite struct PanelOrderTests {
    @Test func positionsBeforeRevealAndLeavesFreePanelsAlone() {
        let simulator = CGRect(x: 50, y: 100, width: 350, height: 700)
        let visible = CGRect(x: 0, y: 0, width: 1600, height: 1000)
        let size = CGSize(width: 380, height: 620)
        var layout = PanelLayout()
        func reveal(_ mode: PanelPlacement) -> [PanelOrder.Step] {
            PanelOrder.steps(anchor: 10, placement: mode, target: simulator,
                             size: size, screen: visible, layout: &layout)
        }
        #expect(reveal(.automatic) == [.move(CGPoint(x: 408, y: 180)), .order(10)])
        #expect(reveal(.free) == [.order(10)])
    }

    @Test func targetEditorOnlyAppearsForAppCommands() {
        #expect(FeatureGroup.allCases.filter { $0.needsApp } == [.app])
    }

    // Quartz lists windows front to back. Device 10, panel 20, other app 30.
    @Test func followsDeviceInBothDirections() {
        #expect(PanelOrder.anchor(panel: 20, device: 10, stack: [10, 30, 20]) == 10)
        #expect(PanelOrder.anchor(panel: 20, device: 10, stack: [20, 30, 10]) == 10)
        #expect(PanelOrder.anchor(panel: 20, device: 10, stack: [30, 10, 20]) == nil)
        #expect(PanelOrder.anchor(panel: 20, device: 10, stack: [10, 20, 30]) == nil)
    }

    @Test func ignoresMissingAndInvalidWindows() {
        #expect(PanelOrder.anchor(panel: 20, device: nil, stack: [30, 20]) == nil)
        #expect(PanelOrder.anchor(panel: 20, device: 10, stack: [30, 20]) == nil)
        #expect(PanelOrder.anchor(panel: 20, device: 10, stack: [10, 30]) == nil)
        #expect(PanelOrder.anchor(panel: 20, device: 0, stack: [0, 30, 20]) == nil)
        #expect(PanelOrder.anchor(panel: 20, device: 20, stack: [20, 30]) == nil)
    }

    @Test func multiplePanelsConvergeWithoutRepeatedReordering() {
        var stack: [UInt32] = [11, 10, 30, 21, 20]
        for (panel, device): (UInt32, UInt32) in [(20, 10), (21, 11)] {
            let anchor = PanelOrder.anchor(panel: panel, device: device, stack: stack)
            #expect(anchor == device)
            stack.removeAll { $0 == panel }
            if let index = stack.firstIndex(of: device) { stack.insert(panel, at: index + 1) }
        }
        #expect(stack == [11, 21, 10, 20, 30])
        #expect(PanelOrder.anchor(panel: 20, device: 10, stack: stack) == nil)
        #expect(PanelOrder.anchor(panel: 21, device: 11, stack: stack) == nil)
    }
}
#endif
