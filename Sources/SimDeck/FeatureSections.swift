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

/// Where a device's own window keeps its picked group. The main window and the menu bar
/// panel share one pick, saved in settings; a device window passes its own binding here so
/// its tabs don't move the other windows' tabs.
private struct FeatureGroupSelectionKey: EnvironmentKey {
    static var defaultValue: Binding<FeatureGroup>? { nil }
}

extension EnvironmentValues {
    var featureGroupSelection: Binding<FeatureGroup>? {
        get { self[FeatureGroupSelectionKey.self] }
        set { self[FeatureGroupSelectionKey.self] = newValue }
    }
}

/// The picked group: the window's own when it passes one, otherwise the saved one.
private struct FeatureGroupPick: DynamicProperty {
    @AppStorage("selectedFeatureGroup") private var stored: FeatureGroup = .capture
    @Environment(\.featureGroupSelection) private var windowPick

    var value: FeatureGroup {
        get { windowPick?.wrappedValue ?? stored }
        nonmutating set {
            if let windowPick {
                windowPick.wrappedValue = newValue
            } else {
                stored = newValue
            }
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
/// One column in the 380 pt panel; two or three side by side in a wide window.
struct FeatureCards: View {
    private var pick = FeatureGroupPick()

    var body: some View {
        CardColumnsLayout {
            switch pick.value {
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
    private var pick = FeatureGroupPick()
    @Namespace private var selectionSpace

    private var group: FeatureGroup { pick.value }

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
            withAnimation(.smooth(duration: 0.3)) { pick.value = item }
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

/// Lays cards out in as many columns as fit: one in the 380 pt panel, two or three in a
/// wide window. Each card goes to the column that is shortest so far, so cards of
/// different heights leave no gaps. In one column it stacks like a leading VStack.
struct CardColumnsLayout: Layout {
    var minColumnWidth: CGFloat = 330
    var maxColumns = 3
    var spacing: CGFloat = 10

    func columnCount(for width: CGFloat) -> Int {
        guard width.isFinite, width > 0 else { return 1 }
        let fitting = Int((width + spacing) / (minColumnWidth + spacing))
        return min(max(fitting, 1), maxColumns)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = usableWidth(proposal)
        return CGSize(width: width, height: arrange(width: width, subviews: subviews).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let layout = arrange(width: bounds.width, subviews: subviews)
        for (index, subview) in subviews.enumerated() {
            let frame = layout.frames[index]
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: layout.columnWidth, height: frame.height))
        }
    }

    private func usableWidth(_ proposal: ProposedViewSize) -> CGFloat {
        if let width = proposal.width, width.isFinite, width > 0 { return width }
        return minColumnWidth
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> (frames: [CGRect], height: CGFloat, columnWidth: CGFloat) {
        let columns = columnCount(for: width)
        let columnWidth = max(1, (width - spacing * CGFloat(columns - 1)) / CGFloat(columns))
        // The bottom edge of each column; -spacing means "nothing there yet".
        var bottoms = [CGFloat](repeating: -spacing, count: columns)
        var frames: [CGRect] = []
        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: columnWidth, height: nil))
            // A card with nothing to show takes no room and no spacing.
            guard size.height > 0 else {
                frames.append(CGRect(x: 0, y: 0, width: columnWidth, height: 0))
                continue
            }
            var column = 0
            for candidate in bottoms.indices where bottoms[candidate] < bottoms[column] {
                column = candidate
            }
            let x = CGFloat(column) * (columnWidth + spacing)
            let y = bottoms[column] + spacing
            frames.append(CGRect(x: x, y: y, width: min(size.width, columnWidth), height: size.height))
            bottoms[column] = y + size.height
        }
        return (frames, max(0, bottoms.max() ?? 0), columnWidth)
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
