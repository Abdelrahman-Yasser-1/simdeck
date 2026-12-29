#if os(macOS)
import AppKit
import SimDeckCore
import SwiftUI

/// Presses hardware buttons: Home, Back, Power, volume, rotate and more on Android emulators;
/// Home, Lock, App switcher, volume and rotate on iOS simulators, through the Simulator app's menus.
struct HardwareButtonsSection: View {
    @Environment(DeviceHub.self) private var hub

    /// Three columns everywhere: in a wide window, an adaptive grid made four or more and cut the labels short.
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 3)

    /// System Settings > Privacy & Security > Accessibility.
    private static let accessibilitySettings =
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")

    var body: some View {
        SectionCard(title: "Hardware buttons", systemImage: "button.horizontal.top.press") {
            if let device = hub.selectedDevice {
                VStack(alignment: .leading, spacing: 8) {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 6) {
                        ForEach(HardwareButtonsSupport.buttons(for: device.platform)) { button in
                            Button {
                                press(button)
                            } label: {
                                Label(button.displayName, systemImage: button.systemImage)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .simDeckButtonStyle()
                            .help(button.detail)
                        }
                    }
                    .controlSize(.small)
                    if device.platform == .ios {
                        iosNote
                    }
                }
                .disabled(hub.isBusy)
            } else {
                UnavailableNote("Pick a running simulator or emulator first.")
            }
        }
    }

    private var iosNote: some View {
        VStack(alignment: .leading, spacing: 4) {
            UnavailableNote("iOS has no command for these, so SimDeck clicks the Simulator app's menus for this "
                + "simulator's window, which must be open. The first time, macOS asks to let SimDeck control "
                + "System Events and to turn SimDeck on under Accessibility.")
            if let url = Self.accessibilitySettings {
                Button("Open Accessibility settings") { _ = NSWorkspace.shared.open(url) }
                    .controlSize(.small)
            }
        }
    }

    private func press(_ button: HardwareButton) {
        hub.perform("Pressing \(button.displayName)…") { device, controller in
            guard let buttons = controller as? any HardwareButtonsCapable else {
                throw CommandError.unsupported("This device's buttons can't be pressed from here.")
            }
            try await buttons.pressHardwareButton(button, on: device)
            return "Pressed \(button.displayName)."
        }
    }
}
#endif
