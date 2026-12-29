#if os(macOS)
import SimDeckCore
import SwiftUI

/// Fakes the battery level, charger and cell signal on Android emulators.
/// iOS simulators have no battery or radio to fake, so they get a note instead.
struct BatterySection: View {
    @Environment(DeviceHub.self) private var hub
    @State private var level: Double = 50

    var body: some View {
        SectionCard(title: "Battery and signal", systemImage: "battery.50") {
            switch hub.selectedDevice?.platform {
            case .android?:
                androidControls
            case .ios?:
                UnavailableNote(BatteryConsole.iosUnsupportedReason)
            case nil:
                UnavailableNote("Pick a running simulator or emulator first.")
            }
        }
    }

    private var androidControls: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                ForEach([BatteryPreset.lowBattery, .charging, .full]) { preset in
                    Button(preset.displayName) { apply(preset) }
                }
            }
            HStack {
                ForEach([BatteryPreset.noSignal, .normal]) { preset in
                    Button(preset.displayName) { apply(preset) }
                }
            }
            HStack {
                Text("Level")
                Slider(value: $level, in: 0...100, step: 1, onEditingChanged: { editing in
                    if !editing { setLevel() }
                })
                Text(String(Int(level.rounded())) + "%")
                    .monospacedDigit()
                    .frame(width: 36, alignment: .trailing)
            }
            HStack {
                Text("Charger")
                Button("Plug in") { setCharger(pluggedIn: true) }
                Button("Unplug") { setCharger(pluggedIn: false) }
            }
            HStack {
                Menu("Signal bars") {
                    ForEach(BatteryConsole.signalRange, id: \.self) { bars in
                        Button(String(bars) + " – " + BatteryConsole.signalName(bars)) { setSignal(bars) }
                    }
                }
                .fixedSize()
                Menu("Mobile network") {
                    ForEach(BatteryCellState.menuChoices) { state in
                        Button(state.displayName) { setCellState(state) }
                    }
                }
                .fixedSize()
            }
            UnavailableNote("No signal leaves Wi-Fi on. To cut the internet, use Go offline in Network speed.")
        }
        .controlSize(.small)
        .disabled(hub.isBusy)
    }

    private func battery(_ controller: any DeviceController) throws -> any BatteryCapable {
        guard let battery = controller as? any BatteryCapable else {
            throw CommandError.unsupported("This device's battery and signal can't be changed from here.")
        }
        return battery
    }

    private func apply(_ preset: BatteryPreset) {
        hub.perform("Setting \(preset.displayName)…") { device, controller in
            try await battery(controller).applyBatteryPreset(preset, on: device)
            return "Set: \(preset.displayName)."
        }
    }

    private func setLevel() {
        let percent = Int(level.rounded())
        hub.perform("Setting the battery to \(percent)%…") { device, controller in
            try await battery(controller).setBatteryLevel(percent, on: device)
            return "Battery set to \(percent)%."
        }
    }

    private func setCharger(pluggedIn: Bool) {
        hub.perform(pluggedIn ? "Plugging in the charger…" : "Unplugging the charger…") { device, controller in
            try await battery(controller).setBatteryCharger(pluggedIn: pluggedIn, on: device)
            return pluggedIn ? "Charger plugged in." : "Charger unplugged."
        }
    }

    private func setSignal(_ bars: Int) {
        hub.perform("Setting the signal…") { device, controller in
            try await battery(controller).setBatterySignal(profile: bars, on: device)
            return "Signal set to \(bars) of 4 (\(BatteryConsole.signalName(bars)))."
        }
    }

    private func setCellState(_ state: BatteryCellState) {
        hub.perform("Setting the mobile network…") { device, controller in
            try await battery(controller).setBatteryCellState(state, on: device)
            return "Mobile network: \(state.displayName)."
        }
    }
}
#endif
