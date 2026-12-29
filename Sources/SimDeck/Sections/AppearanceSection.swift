#if os(macOS)
import SimDeckCore
import SwiftUI

/// Switches the picked device between light and dark mode.
struct AppearanceSection: View {
    @Environment(DeviceHub.self) private var hub
    /// The look the device reported, or nil when it's unknown or automatic.
    @State private var current: Appearance?

    var body: some View {
        SectionCard(title: "Appearance", systemImage: "circle.lefthalf.filled") {
            if let device = hub.selectedDevice, let reason = Appearance.unavailableReason(on: device) {
                UnavailableNote(reason)
            } else {
                Picker("Appearance", selection: selection) {
                    ForEach(Appearance.allCases, id: \.self) { mode in
                        Text(mode.displayName).tag(Optional(mode))
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .disabled(hub.selectedDevice == nil || hub.isBusy)
            }
        }
        .task(id: hub.selectedDeviceID) {
            await readCurrent()
        }
    }

    /// Picking a segment applies it to the device; the segment shows what the device reported.
    private var selection: Binding<Appearance?> {
        Binding(
            get: { current },
            set: { newValue in
                if let newValue { apply(newValue) }
            })
    }

    private func apply(_ mode: Appearance) {
        let hub = self.hub
        let current = $current
        hub.perform("Switching to \(mode.displayName.lowercased()) mode…") { device, controller in
            guard let c = controller as? any AppearanceCapable else {
                throw CommandError.unsupported("This device can't switch dark mode.")
            }
            try await c.setAppearance(mode, on: device)
            if hub.selectedDeviceID == device.id { current.wrappedValue = mode }
            return "\(mode.displayName) mode is on."
        }
    }

    /// Asks the device which look it uses now, quietly; a failure just leaves nothing picked.
    @MainActor
    private func readCurrent() async {
        current = nil
        guard let device = hub.selectedDevice,
              Appearance.unavailableReason(on: device) == nil,
              let c = hub.controller(for: device.platform) as? any AppearanceCapable
        else { return }
        let reported = try? await c.currentAppearance(on: device)
        if hub.selectedDeviceID == device.id {
            current = reported
        }
    }
}
#endif
