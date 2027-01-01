#if os(macOS)
import AppKit
import SwiftUI

/// The panel's feature groups. A tab bar picks one so the panel stays short.
///
/// Stored values from older builds (`Capture`, `App`, `Device`, `Design`, `Hardware`)
/// are migrated in `init?(rawValue:)` so saved picks keep working.
enum FeatureGroup: RawRepresentable, CaseIterable, Identifiable, Hashable {
    case captures
    case design
    case app
    case accessibility
    case networking
    case device

    var id: String { rawValue }
    var needsApp: Bool { self == .app }

    var shortTitle: String {
        switch self {
        case .captures: return "Capture"
        case .design: return "Design"
        case .app: return "Apps"
        case .accessibility: return "Access"
        case .networking: return "Network"
        case .device: return "Device"
        }
    }

    var rawValue: String {
        switch self {
        case .captures: return "Captures"
        case .design: return "Design comparison"
        case .app: return "App actions"
        case .accessibility: return "Accessibility"
        case .networking: return "Networking"
        case .device: return "Device and hardware tools"
        }
    }

    init?(rawValue: String) {
        switch rawValue {
        case "Captures", "Capture":
            self = .captures
        case "Design comparison", "Design":
            self = .design
        case "App actions", "App":
            self = .app
        case "Accessibility":
            self = .accessibility
        case "Networking", "Network":
            self = .networking
        case "Device and hardware tools", "Device", "Hardware":
            self = .device
        default:
            return nil
        }
    }

    var systemImage: String {
        switch self {
        case .captures: return "camera"
        case .design: return "square.on.square.dashed"
        case .app: return "app.badge"
        case .accessibility: return "accessibility"
        case .networking: return "antenna.radiowaves.left.and.right"
        case .device: return "wrench.and.screwdriver"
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
struct FeatureGroupPick: DynamicProperty {
    @AppStorage("selectedFeatureGroup") private var stored: FeatureGroup = .captures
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
        VStack(alignment: .leading, spacing: 10) {
            FeatureTabBar()
            FeatureCards()
        }
    }
}

/// Every card of the picked group. Each section lives in its own file under `Sections/`.
/// One column in the 380 pt panel; two or three side by side in a wide window.
struct FeatureCards: View {
    var spacing: CGFloat = 10
    private var pick = FeatureGroupPick()

    var body: some View {
        CardColumnsLayout(spacing: spacing) {
            switch pick.value {
            case .captures:
                ScreenshotSection()
                FramedScreenshotSection()
                RecordingSection()
            case .design:
                DesignOverlaySection()
                GridRulerSection()
            case .app:
                InstallSection()
                DeepLinksSection()
                PushSection()
                PermissionsSection()
                AppDataSection()
                AppInfoSection()
                LocaleSection()
                ShortcutsSection()
            case .accessibility:
                AccessibilitySection()
            case .networking:
                NetworkSection()
            case .device:
                LocationSection()
                LocationRoutesSection()
                AppearanceSection()
                StatusBarSection()
                BatterySection()
                SMSSection()
                PhoneCallSection()
                SnapshotsSection()
                // Physical things done to the device: shake, buttons, fingerprint and Face ID.
                ShakeSection()
                HardwareButtonsSection()
                BiometricsSection()
            }
        }
    }
}

/// A floating capsule of icon-only tabs, one per feature group, with a More menu for
/// window controls. Selected icons turn accent blue with a short underline; hover shows
/// a quiet fill. Every icon has a tooltip and accessibility label.
struct FeatureTabBar: View {
    private var pick = FeatureGroupPick()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered: FeatureGroup?
    @State private var moreHovered = false
    private let customMoreMenu: AnyView?

    init() {
        customMoreMenu = nil
    }

    init<MenuContent: View>(@ViewBuilder moreMenu: () -> MenuContent) {
        customMoreMenu = AnyView(moreMenu())
    }

    private var group: FeatureGroup { pick.value }
    private let tabHeight: CGFloat = 44

    var body: some View {
        HStack(spacing: 2) {
            ForEach(FeatureGroup.allCases) { item in
                tab(item)
            }
            Divider()
                .frame(height: 18)
                .opacity(0.35)
                .padding(.horizontal, 2)
                .accessibilityHidden(true)
            moreMenu
        }
        .padding(4)
        .simDeckGlass(in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: hovered)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Feature groups")
    }

    private func tab(_ item: FeatureGroup) -> some View {
        let isSelected = group == item
        let isHovered = hovered == item
        return Button {
            select(item)
        } label: {
            VStack(spacing: 3) {
                Image(systemName: item.systemImage)
                    .font(.system(size: 15, weight: .medium))
                    .symbolRenderingMode(.monochrome)
                    .frame(height: 18)
                Text(item.shortTitle)
                    .font(.system(size: customMoreMenu == nil ? 11 : 10, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
            }
                .foregroundStyle(isSelected ? Color.accentColor : Color.primary.opacity(0.80))
                .frame(maxWidth: .infinity)
                .frame(height: tabHeight)
                .background {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(background(for: item, selected: isSelected, hovered: isHovered))
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside {
                hovered = item
            } else if hovered == item {
                hovered = nil
            }
        }
        .accessibilityLabel(item.rawValue)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .help(item.rawValue)
    }

    private func background(for item: FeatureGroup, selected: Bool, hovered: Bool) -> Color {
        if selected { return Color.accentColor.opacity(0.10) }
        if hovered { return Color.primary.opacity(0.07) }
        return Color.clear
    }

    private func select(_ item: FeatureGroup) {
        guard pick.value != item else { return }
        if reduceMotion {
            pick.value = item
        } else {
            withAnimation(.smooth(duration: 0.24)) { pick.value = item }
        }
    }

    private var moreMenu: some View {
        Menu {
            Menu("Show Tools") {
                ForEach(FeatureGroup.allCases) { item in
                    Button { select(item) } label: {
                        Label(item.rawValue, systemImage: group == item ? "checkmark" : item.systemImage)
                    }
                }
            }
            Divider()
            if let customMoreMenu {
                customMoreMenu
            } else {
                DefaultFeatureMoreMenu()
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 32, height: tabHeight)
                .background {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(moreHovered ? Color.primary.opacity(0.07) : Color.clear)
                }
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .onHover { moreHovered = $0 }
        .help("More window controls")
        .accessibilityLabel("More")
    }
}

/// Menu bar panel and main window fallback for the tab bar's More menu.
private struct DefaultFeatureMoreMenu: View {
    @Environment(DeviceHub.self) private var hub
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button {
            SimDeckWindows.showMain(using: openWindow)
        } label: {
            Label("Open SimDeck Window", systemImage: "macwindow")
        }
        Button {
            Task { await hub.refresh() }
        } label: {
            Label("Refresh Devices", systemImage: "arrow.clockwise")
        }
        Divider()
        SettingsLink {
            Label("Settings…", systemImage: "gearshape")
        }
        Divider()
        Button {
            NSApplication.shared.terminate(nil)
        } label: {
            Label("Quit SimDeck", systemImage: "power")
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
#endif
