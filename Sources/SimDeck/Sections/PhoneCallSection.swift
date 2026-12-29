#if os(macOS)
import SimDeckCore
import SwiftUI

/// Fakes phone calls on Android emulators, to test how an app handles audio focus
/// and interruptions. iOS simulators have no phone service, so they get a clear note.
struct PhoneCallSection: View {
    @Environment(DeviceHub.self) private var hub
    @AppStorage("phoneCallNumber") private var number = "5551234"
    @State private var calls: [PhoneCallEntry] = []
    @State private var listedDeviceID: String?

    var body: some View {
        SectionCard(title: "Phone call", systemImage: "phone.arrow.down.left") {
            switch hub.selectedDevice?.platform {
            case .android?:
                androidControls
            case .ios?:
                UnavailableNote(PhoneCallSupport.iosUnsupportedReason)
            case nil:
                UnavailableNote("Pick a running simulator or emulator first.")
            }
        }
    }

    private var androidControls: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("Caller number, such as 5551234", text: $number)
                .textFieldStyle(.roundedBorder)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Button("Call the emulator") { run(.call, label: "Calling the emulator…") }
                        .simDeckProminentButton()
                    Button("Hang up") { run(.cancel, label: "Hanging up…") }
                }
                HStack(spacing: 6) {
                    Button("Answer") { run(.accept, label: "Answering…") }
                    Button("Busy") { run(.busy, label: "Sending busy…") }
                }
            }
            .disabled(hub.isBusy || isBlank(number))
            callList
            UnavailableNote("Answer and Busy act as the other person. Busy only works on a call the emulator "
                + "is making. Useful for testing how your app pauses audio when a call comes in.")
        }
    }

    /// The calls from `gsm list`, shown after each action on this device.
    @ViewBuilder
    private var callList: some View {
        if let listed = listedDeviceID, listed == hub.selectedDevice?.id {
            if calls.isEmpty {
                Text("No calls right now.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(calls.enumerated()), id: \.offset) { _, call in
                        Label(call.summary,
                              systemImage: call.direction == .inbound ? "phone.arrow.down.left" : "phone.arrow.up.right")
                            .font(.caption)
                    }
                }
            }
        }
    }

    private func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func run(_ action: PhoneCallAction, label: String) {
        let caller = number
        hub.perform(label) { device, controller in
            guard let phone = controller as? any PhoneCallCapable else {
                throw CommandError.unsupported("This device can't get phone calls.")
            }
            let current = try await phone.phoneCall(action, number: caller, on: device)
            calls = current
            listedDeviceID = device.id
            let shown = caller.trimmingCharacters(in: .whitespacesAndNewlines)
            switch action {
            case .call: return "Calling the emulator from \(shown)"
            case .accept: return "Call with \(shown) answered"
            case .cancel: return "Call with \(shown) ended"
            case .busy: return "\(shown) is busy"
            case .hold: return "Call with \(shown) on hold"
            }
        }
    }
}
#endif
