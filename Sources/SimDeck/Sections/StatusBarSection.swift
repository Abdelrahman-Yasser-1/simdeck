#if os(macOS)
import SimDeckCore
import SwiftUI

/// Puts the clean store-screenshot status bar on the picked device, or takes it off.
struct StatusBarSection: View {
    @Environment(DeviceHub.self) private var hub

    var body: some View {
        SectionCard(title: "Status bar", systemImage: "battery.100") {
            HStack(spacing: 8) {
                Button("Clean (9:41)", action: clean)
                    .simDeckProminentButton()
                    .help("Shows 9:41, full signal and a full battery, ready for store screenshots")
                Button("Reset", action: reset)
                    .help("Puts the real status bar back")
            }
            .disabled(hub.isBusy || hub.selectedDevice == nil)
            UnavailableNote("Shows 9:41 with full signal and a full battery for store screenshots.")
        }
    }

    private func clean() {
        hub.perform("Cleaning the status bar…") { device, controller in
            guard let capable = controller as? any StatusBarCapable else {
                throw CommandError.unsupported("This device can't change its status bar.")
            }
            try await capable.applyCleanStatusBar(on: device)
            return "Status bar now shows 9:41 with full bars."
        }
    }

    private func reset() {
        hub.perform("Resetting the status bar…") { device, controller in
            guard let capable = controller as? any StatusBarCapable else {
                throw CommandError.unsupported("This device can't change its status bar.")
            }
            try await capable.resetStatusBar(on: device)
            return "The real status bar is back."
        }
    }
}
#endif
