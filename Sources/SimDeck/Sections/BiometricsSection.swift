#if os(macOS)
import SimDeckCore
import SwiftUI

/// Fakes Face ID and Touch ID on iOS simulators, and the fingerprint sensor on Android emulators.
struct BiometricsSection: View {
    @Environment(DeviceHub.self) private var hub
    /// The iOS sensor the user picked, by simulator. Missing means "guess from the model".
    @State private var pickedKinds: [String: BiometricKind] = [:]
    @AppStorage("biometricsFinger") private var finger = 1

    var body: some View {
        SectionCard(title: "Fingerprint and Face ID", systemImage: "touchid") {
            switch hub.selectedDevice {
            case let device? where device.platform == .ios:
                iosControls(device)
            case let device? where device.platform == .android:
                androidControls(device)
            default:
                UnavailableNote("Pick a running simulator or emulator first.")
            }
        }
    }

    // MARK: iOS

    private func kind(for device: Device) -> BiometricKind {
        pickedKinds[device.id] ?? BiometricKind.guess(forDeviceName: device.name)
    }

    private func kindBinding(for device: Device) -> Binding<BiometricKind> {
        Binding(
            get: { kind(for: device) },
            set: { pickedKinds[device.id] = $0 })
    }

    private func iosControls(_ device: Device) -> some View {
        let current = kind(for: device)
        let thing = current == .faceID ? "face" : "finger"
        return VStack(alignment: .leading, spacing: 8) {
            Picker("Sensor", selection: kindBinding(for: device)) {
                ForEach(BiometricKind.allCases) { item in
                    Text(item.displayName).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            HStack(spacing: 6) {
                Button("Matching \(thing)") { sendMatch(true, kind: current) }
                    .simDeckProminentButton()
                Button("Wrong \(thing)") { sendMatch(false, kind: current) }
                    .simDeckButtonStyle()
            }
            HStack(spacing: 6) {
                Text("Enrolled")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Turn on") { setEnrollment(true, kind: current) }
                    .simDeckButtonStyle()
                Button("Turn off") { setEnrollment(false, kind: current) }
                    .simDeckButtonStyle()
            }
            .controlSize(.small)
            UnavailableNote("Turn enrollment on first, then send a face or finger while your app asks for "
                + "\(current.displayName). SimDeck picked \(current.displayName) from the model; change it above "
                + "if that's wrong.")
        }
        .disabled(hub.isBusy)
    }

    private func sendMatch(_ matching: Bool, kind: BiometricKind) {
        let thing = kind == .faceID ? "face" : "finger"
        hub.perform(matching ? "Sending a matching \(thing)…" : "Sending a wrong \(thing)…") { device, controller in
            try await biometrics(controller).sendBiometricMatch(matching, kind: kind, on: device)
            return matching ? "Sent a matching \(thing) (\(kind.displayName))."
                : "Sent a wrong \(thing) (\(kind.displayName))."
        }
    }

    private func setEnrollment(_ enrolled: Bool, kind: BiometricKind) {
        hub.perform(enrolled ? "Turning on \(kind.displayName)…" : "Turning off \(kind.displayName)…") { device, controller in
            try await biometrics(controller).setBiometricEnrollment(enrolled, on: device)
            return enrolled ? "\(kind.displayName) is enrolled." : "\(kind.displayName) is no longer enrolled."
        }
    }

    // MARK: Android

    private var fingerBinding: Binding<Int> {
        Binding(
            get: { min(max(finger, BiometricsSupport.fingerRange.lowerBound), BiometricsSupport.fingerRange.upperBound) },
            set: { finger = $0 })
    }

    /// Another finger number than the enrolled one, for "Wrong finger".
    private var otherFinger: Int {
        fingerBinding.wrappedValue == BiometricsSupport.fingerRange.upperBound ? 1 : fingerBinding.wrappedValue + 1
    }

    private func androidControls(_ device: Device) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Picker("Finger", selection: fingerBinding) {
                    ForEach(Array(BiometricsSupport.fingerRange), id: \.self) { number in
                        Text("Finger \(number)").tag(number)
                    }
                }
                .labelsHidden()
                .fixedSize()
                Button("Touch sensor") { touch(fingerBinding.wrappedValue, wrong: false) }
                    .simDeckProminentButton()
                Button("Wrong finger") { touch(otherFinger, wrong: true) }
                    .simDeckButtonStyle()
                    .help("Touches with finger \(otherFinger), which isn't the one picked.")
            }
            UnavailableNote(BiometricsSupport.androidEnrollHowTo)
        }
        .disabled(hub.isBusy)
    }

    private func touch(_ number: Int, wrong: Bool) {
        hub.perform("Touching the sensor with finger \(number)…") { device, controller in
            try await biometrics(controller).touchFingerprint(finger: number, on: device)
            return wrong ? "Touched with finger \(number) (a wrong finger)." : "Touched with finger \(number)."
        }
    }

    private func biometrics(_ controller: any DeviceController) throws -> any BiometricsCapable {
        guard let biometrics = controller as? any BiometricsCapable else {
            throw CommandError.unsupported("This device's fingerprint and Face ID can't be faked from here.")
        }
        return biometrics
    }
}
#endif
