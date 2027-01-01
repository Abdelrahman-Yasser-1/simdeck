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

    var title: String {
        switch self {
        case .app: "App actions"
        case .accessibility: "Accessibility"
        case .device: "Device tools"
        default: shortTitle
        }
    }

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

    /// The sections shown when this group is selected, in display order.
    var sections: [FeatureSectionID] {
        switch self {
        case .captures: return [.screenshot, .framedScreenshot, .screenRecording]
        case .design: return [.designOverlay, .gridRuler]
        case .app:
            return [.install, .deepLinks, .push, .permissions,
                    .appData, .appInfo, .locale, .shortcuts]
        case .accessibility: return [.accessibility]
        case .networking: return [.networkMonitor, .network]
        case .device:
            return [.location, .route, .appearance, .statusBar, .battery,
                    .incomingSMS, .phoneCall, .snapshots,
                    .shake, .hardwareButtons, .biometrics]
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

/// One feature section, separate from its view so tests and layouts can know the
/// complete set of tools without duplicating the list.
enum FeatureSectionID: String, CaseIterable, Identifiable, Hashable {
    case screenshot
    case framedScreenshot
    case screenRecording
    case designOverlay
    case gridRuler
    case install
    case deepLinks
    case push
    case permissions
    case appData
    case appInfo
    case locale
    case shortcuts
    case accessibility
    case networkMonitor
    case network
    case location
    case route
    case appearance
    case statusBar
    case battery
    case incomingSMS
    case phoneCall
    case snapshots
    case shake
    case hardwareButtons
    case biometrics

    var id: String { rawValue }

    var actionName: String {
        rawValue.replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression).capitalized
    }

    @MainActor
    @ViewBuilder
    var view: some View {
        switch self {
        case .screenshot: ScreenshotSection()
        case .framedScreenshot: FramedScreenshotSection()
        case .screenRecording: RecordingSection()
        case .designOverlay: DesignOverlaySection()
        case .gridRuler: GridRulerSection()
        case .install: InstallSection()
        case .deepLinks: DeepLinksSection()
        case .push: PushSection()
        case .permissions: PermissionsSection()
        case .appData: AppDataSection()
        case .appInfo: AppInfoSection()
        case .locale: LocaleSection()
        case .shortcuts: ShortcutsSection()
        case .accessibility: AccessibilitySection()
        case .networkMonitor: NetworkMonitorSection()
        case .network: NetworkSection()
        case .location: LocationSection()
        case .route: LocationRoutesSection()
        case .appearance: AppearanceSection()
        case .statusBar: StatusBarSection()
        case .battery: BatterySection()
        case .incomingSMS: SMSSection()
        case .phoneCall: PhoneCallSection()
        case .snapshots: SnapshotsSection()
        case .shake: ShakeSection()
        case .hardwareButtons: HardwareButtonsSection()
        case .biometrics: BiometricsSection()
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
    var spacing: CGFloat
    private var pick = FeatureGroupPick()

    init(spacing: CGFloat = 10) {
        self.spacing = spacing
    }

    var body: some View {
        let sections = pick.value.sections
        CardColumnsLayout(spacing: spacing) {
            ForEach(Array(sections.enumerated()), id: \.element) { index, section in
                section.view.id(section)
                    .environment(\.sectionShowsBottomDivider, index < sections.count - 1)
            }
        }
    }
}

/// A floating capsule of icon-only tabs, one per feature group, with a More menu for
/// window controls. Selected icons turn accent blue with a short underline; hover shows
/// a quiet fill. Every icon has a tooltip and accessibility label.
struct FeatureTabBar: View {
    private var pick = FeatureGroupPick()
    @Environment(\.accessibilityReduceMotion) private var systemMotion
    @AppStorage("appMotion") private var appMotion = false
    private var reduceMotion: Bool { systemMotion || appMotion }
    @Namespace private var selectionNamespace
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
    private let tabHeight: CGFloat = 34
    private let tabWidth: CGFloat = 36
    private let moreWidth: CGFloat = 34

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(FeatureGroup.allCases.enumerated()), id: \.element) { index, item in
                tab(item, index: index)
            }
            Divider()
                .frame(height: 16)
                .opacity(0.35)
                .padding(.horizontal, 2)
                .accessibilityHidden(true)
            moreMenu
        }
        .padding(4)
        .simDeckGlass(in: Capsule())
        .fixedSize(horizontal: true, vertical: false)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: hovered)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Feature groups")
    }

    private func tab(_ item: FeatureGroup, index: Int) -> some View {
        let isSelected = group == item
        let isHovered = hovered == item
        let shortcut = "⌥⌘\(index + 1)"
        return Button {
            select(item)
        } label: {
            ZStack {
                if isSelected {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.accentColor.opacity(0.12))
                        .matchedGeometryEffect(id: "tab-selection", in: selectionNamespace)
                } else if isHovered {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.primary.opacity(0.07))
                }
                Image(systemName: item.systemImage)
                    .font(.system(size: 15.5, weight: .semibold))
                    .symbolRenderingMode(.monochrome)
                    .foregroundStyle(isSelected ? Color.accentColor : Color.primary.opacity(0.78))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(width: tabWidth, height: tabHeight)
            .overlay(alignment: .bottom) {
                if isSelected {
                    Capsule()
                        .fill(Color.accentColor)
                        .frame(width: 16, height: 2)
                        .padding(.bottom, 3)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: [.command, .option])
        .onHover { inside in
            if inside {
                hovered = item
            } else if hovered == item {
                hovered = nil
            }
        }
        .accessibilityLabel(item.rawValue)
        .accessibilityHint("Switches to \(item.rawValue), shortcut \(shortcut)")
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .help("\(item.rawValue) (\(shortcut))")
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
                .foregroundStyle(Color.primary.opacity(0.75))
                .frame(width: moreWidth, height: tabHeight)
                .background {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(moreHovered ? Color.primary.opacity(0.07) : Color.clear)
                }
                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .onHover { moreHovered = $0 }
        .help("More window controls and tools")
        .accessibilityLabel("More")
        .accessibilityHint("Shows feature groups and window controls")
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
