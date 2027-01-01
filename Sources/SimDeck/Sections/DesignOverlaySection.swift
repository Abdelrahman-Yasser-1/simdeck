#if os(macOS)
import SimDeckCore
import SwiftUI

/// Lays a Figma export over the simulator or emulator at an adjustable opacity,
/// in a floating window the user drags into place. Works over any window, no permissions needed.
@MainActor
struct DesignOverlaySection: View {
    var body: some View {
        @Bindable var overlay = DesignOverlayController.shared
        SectionCard(title: "Design overlay", systemImage: "square.on.square.dashed") {
            HStack {
                Button("Choose image…") { overlay.chooseImage() }
                if let name = overlay.imageName {
                    Text(name)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            if let problem = overlay.problem {
                Label(problem, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if overlay.image != nil {
                HStack {
                    Text("Opacity")
                    Slider(value: $overlay.opacity, in: 0...1)
                    Text(DesignOpacity.percentText(overlay.opacity))
                        .monospacedDigit()
                        .frame(width: 38, alignment: .trailing)
                }
                .font(.callout)

                HStack {
                    Button(overlay.isVisible ? "Hide overlay" : "Show overlay") { overlay.toggleVisible() }
                    Spacer()
                    if let size = overlay.displaySize {
                        Text("\(DesignFormat.points(size.width)) × \(DesignFormat.points(size.height)) pt")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }

                AdvancedOptions(title: "Size & interaction") {
                    if overlay.source?.isVector == true {
                        UnavailableNote("PDFs are already in points, so the export scale doesn't apply.")
                    } else {
                        Picker("Exported at", selection: Binding(
                            get: { overlay.scale },
                            set: { overlay.setScale($0) }
                        )) {
                            ForEach(DesignOverlayScale.allCases) { scale in
                                Text(scale.title).tag(scale)
                            }
                        }
                        .pickerStyle(.segmented)
                        .font(.callout)
                    }

                    Stepper(
                        "Zoom \(overlay.zoomPercent)%",
                        value: Binding(get: { overlay.zoomPercent }, set: { overlay.setZoomPercent($0) }),
                        in: 25...400,
                        step: 5)
                        .font(.callout)

                    HStack {
                        Toggle("Click-through", isOn: Binding(
                            get: { overlay.clickThrough },
                            set: { overlay.setClickThrough($0) }))
                            .help("Clicks go to the simulator underneath instead of the overlay")
                        Toggle("Lock position", isOn: Binding(
                            get: { overlay.locked },
                            set: { overlay.setLocked($0) }))
                    }
                    .toggleStyle(.checkbox)
                    .font(.callout)
                }

                UnavailableNote(overlay.clickThrough
                    ? "Click-through is on: the simulator underneath gets your clicks. Turn it off to move the overlay."
                    : "Drag the overlay into place. Click it, then use the arrow keys to nudge 1 pt (10 pt with Shift).")
            } else {
                UnavailableNote("Pick a PNG, JPG or PDF exported from Figma. It floats over the simulator or emulator so you can compare them pixel by pixel.")
            }

            UnavailableNote("For iOS, choose Window › Point Accurate in Simulator so 1 pt here is 1 pt on the device. For an emulator, set Zoom to match its window.")
        }
    }
}
#endif
