#if os(macOS)
import AppKit
import SwiftUI

/// How a feature section is presented. Cards are the default in the menu bar panel,
/// the main window and the full-length renders. The dedicated device panel puts all
/// of a group's sections inside one content card, so its sections are plain rows.
enum SectionCardStyle: Equatable {
    case card
    case plain
}

private struct SectionCardStyleKey: EnvironmentKey {
    static var defaultValue: SectionCardStyle { .card }
}

private struct SectionCardShowsDividerKey: EnvironmentKey {
    static var defaultValue = false
}

extension EnvironmentValues {
    var sectionCardStyle: SectionCardStyle {
        get { self[SectionCardStyleKey.self] }
        set { self[SectionCardStyleKey.self] = newValue }
    }

    /// Inserts a hairline under a plain section when another section follows it.
    var sectionShowsBottomDivider: Bool {
        get { self[SectionCardShowsDividerKey.self] }
        set { self[SectionCardShowsDividerKey.self] = newValue }
    }
}

/// A one-pixel-class rule used to divide grouped inspector rows and panel regions.
/// Increase Contrast turns it into a full 1 pt separator, as AppKit does.
struct SimDeckHairline: View {
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Rectangle()
            .fill(Color(nsColor: .separatorColor))
            .frame(height: contrast == .increased ? 1 : 0.5)
            .accessibilityHidden(true)
    }
}

/// The titled box every feature section uses, so the panel looks consistent:
/// a coloured icon tile and a title, then the section's controls, on a glass card.
/// In the dedicated device panel the card chrome is supplied by the surrounding
/// content card instead, so `.plain` removes the nested surface and tightens padding.
struct SectionCard<Content: View>: View {
    let title: String
    let systemImage: String
    @ViewBuilder var content: () -> Content
    @Environment(\.sectionCardStyle) private var style
    @Environment(\.sectionShowsBottomDivider) private var showsBottomDivider

    var body: some View {
        Group {
            if style == .plain {
                VStack(alignment: .leading, spacing: 9) {
                    header
                    content()
                        .controlSize(.regular)
                }
                .padding(.vertical, 13)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .bottom) {
                    if showsBottomDivider {
                        SimDeckHairline()
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    header
                    content()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .simDeckCard()
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            SimDeckSymbolBadge(
                systemImage: systemImage,
                color: SectionPalette.color(for: title),
                size: style == .plain ? 20 : 21)
            Text(title)
                .font(.system(size: style == .plain ? 12.5 : 13, weight: .semibold))
                .foregroundStyle(.primary)
                .accessibilityAddTraits(.isHeader)
        }
    }
}

/// Each card's tile colour, picked so neighbouring cards differ, as in System Settings.
enum SectionPalette {
    static func color(for title: String) -> Color {
        switch title {
        // Capture
        case "Screenshot": return .blue
        case "Framed screenshot": return .indigo
        case "Screen recording": return .red
        // App
        case "Install app": return .blue
        case "Deep links": return .teal
        case "Push notification": return .red
        case "Permissions": return .orange
        case "App data": return .gray
        case "App info": return .indigo
        case "Language and region": return .cyan
        // Device
        case "Location": return .blue
        case "Route": return .green
        case "Appearance": return .indigo
        case "Accessibility": return .blue
        case "Status bar": return .gray
        case "Network speed": return .teal
        case "Battery and signal": return .green
        case "Incoming SMS": return .green
        case "Phone call": return .green
        case "Snapshots": return .orange
        // Design
        case "Design overlay": return .purple
        case "Grid and ruler": return .pink
        case "Keyboard shortcuts": return .gray
        // Hardware
        case "Shake": return .orange
        case "Hardware buttons": return .blue
        case "Fingerprint and Face ID": return .green
        default: return .accentColor
        }
    }
}

/// Secondary controls folded under a compact disclosure so the primary actions of a
/// section stay visible. Open by default only through `isExpanded` when a test or caller
/// needs it; the disclosure itself is a standard accessibility button.
struct AdvancedOptions<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content
    @State private var isExpanded = false

    init(title: String = "Advanced options", @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            VStack(alignment: .leading, spacing: 8) {
                content()
            }
            .padding(.top, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
        }
    }
}

/// A short grey explanation, for actions a device can't do.
struct UnavailableNote: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineSpacing(1.5)
            .fixedSize(horizontal: false, vertical: true)
    }
}
#endif
