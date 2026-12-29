#if os(macOS)
import SimDeckCore
import SwiftUI

/// A first-run welcome at the top of the panel: checks that the tools SimDeck
/// needs are installed and a device is running, with a plain fix for each.
/// It stays until the user dismisses it.
struct OnboardingView: View {
    @Environment(DeviceHub.self) private var hub
    @AppStorage("onboardingDone") private var onboardingDone = false

    var body: some View {
        if !onboardingDone {
            card
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Welcome to SimDeck", systemImage: "hand.wave")
                .font(.headline)
            UnavailableNote("You need Xcode for iOS simulators, Android Studio for emulators, or both.")

            OnboardingCheck(
                title: "Xcode tools for iOS",
                isOK: iosToolsOK,
                fix: "Install Xcode from the App Store, then open it once.")
            OnboardingCheck(
                title: "adb for Android",
                isOK: androidToolsOK,
                fix: "Install Android Studio, then in SDK Manager › SDK Tools, tick Android SDK Platform-Tools.")
            OnboardingCheck(
                title: "A running device",
                isOK: !hub.devices.isEmpty,
                fix: "Boot a simulator from Xcode › Open Developer Tool › Simulator, or an emulator from Android Studio's Device Manager.")

            HStack(spacing: 12) {
                SettingsLink {
                    Text("Tools somewhere else? Open Settings")
                }
                .buttonStyle(.link)
                Spacer()
                Button("Check again") {
                    Task { await hub.refresh() }
                }
                .buttonStyle(.borderless)
                Button("Done") {
                    onboardingDone = true
                }
            }
            .font(.callout)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.accentColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
    }

    private var iosToolsOK: Bool {
        hub.xcrunURL != nil && hub.problems[.ios] == nil
    }

    private var androidToolsOK: Bool {
        hub.adbURL != nil && hub.problems[.android] == nil
    }
}

/// One line of the welcome: a tick when it's fine, otherwise what to do.
private struct OnboardingCheck: View {
    let title: String
    let isOK: Bool
    let fix: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: isOK ? "checkmark.circle.fill" : "exclamationmark.circle")
                .foregroundStyle(isOK ? Color.green : Color.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.callout)
                if !isOK {
                    Text(fix)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
#endif
