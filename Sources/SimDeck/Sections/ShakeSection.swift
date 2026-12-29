#if os(macOS)
import SimDeckCore
import SwiftUI

/// Shakes the simulator or emulator, for "shake to undo", "shake to report a bug" and
/// React Native's dev menu. Android also gets a Menu key button for React Native apps
/// that don't listen to the motion sensor.
struct ShakeSection: View {
    @Environment(DeviceHub.self) private var hub

    var body: some View {
        SectionCard(title: "Shake", systemImage: "iphone.radiowaves.left.and.right") {
            switch hub.selectedDevice?.platform {
            case .ios?:
                VStack(alignment: .leading, spacing: 6) {
                    shakeButton
                    UnavailableNote(ShakeSupport.iosNote)
                }
            case .android?:
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        shakeButton
                        Button("Open dev menu") { openDevMenu() }
                            .disabled(hub.isBusy)
                            .help("Presses the Menu key, which opens React Native's dev menu in a debug build")
                    }
                    UnavailableNote(ShakeSupport.androidNote)
                }
            case nil:
                UnavailableNote("Pick a running simulator or emulator first.")
            }
        }
    }

    private var shakeButton: some View {
        Button {
            shake()
        } label: {
            Label("Shake", systemImage: "iphone.radiowaves.left.and.right")
        }
        .simDeckProminentButton()
        .disabled(hub.isBusy)
        .help("Shake the device, as if it were shaken in your hand")
    }

    private func shake() {
        hub.perform("Shaking…") { device, controller in
            guard let shaker = controller as? any ShakeCapable else {
                throw CommandError.unsupported("This device can't be shaken.")
            }
            return try await shaker.shake(device)
        }
    }

    private func openDevMenu() {
        hub.perform("Opening the dev menu…") { device, controller in
            guard let shaker = controller as? any ShakeCapable else {
                throw CommandError.unsupported("This device can't open a dev menu.")
            }
            return try await shaker.openDevMenu(device)
        }
    }
}
#endif
