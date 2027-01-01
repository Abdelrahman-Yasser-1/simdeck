#if os(macOS)
import SimDeckCore
import AppKit
import SwiftUI

/// A first-run welcome at the top of the panel: checks that the tools SimDeck
/// needs are installed and a device is running, with a plain fix for each.
/// It stays until the user dismisses it. The main window also shows it, without the
/// Done button, whenever no device is running.
struct OnboardingView: View {
    @Environment(DeviceHub.self) private var hub
    @AppStorage("onboardingDone") private var onboardingDone = false
    /// Show the checks even after Done, as help for when no device is running.
    var alwaysShown = false

    init(alwaysShown: Bool = false) {
        self.alwaysShown = alwaysShown
    }

    var body: some View {
        if alwaysShown || !onboardingDone {
            card
        }
    }

    private var title: String {
        alwaysShown ? (hub.devices.isEmpty ? "Start a simulator or emulator" : "Developer tools") : "Welcome to SimDeck"
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                SimDeckIconTile(systemImage: "hand.wave.fill", color: .orange, size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .accessibilityAddTraits(.isHeader)
                    UnavailableNote("You need Xcode for iOS simulators, Android Studio for emulators, or both.")
                }
            }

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

            HStack(spacing: 8) {
                SettingsLink {
                    Text("Tools elsewhere? Settings")
                }
                .buttonStyle(.link)
                .help("Tools somewhere else? Set their paths in Settings")
                Spacer(minLength: 4)
                Button("Check again") {
                    Task { await hub.refresh() }
                }
                .simDeckButtonStyle()
                if !alwaysShown {
                    Button("Done") {
                        onboardingDone = true
                    }
                    .simDeckProminentButton()
                }
            }
            .font(.callout)
            .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .simDeckCard(tint: Color.accentColor.opacity(0.10))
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
            Image(systemName: isOK ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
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

struct SetupAssistant: View {
    @Environment(DeviceHub.self) private var hub
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openWindow) private var openWindow
    @AppStorage("onboardingDone") private var done = false
    @State private var step = 0
    private var pick = FeatureGroupPick()

    var body: some View {
        VStack(spacing: 20) {
            SimDeckAppGlyph(size: 60)
            Text(["Welcome to SimDeck","Choose your device","Your first capture"][step])
                .font(.largeTitle.bold())
            if step == 0 {
                OnboardingView(alwaysShown: true)
            } else if step == 1 {
                DevicePicker()
                Button("Refresh devices") { Task { await hub.refresh() } }
            } else if let id = hub.selectedDeviceID {
                ScreenshotSection()
                StatusLine()
                Button("Open device panel") {
                    finish()
                    SimDeckWindows.showDevice(id, using: openWindow)
                }
            } else {
                Text("Start a device to take your first screenshot.")
            }
            HStack {
                Button("Skip setup", action: finish).buttonStyle(.plain)
                Spacer()
                if step > 0 { Button("Back") { step -= 1 } }
                Button(step == 2 ? "Open workspace" : "Continue") {
                    if step < 2 { step += 1 }
                    else { pick.value = .captures; hub.historyPage = nil; finish() }
                }.keyboardShortcut(.defaultAction).simDeckProminentButton()
                    .disabled(step == 1 && hub.selectedDevice == nil)
            }
        }.padding(28).frame(width: 490)
    }

    private func finish() { done = true; dismiss() }
}
#endif
