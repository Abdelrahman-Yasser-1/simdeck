#if os(macOS)
import SwiftUI

/// The titled box every feature section uses, so the panel looks consistent:
/// a coloured icon tile and a title, then the section's controls, on a glass card.
struct SectionCard<Content: View>: View {
    let title: String
    let systemImage: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                SimDeckIconTile(systemImage: systemImage, color: SectionPalette.color(for: title))
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
            }
            content()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .simDeckCard()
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

/// A short grey explanation, for actions a device can't do.
struct UnavailableNote: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
#endif
