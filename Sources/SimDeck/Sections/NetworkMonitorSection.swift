#if os(macOS)
import SimDeckCore
import SwiftUI

struct NetworkMonitorSection: View {
    var workspace = false
    @Environment(DeviceHub.self) private var hub
    @AppStorage(SettingsKey.iosBundleID) private var bundleID = ""
    @AppStorage(SettingsKey.androidPackage) private var package = ""

    var body: some View {
        if workspace {
            content
        } else {
            SectionCard(title: "Network Monitor", systemImage: "network") { content }
        }
    }

    @ViewBuilder private var content: some View {
        if let device = hub.selectedDevice {
            TargetAppFields(presentation: .embedded)
            let app = TargetApp(iosBundleID: bundleID, androidPackage: package)
            if let appID = app.identifier(for: device.platform) {
                let target = NetworkSession.Target(platform: device.platform, deviceID: device.id, appID: appID)
                NetworkInspector(monitor: hub.traffic.monitor(target), compact: !workspace).id(target)
            } else {
                UnavailableNote("Choose a target app to inspect a local JSON session.")
            }
        } else {
            UnavailableNote("Pick a running simulator or emulator first.")
        }
    }
}
#endif
