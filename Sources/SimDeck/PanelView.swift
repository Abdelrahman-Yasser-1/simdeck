#if os(macOS)
import AppKit
import SimDeckCore
import SwiftUI

/// The menu bar window: device picker, target app, then one card per feature.
struct PanelView: View {
    @Environment(DeviceHub.self) private var hub

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            OnboardingView()
            DevicePicker()
            TargetAppFields()
            StatusLine()
            Divider()
            ScrollView {
                FeatureSections()
                    .padding(.bottom, 4)
            }
            .frame(maxHeight: 520)
            Divider()
            footer
        }
        .padding(12)
        .frame(width: 380)
        .onAppear { hub.startPolling() }
    }

    private var header: some View {
        HStack {
            Text("SimDeck").font(.title3.bold())
            Spacer()
            Button {
                Task { await hub.refresh() }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .help("Refresh the device list")
        }
    }

    private var footer: some View {
        HStack {
            SettingsLink {
                Label("Settings", systemImage: "gearshape")
            }
            .buttonStyle(.borderless)
            Spacer()
            Button("Quit") { NSApplication.shared.terminate(nil) }
                .buttonStyle(.borderless)
        }
        .font(.callout)
    }
}

/// Picks which simulator or emulator every action goes to.
struct DevicePicker: View {
    @Environment(DeviceHub.self) private var hub

    var body: some View {
        @Bindable var hub = hub
        VStack(alignment: .leading, spacing: 6) {
            if hub.devices.isEmpty {
                Text("No simulator or emulator is running. Boot one and it shows up here within a few seconds.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Picker("Device", selection: $hub.selectedDeviceID) {
                    ForEach(hub.devices) { device in
                        Text("\(device.name) · \(device.osVersion)")
                            .tag(Optional(device.id))
                    }
                }
                .pickerStyle(.menu)
            }
            ForEach(DevicePlatform.allCases, id: \.self) { platform in
                if let problem = hub.problems[platform] {
                    Label(problem, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

/// The app that deep links, permissions and app data act on.
struct TargetAppFields: View {
    @AppStorage(SettingsKey.iosBundleID) private var iosBundleID = ""
    @AppStorage(SettingsKey.androidPackage) private var androidPackage = ""

    var body: some View {
        DisclosureGroup("Target app") {
            VStack(alignment: .leading, spacing: 6) {
                TextField("iOS bundle ID, such as com.example.app", text: $iosBundleID)
                TextField("Android package, such as com.example.app", text: $androidPackage)
            }
            .textFieldStyle(.roundedBorder)
            .padding(.top, 4)
        }
        .font(.callout)
    }
}

/// The result of the last action, in plain words.
struct StatusLine: View {
    @Environment(DeviceHub.self) private var hub

    var body: some View {
        switch hub.status {
        case .working(let text):
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(text)
            }
            .font(.caption)
        case .success(let text):
            Label(text, systemImage: "checkmark.circle")
                .font(.caption)
                .foregroundStyle(.green)
                .fixedSize(horizontal: false, vertical: true)
        case .failure(let text):
            Label(text, systemImage: "xmark.octagon")
                .font(.caption)
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        case nil:
            EmptyView()
        }
    }
}
#endif
