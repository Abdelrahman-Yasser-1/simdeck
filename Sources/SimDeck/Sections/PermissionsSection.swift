#if os(macOS)
import SimDeckCore
import SwiftUI

/// Grants, revokes or resets one privacy permission for the target app.
struct PermissionsSection: View {
    @Environment(DeviceHub.self) private var hub
    // Read here too so the card updates as soon as the target app fields change.
    @AppStorage(SettingsKey.iosBundleID) private var iosBundleID = ""
    @AppStorage(SettingsKey.androidPackage) private var androidPackage = ""
    @State private var pickedKind: PermissionKind = .location

    var body: some View {
        SectionCard(title: "Permissions", systemImage: "hand.raised") {
            if let device = hub.selectedDevice {
                content(for: device)
            } else {
                UnavailableNote("Pick a running simulator or emulator first.")
            }
        }
    }

    @ViewBuilder
    private func content(for device: Device) -> some View {
        let supported = PermissionKind.allCases.filter { PermissionsMapping.support(for: $0, on: device).isSupported }
        let appID = TargetApp(iosBundleID: iosBundleID, androidPackage: androidPackage).identifier(for: device.platform)
        if let current = supported.contains(pickedKind) ? Optional(pickedKind) : supported.first {
            Picker("Permission", selection: Binding(get: { current }, set: { pickedKind = $0 })) {
                ForEach(supported) { kind in
                    Text(kind.displayName).tag(kind)
                }
            }
            .pickerStyle(.menu)
            HStack(spacing: 8) {
                ForEach(PermissionAction.allCases, id: \.self) { action in
                    Button(action.displayName) { run(action, kind: current) }
                        .help(help(for: action))
                }
            }
            .disabled(hub.isBusy || appID == nil)
            if appID == nil {
                UnavailableNote(device.platform == .ios
                    ? "Enter the iOS bundle ID under Target app first."
                    : "Enter the Android package name under Target app first.")
            }
        } else {
            UnavailableNote("This device has no permissions SimDeck can change.")
        }
        ForEach(unsupportedNotes(for: device), id: \.self) { note in
            UnavailableNote(note)
        }
    }

    /// One line per reason, such as "Not here: Camera, Notifications. iOS simulators have no simctl switch."
    private func unsupportedNotes(for device: Device) -> [String] {
        var order: [String] = []
        var names: [String: [String]] = [:]
        for kind in PermissionKind.allCases {
            guard let reason = PermissionsMapping.support(for: kind, on: device).reason else { continue }
            if names[reason] == nil { order.append(reason) }
            names[reason, default: []].append(kind.displayName)
        }
        return order.map { reason in "Not here: \(names[reason, default: []].joined(separator: ", ")). \(reason)" }
    }

    private func help(for action: PermissionAction) -> String {
        switch action {
        case .grant: return "Allow it without the app asking"
        case .revoke: return "Take it away"
        case .reset: return "Forget the choice so the app asks again"
        }
    }

    private func run(_ action: PermissionAction, kind: PermissionKind) {
        let target = hub.targetApp
        hub.perform("\(action.displayName): \(kind.displayName)…") { device, controller in
            guard let capable = controller as? any PermissionsCapable else {
                throw CommandError.unsupported("This device can't change app permissions.")
            }
            let app = try target.requireIdentifier(for: device.platform)
            try await capable.setPermission(kind, action, app: app, on: device)
            switch action {
            case .grant:
                return "\(kind.displayName) granted to \(app)."
            case .revoke:
                return device.platform == .android
                    ? "\(kind.displayName) revoked. Android closes the app when a permission is taken away."
                    : "\(kind.displayName) revoked for \(app)."
            case .reset:
                return "\(kind.displayName) reset. \(app) will ask again."
            }
        }
    }
}
#endif
