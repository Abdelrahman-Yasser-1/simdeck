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
    @AppStorage private var placement: PanelPlacement
    @State private var window = PanelWindowReference()
    @State private var status = ""

    init(device: Device, ambiguous: Bool, soleDevice: Bool) {
        self.device = device
        self.ambiguous = ambiguous
        self.soleDevice = soleDevice
        _placement = AppStorage(wrappedValue: .automatic, "deviceWindow.placement.\(device.id)")
    }

    func body(content: Content) -> some View {
        content
            .background(PanelWindowReader(reference: window))
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Picker("Position", selection: $placement) {
                            ForEach(PanelPlacement.allCases, id: \.self) { option in
                                Text(option.rawValue).tag(option)
                            }
                        }
                        if !status.isEmpty {
                            Divider()
                            Text(status)
                            if !ambiguous && !CGPreflightScreenCaptureAccess() {
                                Button("Request Screen Recording Access…") {
                                    CGRequestScreenCaptureAccess()
                                }
                            }
                        }
                    } label: {
                        Label("Panel Position", systemImage: "rectangle.split.2x1")
                    }
                    .help(status.isEmpty ? "Panel Position" : status)
                }
            }
            .task(id: TrackingKey(device: device, ambiguous: ambiguous, soleDevice: soleDevice, placement: placement)) {
                status = ""
                guard placement != .free else { return }
                guard !ambiguous else {
                    status = "Multiple devices share this name. Position the panel manually."
                    return
                }
                await trackWindow()
            }
    }

    private struct TrackingKey: Equatable {
        let device: Device
        let ambiguous: Bool
        let soleDevice: Bool
        let placement: PanelPlacement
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
        var layout = PanelLayout()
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
                  let screen = NSScreen.screens.max(by: {
                      area($0.frame.intersection(target)) < area($1.frame.intersection(target))
                  }), screen.frame.intersects(target) else {
                motion.suspend()
                if status.isEmpty {
                    status = "No unique device window visible. Move the panel manually or check Screen Recording access."
                }
                continue
            }
            if !status.isEmpty { status = "" }
            guard motion.accept(target, at: time, dragging: dragging) else { continue }
            let origin = layout.origin(for: placement, target: target, panel: panel.frame.size,
                                       screen: screen.visibleFrame)
            if panel.frame.origin != origin {
                panel.setFrameOrigin(origin)
            }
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

@MainActor private struct PanelFrameSource {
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
        tracked = nil
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]] else { return nil }
        // Use the bundle ID as well so localized Device Hub names work.
        let hubPIDs = Set(NSRunningApplication.runningApplications(
            withBundleIdentifier: "com.apple.dt.Devices"
        ).map(\.processIdentifier))
        let candidates = list.compactMap { entry -> PanelTarget? in
            guard entry[kCGWindowLayer as String] as? Int == 0,
                  let pid = entry[kCGWindowOwnerPID as String] as? pid_t,
                  let frame = Self.rect(entry, primary: primary) else { return nil }
            let owner = hubPIDs.contains(pid) ? "Device Hub" : (entry[kCGWindowOwnerName as String] as? String ?? "")
            let title = entry[kCGWindowName as String] as? String ?? ""
            return PanelTarget(owner: owner, title: title, frame: frame,
                               windowID: entry[kCGWindowNumber as String] as? UInt32)
        }
        let target = PanelTarget.match(device, in: candidates, soleDevice: soleDevice)
        tracked = target?.windowID
        refreshAt = time + 0.5
        return target?.frame
    }

    private static func rect(_ entry: [String: Any], primary: NSScreen) -> CGRect? {
        guard let bounds = entry[kCGWindowBounds as String] as? NSDictionary,
              var frame = CGRect(dictionaryRepresentation: bounds as CFDictionary),
              !frame.isEmpty else { return nil }
        frame.origin.y = primary.frame.maxY - frame.maxY
        return frame
    }
}

private final class PanelWindowReference {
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
