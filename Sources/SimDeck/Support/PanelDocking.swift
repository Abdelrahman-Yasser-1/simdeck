#if os(macOS)
import AppKit
import QuartzCore
import SimDeckCore
import SwiftUI

/// Only move a panel when its external device window can be identified.
/// A single device can follow one window even if macOS hides its title.
struct PanelDocking: ViewModifier {
    let device: Device
    let ambiguous: Bool
    let soleDevice: Bool
    let keepOnTop: Bool
    @AppStorage("deviceWindow.gap") private var gap = 18.0
    @Binding var placement: PanelPlacement
    @Binding var status: String
    @State private var window = PanelWindowReference()

    init(device: Device,
         ambiguous: Bool,
         soleDevice: Bool,
         keepOnTop: Bool,
         placement: Binding<PanelPlacement>,
         status: Binding<String>) {
        self.keepOnTop = keepOnTop
        self.device = device
        self.ambiguous = ambiguous
        self.soleDevice = soleDevice
        _placement = placement
        _status = status
    }

    func body(content: Content) -> some View {
        content
            .background(PanelWindowReader(reference: window))
            .task(id: OrderKey(device: device, ambiguous: ambiguous, soleDevice: soleDevice, pinned: keepOnTop, placement: placement, gap: gap)) {
                guard !keepOnTop, !ambiguous else { return }
                await followWindowOrder()
            }
            .task(id: TrackingKey(device: device, ambiguous: ambiguous, soleDevice: soleDevice, placement: placement, gap: gap)) {
                status = ""
                guard placement != .free else { return }
                guard !ambiguous else {
                    status = "Multiple devices share this name. Position the panel manually."
                    return
                }
                await trackWindow()
            }
    }

    private struct OrderKey: Equatable {
        let device: Device
        let ambiguous: Bool
        let soleDevice: Bool
        let pinned: Bool
        let placement: PanelPlacement
        let gap: Double
    }

    // A window display link can pause when completely covered. Keep order
    // independent of display ticks so bringing the device forward recovers it.
    @MainActor private func followWindowOrder() async {
        while !Task.isCancelled {
            if let panel = window.value, panel.level == .normal,
               !panel.isKeyWindow, !panel.isMiniaturized, panel.isVisible, panel.isOnActiveSpace,
               !panel.styleMask.contains(.fullScreen), panel.attachedSheet == nil,
               let number = UInt32(exactly: panel.windowNumber),
               let primary = NSScreen.screens.first,
               let snapshot = PanelFrameSource.snapshot(for: device, soleDevice: soleDevice, primary: primary),
               let target = snapshot.target,
               let anchor = PanelOrder.anchor(panel: number, device: target.windowID, stack: snapshot.stack),
               let display = screen(for: target.frame) {
                // The display link may be paused while covered. Apply the matched
                // frame before ordering, in the same main-thread turn.
                let steps = PanelOrder.steps(anchor: anchor, placement: placement, target: target.frame,
                                             size: panel.frame.size, screen: display.visibleFrame,
                                             layout: &window.layout, gap: gap)
                for step in steps {
                    switch step {
                    case .move(let origin):
                        if panel.frame.origin != origin { panel.setFrameOrigin(origin) }
                    case .order(let id):
                        panel.order(.below, relativeTo: Int(id))
                    }
                }
            }
            do { try await Task.sleep(for: .milliseconds(180)) }
            catch { return }
        }
    }

    private struct TrackingKey: Equatable {
        let device: Device
        let ambiguous: Bool
        let soleDevice: Bool
        let placement: PanelPlacement
        let gap: Double
    }

