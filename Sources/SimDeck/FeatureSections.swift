#if os(macOS)
import SwiftUI

/// Every feature's card, in the order they show in the panel.
/// Each section lives in its own file under `Sections/`.
struct FeatureSections: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScreenshotSection()
            RecordingSection()
            DeepLinksSection()
            LocationSection()
            AppearanceSection()
            StatusBarSection()
            PermissionsSection()
            AppDataSection()
            SMSSection()
        }
    }
}
#endif
