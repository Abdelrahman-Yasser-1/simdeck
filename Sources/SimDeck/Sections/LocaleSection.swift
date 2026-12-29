#if os(macOS)
import SimDeckCore
import SwiftUI

/// Relaunches the target app in another language and region, such as Arabic (Egypt) for RTL checks.
struct LocaleSection: View {
    @Environment(DeviceHub.self) private var hub
    // Read here too so the card updates as soon as the target app fields change.
    @AppStorage(SettingsKey.iosBundleID) private var iosBundleID = ""
    @AppStorage(SettingsKey.androidPackage) private var androidPackage = ""
    @AppStorage("appLocalePresetID") private var presetID = "ar-EG"
    @AppStorage("appLocaleCustomCode") private var customCode = ""

    private static let customTag = "custom"

    var body: some View {
        SectionCard(title: "Language and region", systemImage: "globe") {
            if let device = hub.selectedDevice {
                content(for: device)
            } else {
                UnavailableNote("Pick a running simulator or emulator first.")
            }
        }
    }

    @ViewBuilder
    private func content(for device: Device) -> some View {
        let appID = TargetApp(iosBundleID: iosBundleID, androidPackage: androidPackage).identifier(for: device.platform)
        let tooOld = device.platform == .android
            && (device.apiLevel ?? AppLocaleCommands.minimumAndroidAPI) < AppLocaleCommands.minimumAndroidAPI

        if tooOld {
            UnavailableNote("Changing one app's language needs Android 13 (API 33) or newer. "
                + "On this emulator, change the whole language in the Settings app.")
        } else {
            HStack(spacing: 6) {
                Picker("Language", selection: $presetID) {
                    ForEach(AppLocalePreset.all) { preset in
                        Text(preset.isRightToLeft ? "\(preset.name)  ·  RTL" : preset.name)
                            .tag(preset.id)
                    }
                    Divider()
                    Text("Other code…").tag(Self.customTag)
                }
                .pickerStyle(.menu)
                .labelsHidden()

                if chosenCode?.isRightToLeft == true {
                    LocaleRTLBadge()
                }
            }

            if presetID == Self.customTag {
                TextField("Code, such as ar-EG or zh-Hans-CN", text: $customCode)
                    .textFieldStyle(.roundedBorder)
                    .font(.callout)
                if !customCode.trimmingCharacters(in: .whitespaces).isEmpty, chosenCode == nil {
                    UnavailableNote("Use a language code, then an optional region, such as ar, ar-EG or es-419.")
                }
            }

            HStack(spacing: 8) {
                Button {
                    relaunch()
                } label: {
                    Label("Relaunch in this language", systemImage: "arrow.clockwise")
                }
                .disabled(chosenCode == nil)
                .help("Closes the app and opens it again in the picked language and region.")

                Button("Reset") {
                    reset()
                }
                .help("Closes the app and opens it again in the device's own language.")
            }
            .controlSize(.small)
            .disabled(hub.isBusy || appID == nil)

            if appID == nil {
                UnavailableNote(device.platform == .ios
                    ? "Enter the iOS bundle ID under Target app first."
                    : "Enter the Android package name under Target app first.")
            } else {
                UnavailableNote(platformNote(for: device.platform))
            }
        }
    }

    private func platformNote(for platform: DevicePlatform) -> String {
        switch platform {
        case .ios:
            return "Only this launch uses the language. Opening the app again from the Home Screen, "
                + "or Reset, brings back the simulator's language."
        case .android:
            return "Android keeps this language for the app, as in Settings › Apps › Language, until you press Reset. "
                + "The app needs translations for it to show."
        }
    }

    /// The picked preset, or the typed code when it's valid.
    private var chosenCode: AppLocaleCode? {
        if presetID == Self.customTag {
            return try? AppLocaleCode.parse(customCode)
        }
        return AppLocalePreset.all.first { $0.id == presetID }?.code
    }

    private var chosenName: String {
        if let preset = AppLocalePreset.all.first(where: { $0.id == presetID }) { return preset.name }
        return chosenCode?.languageTag ?? customCode
    }

    private func relaunch() {
        let target = hub.targetApp
        let codeText = presetID == Self.customTag ? customCode : presetID
        let name = chosenName
        let rtl = chosenCode?.isRightToLeft == true
        hub.perform("Relaunching in \(name)…") { device, controller in
            guard let capable = controller as? any AppLocaleCapable else {
                throw CommandError.unsupported("This device can't change an app's language.")
            }
            let app = try target.requireIdentifier(for: device.platform)
            try await capable.relaunch(app: app, language: codeText, region: nil, on: device)
            return rtl ? "Opened \(app) in \(name), right to left." : "Opened \(app) in \(name)."
        }
    }

    private func reset() {
        let target = hub.targetApp
        hub.perform("Resetting the app's language…") { device, controller in
            guard let capable = controller as? any AppLocaleCapable else {
                throw CommandError.unsupported("This device can't change an app's language.")
            }
            let app = try target.requireIdentifier(for: device.platform)
            try await capable.resetAppLocale(app: app, on: device)
            return "Opened \(app) in the device's own language."
        }
    }
}

/// A small "RTL" tag next to right-to-left languages.
struct LocaleRTLBadge: View {
    var body: some View {
        Text("RTL")
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .foregroundStyle(.orange)
            .background(Color.orange.opacity(0.15), in: Capsule())
            .help("Written right to left. Check that the layout mirrors.")
    }
}
#endif
