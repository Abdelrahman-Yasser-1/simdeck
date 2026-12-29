#if os(macOS)
import SimDeckCore
import SwiftUI

/// Simulates an incoming SMS on Android emulators. iOS simulators can't receive one,
/// so they get a clear note and a way to put a one-time code on the simulator's clipboard.
struct SMSSection: View {
    @Environment(DeviceHub.self) private var hub
    @AppStorage("smsSenderNumber") private var senderNumber = "5551234"
    @State private var message = ""
    @State private var clipboardText = ""

    var body: some View {
        SectionCard(title: "Incoming SMS", systemImage: "message") {
            switch hub.selectedDevice?.platform {
            case .android?:
                androidControls
            case .ios?:
                iosControls
            case nil:
                UnavailableNote("Pick a running simulator or emulator first.")
            }
        }
    }

    private var androidControls: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("Sender number, such as 5551234", text: $senderNumber)
                .textFieldStyle(.roundedBorder)
            TextField("Message, such as Your code is 123456", text: $message, axis: .vertical)
                .lineLimit(1...4)
                .textFieldStyle(.roundedBorder)
            Button("Send SMS") { sendSMS() }
                .simDeckProminentButton()
                .disabled(hub.isBusy || isBlank(message) || isBlank(senderNumber))
            UnavailableNote("It arrives in the emulator's Messages app. Line breaks are sent as spaces.")
        }
    }

    private var iosControls: some View {
        VStack(alignment: .leading, spacing: 6) {
            UnavailableNote(SMSMessage.iosUnsupportedReason
                + " One-time code autofill from Messages can't be tested on the simulator either.")
            TextField("One-time code or other text", text: $clipboardText)
                .textFieldStyle(.roundedBorder)
                .onSubmit { copyToClipboard() }
            Button("Copy to simulator clipboard") { copyToClipboard() }
                .disabled(hub.isBusy || isBlank(clipboardText))
            UnavailableNote("Then paste it into your app: touch and hold the field and choose Paste.")
        }
    }

    private func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func sendSMS() {
        let number = senderNumber
        let text = message
        hub.perform("Sending SMS…") { device, controller in
            guard let sms = controller as? any SMSCapable else {
                throw CommandError.unsupported("This device can't receive an SMS.")
            }
            try await sms.sendIncomingSMS(from: number, text: text, on: device)
            return "SMS sent from \(number.trimmingCharacters(in: .whitespacesAndNewlines))"
        }
    }

    private func copyToClipboard() {
        let text = clipboardText
        guard !isBlank(text), !hub.isBusy else { return }
        hub.perform("Copying to the simulator clipboard…") { device, controller in
            guard let clipboard = controller as? any ClipboardCapable else {
                throw CommandError.unsupported("This device's clipboard can't be set from here.")
            }
            try await clipboard.copyToDeviceClipboard(text, on: device)
            return "Copied. Paste it in the simulator."
        }
    }
}
#endif
