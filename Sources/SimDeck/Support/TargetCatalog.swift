#if os(macOS)
import Foundation
import SimDeckCore

struct TargetCatalog {
    private(set) var saved: [AppChoice]

    init(saved: Data) {
        self.saved = (try? JSONDecoder().decode([AppChoice].self, from: saved)) ?? []
    }

    var encoded: Data { (try? JSONEncoder().encode(saved)) ?? Data() }

    mutating func save(_ app: AppChoice) {
        remove(app.id)
        saved.insert(app, at: 0)
    }

    mutating func remove(_ id: String) {
        saved.removeAll { $0.id == id }
    }

    static var labelReader: URL? {
        // Installed builds keep SwiftPM bundles in Contents/Resources. SwiftPM
        // test runners and swift run use the generated module accessor.
        if Bundle.main.bundleURL.pathExtension == "app" {
            return Bundle.main.urls(forResourcesWithExtension: "bundle", subdirectory: nil)?
                .compactMap { Bundle(url: $0)?.url(forResource: "SimDeckLabels", withExtension: "dex") }.first
        }
        return Bundle.module.url(forResource: "SimDeckLabels", withExtension: "dex")
    }

    @MainActor static func load(device: Device, hub: DeviceHub) async throws -> [AppChoice] {
        guard !hub.isPreview else { return [] }
        switch device.platform {
        case .ios:
            guard let ios = hub.ios else { throw CommandError.toolNotFound("Check the Xcode path in Settings.") }
            return try await ios.installedApps(on: device)
        case .android:
            guard let android = hub.android else { throw CommandError.toolNotFound("Check the adb path in Settings.") }
            return try await android.installedApps(on: device, helper: labelReader)
        }
    }
}
#endif
