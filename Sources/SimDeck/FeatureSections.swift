#if os(macOS)
import SwiftUI

/// The panel's feature groups. A tab bar picks one so the panel stays short.
enum FeatureGroup: String, CaseIterable, Identifiable {
    case capture = "Capture"
    case app = "App"
    case device = "Device"
    case design = "Design"
    case hardware = "Hardware"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .capture: return "camera"
        case .app: return "app.badge"
        case .device: return "iphone"
        case .design: return "ruler"
        case .hardware: return "hand.tap"
        }
    }
}

/// The tab bar and every feature's card, grouped. Used for the full-length renders;
/// the panel puts the tab bar above a scroll view of `FeatureCards`.
struct FeatureSections: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            FeatureTabBar()
            FeatureCards()
        }
    }
}

/// Every card of the picked group. Each section lives in its own file under `Sections/`.
struct FeatureCards: View {
    @AppStorage("selectedFeatureGroup") private var group: FeatureGroup = .capture

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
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
            case .hardware:
                // Physical things done to the device: shake, buttons, fingerprint and Face ID.
                ShakeSection()
                HardwareButtonsSection()
                BiometricsSection()
            }
        }
    }
}

/// A capsule tab bar with a symbol over a label per group, so five or more groups fit
/// the 380 pt panel. On macOS 26 the selection is a glass lens that morphs from tab to tab.
struct FeatureTabBar: View {
    @AppStorage("selectedFeatureGroup") private var group: FeatureGroup = .capture
    @Namespace private var selectionSpace

    /// The height of each tab and of the highlight behind it.
    private let tabHeight: CGFloat = 36

    var body: some View {
        ZStack {
            selectionLayer
            HStack(spacing: 4) {
                ForEach(FeatureGroup.allCases) { item in
                    tab(item)
                }
            }
        }
        .padding(4)
        .simDeckGlass(in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Feature groups")
    }

    private func tab(_ item: FeatureGroup) -> some View {
        let isSelected = group == item
        return Button {
            withAnimation(.smooth(duration: 0.3)) { group = item }
        } label: {
            VStack(spacing: 2) {
                Image(systemName: item.systemImage)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                    .frame(height: 14)
                Text(item.rawValue)
                    .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 2)
            .frame(maxWidth: .infinity)
            .frame(height: tabHeight)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.rawValue)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .help("Show the \(item.rawValue) tools")
    }

    /// The highlight behind the picked tab.
    @ViewBuilder
    private var selectionLayer: some View {
        if SimDeckGlass.isAvailable {
            SimDeckGlassGroup {
                HStack(spacing: 4) {
                    ForEach(FeatureGroup.allCases) { item in
                        ZStack {
                            if group == item {
                                GlassSelectionLens(namespace: selectionSpace)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: tabHeight)
                    }
                }
            }
        } else {
            HStack(spacing: 4) {
                ForEach(FeatureGroup.allCases) { item in
                    ZStack {
                        if group == item {
                            Capsule()
                                .fill(Color.accentColor.opacity(0.16))
                                .overlay { Capsule().strokeBorder(Color.accentColor.opacity(0.25), lineWidth: 0.5) }
                                .matchedGeometryEffect(id: "selection", in: selectionSpace)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: tabHeight)
                }
            }
        }
    }
}

/// The glass lens under the picked tab. It shares one glass ID, so it morphs between tabs.
private struct GlassSelectionLens: View {
    let namespace: Namespace.ID

    var body: some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            // A light fill on top of the glass keeps the pick visible in dark mode too.
            Capsule()
                .fill(Color.primary.opacity(0.06))
                .glassEffect(.regular.tint(Color.accentColor.opacity(0.25)).interactive(), in: Capsule())
                .glassEffectID("selection", in: namespace)
        } else {
            Capsule().fill(Color.accentColor.opacity(0.16))
        }
        #else
        Capsule().fill(Color.accentColor.opacity(0.16))
        #endif
    }
}
#endif
