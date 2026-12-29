#if os(macOS)
import SimDeckCore
import SwiftUI

/// Switches text size, bold text and contrast on the picked device, with one-click presets.
@MainActor
struct AccessibilitySection: View {
    @Environment(DeviceHub.self) private var hub
    /// What the device last reported. Unknown parts are nil.
    @State private var current = AccessibilityState()

    var body: some View {
        SectionCard(title: "Accessibility", systemImage: "accessibility") {
            if let device = hub.selectedDevice {
                controls(for: device)
            } else {
                UnavailableNote("Pick a running simulator or emulator to change its text size and contrast.")
            }
        }
        .task(id: hub.selectedDeviceID) {
            await readCurrent()
        }
    }

    @ViewBuilder
    private func controls(for device: Device) -> some View {
        HStack(spacing: 6) {
            ForEach(AccessibilityPreset.allCases, id: \.self) { preset in
                Button(preset.title) { run(preset) }
                    .disabled(hub.isBusy || !canRun(preset, on: device))
            }
        }
        .controlSize(.small)

        Picker("Text size", selection: textSizeSelection) {
            if current.textSize == nil {
                Text("Unknown").tag(Optional<AccessibilityTextSize>.none)
            }
            ForEach(AccessibilityTextSize.options(for: device)) { size in
                Text(size.title).tag(Optional(size))
            }
        }
        .pickerStyle(.menu)
        .disabled(hub.isBusy)

        settingToggle(.boldText, on: device)
        settingToggle(.increasedContrast, on: device)
    }

    @ViewBuilder
    private func settingToggle(_ setting: AccessibilitySetting, on device: Device) -> some View {
        let reason = setting.unavailableReason(on: device)
        Toggle(setting.title(for: device.platform), isOn: toggleBinding(for: setting))
            .toggleStyle(.switch)
            .controlSize(.small)
            .disabled(reason != nil || hub.isBusy)
        if let reason {
            UnavailableNote(reason)
        }
    }

    /// "Bold + contrast" still helps where only contrast works; it's greyed only when neither does.
    private func canRun(_ preset: AccessibilityPreset, on device: Device) -> Bool {
        switch preset {
        case .largestText, .reset: return true
        case .boldAndContrast: return AccessibilitySetting.increasedContrast.unavailableReason(on: device) == nil
        }
    }

    // MARK: Bindings

    /// Picking a size applies it; the menu shows what the device reported.
    private var textSizeSelection: Binding<AccessibilityTextSize?> {
        Binding(
            get: { current.textSize },
            set: { newValue in
                if let newValue { apply(textSize: newValue) }
            })
    }

    private func toggleBinding(for setting: AccessibilitySetting) -> Binding<Bool> {
        Binding(
            get: {
                switch setting {
                case .boldText: return current.boldText ?? false
                case .increasedContrast: return current.increasedContrast ?? false
                case .textSize: return false
                }
            },
            set: { newValue in apply(setting, enabled: newValue) })
    }

    // MARK: Actions

    private func run(_ preset: AccessibilityPreset) {
        let hub = self.hub
        let current = $current
        hub.perform("\(preset.title)…") { device, controller in
            let c = try Self.capable(controller)
            let message = try await c.applyAccessibilityPreset(preset, on: device)
            await Self.refresh(current, from: c, device: device, hub: hub)
            return message
        }
    }

    private func apply(textSize: AccessibilityTextSize) {
        let hub = self.hub
        let current = $current
        hub.perform("Changing text size…") { device, controller in
            let c = try Self.capable(controller)
            try await c.setTextSize(textSize, on: device)
            await Self.refresh(current, from: c, device: device, hub: hub)
            return "Text size is now \(textSize.title)."
        }
    }

    private func apply(_ setting: AccessibilitySetting, enabled: Bool) {
        let hub = self.hub
        let current = $current
        let label = setting.title(for: hub.selectedDevice?.platform ?? .ios).lowercased()
        hub.perform("Changing \(label)…") { device, controller in
            let c = try Self.capable(controller)
            switch setting {
            case .boldText: try await c.setBoldText(enabled, on: device)
            case .increasedContrast: try await c.setIncreasedContrast(enabled, on: device)
            case .textSize: return nil
            }
            await Self.refresh(current, from: c, device: device, hub: hub)
            return "\(setting.title(for: device.platform)) is \(enabled ? "on" : "off")."
        }
    }

    private static func capable(_ controller: any DeviceController) throws -> any AccessibilityCapable {
        guard let c = controller as? any AccessibilityCapable else {
            throw CommandError.unsupported("This device can't change accessibility settings.")
        }
        return c
    }

    /// Reads the device again after a change, so the card matches it.
    @MainActor
    private static func refresh(
        _ current: Binding<AccessibilityState>,
        from c: any AccessibilityCapable,
        device: Device,
        hub: DeviceHub
    ) async {
        let state = (try? await c.currentAccessibility(on: device)) ?? AccessibilityState()
        if hub.selectedDeviceID == device.id {
            current.wrappedValue = state
        }
    }

    /// Asks the device what it uses now, quietly; a failure just leaves things unknown.
    @MainActor
    private func readCurrent() async {
        current = AccessibilityState()
        guard let device = hub.selectedDevice,
              let c = hub.controller(for: device.platform) as? any AccessibilityCapable
        else { return }
        await Self.refresh($current, from: c, device: device, hub: hub)
    }
}
#endif
