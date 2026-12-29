#if os(macOS)
import SwiftUI

/// The panel's feature groups. A segmented control picks one so the panel stays short.
enum FeatureGroup: String, CaseIterable, Identifiable {
    case capture = "Capture"
    case app = "App"
    case device = "Device"
    case design = "Design"

    var id: String { rawValue }
}

/// Every feature's card, grouped. Each section lives in its own file under `Sections/`.
struct FeatureSections: View {
    @AppStorage("selectedFeatureGroup") private var group: FeatureGroup = .capture

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Group", selection: $group) {
                ForEach(FeatureGroup.allCases) { group in
                    Text(group.rawValue).tag(group)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            switch group {
            case .capture:
                ScreenshotSection()
                FramedScreenshotSection()
                RecordingSection()
            case .app:
                InstallSection()
                DeepLinksSection()
                PushSection()
                PermissionsSection()
                AppDataSection()
                AppInfoSection()
                LocaleSection()
            case .device:
                LocationSection()
                LocationRoutesSection()
                AppearanceSection()
                AccessibilitySection()
                StatusBarSection()
                NetworkSection()
                BatterySection()
                SMSSection()
                PhoneCallSection()
                SnapshotsSection()
            case .design:
                DesignOverlaySection()
                GridRulerSection()
                ShortcutsSection()
            }
        }
    }
}
#endif
