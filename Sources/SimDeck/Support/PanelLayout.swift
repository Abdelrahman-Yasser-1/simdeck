#if os(macOS)
import Foundation
import SimDeckCore

/// Keep probing slow while idle. A press wakes tracking immediately, and
/// observed motion keeps it awake through release and window animations.
struct PanelCadence {
    private var previous: CGRect?
    private var pressed = false
    private var nextProbe = -TimeInterval.infinity
    private var activeUntil = -TimeInterval.infinity

    mutating func shouldSample(at time: TimeInterval, pressed: Bool) -> Bool {
        if pressed != self.pressed {
            self.pressed = pressed
            activeUntil = time + 0.15
        }
        return time < activeUntil || time >= nextProbe
    }

    mutating func record(_ frame: CGRect?, at time: TimeInterval) {
        if frame == nil {
            activeUntil = time
        } else if let previous, previous != frame {
            activeUntil = time + 0.15
        }
        previous = frame
        nextProbe = time + (frame == nil ? 1 : 0.125)
    }
}

/// During a Spaces gesture Quartz can report translated window bounds even
/// before AppKit announces the Space change. Never feed those into edge selection.
struct PanelMotionGate {
    private var sample: CGRect?
    private var stableAfter = -TimeInterval.infinity

    mutating func suspend() {
        sample = nil
        stableAfter = .infinity
    }

    mutating func accept(_ frame: CGRect, at time: TimeInterval, dragging: Bool) -> Bool {
        if dragging {
            stableAfter = time
        } else if sample != frame, sample != nil || stableAfter == .infinity {
            stableAfter = time + 0.1
        }
        sample = frame
        return time >= stableAfter
    }
}

enum PanelPlacement: String, CaseIterable {
    case automatic = "Automatic"
    case left = "Left"
    case right = "Right"
    case bottom = "Below"
    case free = "Free Floating"
}

/// All geometry is in AppKit screen points. Keep the last side per panel.
struct PanelLayout {
    private var lastSide: PanelPlacement?

    mutating func origin(for placement: PanelPlacement, target: CGRect,
                         panel: CGSize, screen: CGRect) -> CGPoint {
        let gap: CGFloat = 8
        let left = target.minX - screen.minX - gap
        let right = screen.maxX - target.maxX - gap
        let below = target.minY - screen.minY - gap
        var edge = placement
        if placement == .automatic {
            if max(left, right) < panel.width && below >= panel.height {
                edge = .bottom
            } else if abs(left - right) <= 24, min(left, right) >= panel.width, let lastSide {
                edge = lastSide
            } else {
                edge = left > right ? .left : .right
                lastSide = edge
            }
        }
        let x = switch edge {
        case .left: target.minX - gap - panel.width
        case .bottom: target.midX - panel.width / 2
        default: target.maxX + gap
        }
        let y = (edge == .bottom ? target.minY - gap : target.maxY) - panel.height
        return CGPoint(x: max(screen.minX, min(x, screen.maxX - panel.width)),
                       y: min(screen.maxY - panel.height, max(screen.minY, y)))
    }
}

struct PanelTarget {
    let owner: String
    let title: String
    let frame: CGRect
    var windowID: UInt32? = nil

    static func find(_ device: Device, in windows: [PanelTarget], soleDevice: Bool = false) -> CGRect? {
        match(device, in: windows, soleDevice: soleDevice)?.frame
    }

    static func match(_ device: Device, in windows: [PanelTarget], soleDevice: Bool) -> PanelTarget? {
        let candidates = windows.filter { window in
            switch device.platform {
            case .ios:
                // Xcode 27 hosts simulator windows in Device Hub. Quartz can
                // report the executable name instead of the display name.
                return ["Simulator", "Device Hub", "DeviceHub"].contains(window.owner)
            case .android:
                return window.owner.hasPrefix("qemu-system-") ||
                    window.owner == "Emulator" || window.owner == "emulator"
            }
        }
        // Window titles can be redacted. Never guess among multiple devices or windows.
        if soleDevice {
            let visible = candidates.filter { $0.frame.width >= 120 && $0.frame.height >= 120 }
            if visible.count == 1, let only = visible.first, only.title.isEmpty {
                return only
            }
        }
        let matches = candidates.filter { window in
            switch device.platform {
            case .ios:
                return !device.name.isEmpty &&
                    [device.name, "\(device.name) — \(device.osVersion)", "\(device.name) – \(device.osVersion)",
                     "\(device.name) - \(device.osVersion)"].contains(window.title)
            case .android:
                guard device.id.hasPrefix("emulator-"),
                      let port = UInt16(device.id.dropFirst("emulator-".count)) else { return false }
                return window.title.hasSuffix(":\(port)")
            }
        }
        return matches.count == 1 ? matches.first : nil
    }
}
#endif