    @MainActor private func trackWindow() async {
        while window.value == nil {
            do { try await Task.sleep(for: .milliseconds(50)) }
            catch { return }
        }
        guard let panel = window.value else { return }
        let ticks = PanelTicks()
        let link = panel.displayLink(target: ticks, selector: #selector(PanelTicks.tick(_:)))
        link.add(to: .main, forMode: .common)
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(ticks, selector: #selector(PanelTicks.spaceChanged(_:)),
                           name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        defer {
            center.removeObserver(ticks)
            link.invalidate()
        }

        var motion = PanelMotionGate()
        var cadence = PanelCadence()
        var source = PanelFrameSource()
        for await time in ticks.frames {
            guard !Task.isCancelled else { return }
            let active = panel.isOnActiveSpace && panel.isVisible && !panel.isMiniaturized
            if ticks.changedSpace || !active {
                ticks.changedSpace = false
                motion.suspend()
                cadence = PanelCadence()
                source = PanelFrameSource()
            }
            guard active, !panel.inLiveResize, !panel.styleMask.contains(.fullScreen) else { continue }
            let dragging = NSEvent.pressedMouseButtons & 1 != 0
            guard cadence.shouldSample(at: time, pressed: dragging) else { continue }

            let frame = source.frame(for: device, soleDevice: soleDevice, at: time)
            cadence.record(frame, at: time)
            guard let target = frame,
                  let screen = screen(for: target) else {
                motion.suspend()
                if status.isEmpty {
                    status = "No unique device window visible. Move the panel manually or check Screen Recording access."
                }
                continue
            }
            if !status.isEmpty { status = "" }
            guard motion.accept(target, at: time, dragging: dragging) else { continue }
            let origin = window.layout.origin(for: placement, target: target, panel: panel.frame.size,
                                       screen: screen.visibleFrame, gap: gap)
            if panel.frame.origin != origin {
                panel.setFrameOrigin(origin)
            }
        }
    }

    @MainActor private func screen(for target: CGRect) -> NSScreen? {
        NSScreen.screens.filter { $0.frame.intersects(target) }.max {
            area($0.frame.intersection(target)) < area($1.frame.intersection(target))
        }
    }

    private func area(_ rect: CGRect) -> CGFloat {
        rect.isNull ? 0 : rect.width * rect.height
    }

}

/// Drop stale ticks if AppKit is busy. Replaying them would add visible lag.
private final class PanelTicks: NSObject {
    private let stream = AsyncStream<TimeInterval>.makeStream(bufferingPolicy: .bufferingNewest(1))
    var frames: AsyncStream<TimeInterval> { stream.stream }

    var changedSpace = false

    @objc func spaceChanged(_ notification: Notification) {
        changedSpace = true
    }

    @objc func tick(_ link: CADisplayLink) {
        stream.continuation.yield(link.timestamp)
    }
}

@MainActor struct PanelFrameSource {
    private var tracked: CGWindowID?
    private var refreshAt: TimeInterval = 0

    mutating func frame(for device: Device, soleDevice: Bool, at time: TimeInterval) -> CGRect? {
        guard let primary = NSScreen.screens.first else { return nil }
        // Only query the matched window between full identity checks.
        if let tracked, time < refreshAt,
           let rows = CGWindowListCopyWindowInfo(.optionIncludingWindow, tracked) as? [[String: Any]],
           let entry = rows.first, entry[kCGWindowIsOnscreen as String] as? Bool == true,
           let frame = Self.rect(entry, primary: primary) {
            return frame
        }
        let target = Self.snapshot(for: device, soleDevice: soleDevice, primary: primary)?.target
        tracked = target?.windowID
        refreshAt = time + 0.5
        return target?.frame
    }

    static func snapshot(for device: Device, soleDevice: Bool, primary: NSScreen)
        -> (target: PanelTarget?, stack: [CGWindowID])? {
        guard let candidates = windows(primary: primary) else { return nil }
        return (PanelTarget.match(device, in: candidates, soleDevice: soleDevice),
                candidates.compactMap(\.windowID))
    }

    static func focusedDevice(in devices: [Device]) -> Device? {
        guard let primary = NSScreen.screens.first,
              let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              let windows = windows(primary: primary, pidFilter: app.processIdentifier),
              let front = windows.first(where: { $0.frame.width >= 120 && $0.frame.height >= 120 }) else { return nil }
        return focusedDevice(in: devices, front: front)
    }

    static func focusedDevice(in devices: [Device], front: PanelTarget) -> Device? {
        guard let id = front.windowID else { return nil }
        let matches = devices.filter { device in
            let sole = devices.filter { $0.platform == device.platform }.count == 1
            return PanelTarget.match(device, in: [front], soleDevice: sole)?.windowID == id
        }
        return matches.count == 1 ? matches.first : nil
    }

    private static func windows(primary: NSScreen, pidFilter: pid_t? = nil) -> [PanelTarget]? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]] else { return nil }
        // Use the bundle ID as well so localized Device Hub names work.
        let hubPIDs = Set(NSRunningApplication.runningApplications(
            withBundleIdentifier: "com.apple.dt.Devices"
        ).map(\.processIdentifier))
        let candidates = list.compactMap { entry -> PanelTarget? in
            guard entry[kCGWindowLayer as String] as? Int == 0,
                  let pid = entry[kCGWindowOwnerPID as String] as? pid_t,
                  pidFilter == nil || pidFilter == pid,
                  let frame = Self.rect(entry, primary: primary) else { return nil }
            let owner = hubPIDs.contains(pid) ? "Device Hub" : (entry[kCGWindowOwnerName as String] as? String ?? "")
            let title = entry[kCGWindowName as String] as? String ?? ""
            return PanelTarget(owner: owner, title: title, frame: frame,
                               windowID: entry[kCGWindowNumber as String] as? UInt32)
        }
        return candidates
    }

    private static func rect(_ entry: [String: Any], primary: NSScreen) -> CGRect? {
        guard let bounds = entry[kCGWindowBounds as String] as? NSDictionary,
              var frame = CGRect(dictionaryRepresentation: bounds as CFDictionary),
              !frame.isEmpty else { return nil }
        frame.origin.y = primary.frame.maxY - frame.maxY
        return frame
    }
}

/// Quartz returns front-to-back order. Zero is a special AppKit ordering
/// command and must never be used as a relative device window number.
enum PanelOrder {
    enum Step: Equatable {
        case move(CGPoint)
        case order(UInt32)
    }

    static func steps(anchor: UInt32, placement: PanelPlacement, target: CGRect,
                      size: CGSize, screen: CGRect, layout: inout PanelLayout, gap: CGFloat = 8) -> [Step] {
        guard placement != .free else { return [.order(anchor)] }
        let position = layout.origin(for: placement, target: target, panel: size, screen: screen, gap: gap)
        return [.move(position), .order(anchor)]
    }

    static func anchor(panel: UInt32, device: UInt32?, stack: [UInt32]) -> UInt32? {
        guard let device, device != 0, device != panel,
              let targetIndex = stack.firstIndex(of: device),
              let panelIndex = stack.firstIndex(of: panel),
              panelIndex != targetIndex + 1 else { return nil }
        return device
    }
}

private final class PanelWindowReference {
    var layout = PanelLayout()
    weak var value: NSWindow?
}

private struct PanelWindowReader: NSViewRepresentable {
    let reference: PanelWindowReference
    func makeNSView(context: Context) -> Reader {
        let view = Reader()
        view.reference = reference
        return view
    }
    func updateNSView(_ view: Reader, context: Context) {}

    final class Reader: NSView {
        weak var reference: PanelWindowReference?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            reference?.value = window
        }
    }
}
#endif
