#if os(macOS)
import SimDeckCore
import SwiftUI

/// Global keyboard shortcuts that work in any app: screenshot, start/stop recording,
/// and resend the last deep link. Each can be turned off or moved to other keys.
struct ShortcutsSection: View {
    @State private var manager = ShortcutsManager.shared
    @AppStorage(ShortcutsDefaultsKey.lastDeepLink) private var lastLink = ""

    var body: some View {
        SectionCard(title: "Keyboard shortcuts", systemImage: "command") {
            if let problem = manager.handlerProblem {
                Label(problem, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(ShortcutsAction.allCases) { action in
                row(for: action)
            }
            if lastLink.isEmpty {
                UnavailableNote("Resend last link needs a link opened once in the Deep links card (App group).")
            } else {
                Text("Last link: \(lastLink)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            HStack {
                UnavailableNote("Shortcuts act on the device picked above.")
                Spacer(minLength: 4)
                Button("Reset") { manager.resetToDefaults() }
                    .controlSize(.small)
                    .help("Use ⌃⌥⌘ with S, R and L again, all turned on")
            }
        }
    }

    private func row(for action: ShortcutsAction) -> some View {
        let binding = manager.configuration.binding(for: action)
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Toggle(action.title, isOn: enabledBinding(action))
                    .toggleStyle(.checkbox)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Picker("Modifier keys", selection: modifiersBinding(action)) {
                    ForEach(ShortcutsModifiers.presets) { preset in
                        Text(preset.symbols).tag(preset)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()
                .disabled(!binding.isEnabled)
                Picker("Key", selection: keyBinding(action)) {
                    ForEach(ShortcutsKey.all) { key in
                        Text(key.character).tag(key)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()
                .disabled(!binding.isEnabled)
            }
            statusLine(manager.status(for: action), keys: binding.displayString)
        }
    }

    @ViewBuilder
    private func statusLine(_ status: ShortcutsStatus, keys: String) -> some View {
        switch status {
        case .registered:
            Label(status.message(keys: keys), systemImage: "checkmark.circle")
                .font(.caption)
                .foregroundStyle(.green)
        case .off:
            UnavailableNote(status.message(keys: keys))
        case .taken, .sameAs, .failed:
            Label(status.message(keys: keys), systemImage: "exclamationmark.triangle")
                .font(.caption)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Bindings into the manager

    private func enabledBinding(_ action: ShortcutsAction) -> Binding<Bool> {
        let manager = self.manager
        return Binding(
            get: { manager.configuration.binding(for: action).isEnabled },
            set: { newValue in
                var binding = manager.configuration.binding(for: action)
                binding.isEnabled = newValue
                manager.update(binding)
            })
    }

    private func modifiersBinding(_ action: ShortcutsAction) -> Binding<ShortcutsModifiers> {
        let manager = self.manager
        return Binding(
            get: { manager.configuration.binding(for: action).modifiers },
            set: { newValue in
                var binding = manager.configuration.binding(for: action)
                binding.modifiers = newValue
                manager.update(binding)
            })
    }

    private func keyBinding(_ action: ShortcutsAction) -> Binding<ShortcutsKey> {
        let manager = self.manager
        return Binding(
            get: { manager.configuration.binding(for: action).key },
            set: { newValue in
                var binding = manager.configuration.binding(for: action)
                binding.key = newValue
                manager.update(binding)
            })
    }
}
#endif
