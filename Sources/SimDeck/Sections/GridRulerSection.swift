#if os(macOS)
import SimDeckCore
import SwiftUI

/// A see-through floating window with a grid, rulers and a crosshair readout,
/// placed over the simulator or emulator to check spacing and alignment.
@MainActor
struct GridRulerSection: View {
    var body: some View {
        @Bindable var grid = DesignGridController.shared
        SectionCard(title: "Grid and ruler", systemImage: "ruler") {
            Picker("Grid", selection: $grid.spacing) {
                ForEach(DesignGridSpec.spacingChoices, id: \.self) { spacing in
                    Text("\(DesignFormat.points(spacing)) pt").tag(spacing)
                }
            }
            .pickerStyle(.segmented)
            .font(.callout)

            HStack(spacing: 6) {
                Text("Color").font(.callout)
                ForEach(DesignGridColor.allCases) { choice in
                    Button {
                        grid.color = choice
                    } label: {
                        Circle()
                            .fill(choice.color)
                            .overlay(Circle().stroke(Color.secondary.opacity(0.6), lineWidth: 0.5))
                            .overlay(Circle().stroke(Color.accentColor, lineWidth: grid.color == choice ? 2 : 0).padding(-3))
                            .frame(width: 14, height: 14)
                    }
                    .buttonStyle(.plain)
                    .help(choice.name)
                }
                Spacer()
                Toggle("Rulers", isOn: $grid.showsRulers)
                    .toggleStyle(.checkbox)
                    .font(.callout)
            }

            HStack {
                Button(grid.isVisible ? "Hide grid" : "Show grid") { grid.toggleVisible() }
                Spacer()
                if grid.mark != nil {
                    Button("Clear mark") { grid.clearMark() }
                }
            }

            AdvancedOptions(title: "Size & interaction") {
                Menu {
                    ForEach(DesignScreenPreset.all) { preset in
                        Button(preset.title) { grid.setSize(preset.size) }
                    }
                } label: {
                    Text("Size \(DesignFormat.points(grid.size.width)) × \(DesignFormat.points(grid.size.height)) pt")
                }
                .font(.callout)

                HStack {
                    Toggle("Click-through", isOn: Binding(
                        get: { grid.clickThrough },
                        set: { grid.setClickThrough($0) }))
                        .help("Clicks go to the simulator underneath instead of the grid")
                    Toggle("Lock position", isOn: Binding(
                        get: { grid.locked },
                        set: { grid.setLocked($0) }))
                }
                .toggleStyle(.checkbox)
                .font(.callout)
            }

            if let pointer = grid.pointer {
                Text(DesignMeasure.readout(pointer: pointer, mark: grid.mark))
                    .font(.caption)
                    .monospacedDigit()
                    .textSelection(.enabled)
            }

            UnavailableNote(grid.clickThrough
                ? "Click-through is on: the simulator underneath gets your clicks and the crosshair is off. Turn it off to move or measure."
                : "Drag to move, drag the corner to resize. Option-click marks a point to measure from (any click does while locked); Esc clears it. Arrow keys nudge 1 pt.")
        }
    }
}
#endif
