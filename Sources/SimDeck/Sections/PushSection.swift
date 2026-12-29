#if os(macOS)
import SimDeckCore
import SwiftUI

/// Sends a test push notification to the target app on an iOS simulator.
/// Start from a built-in template or a saved payload, edit the JSON, then send or save it.
struct PushSection: View {
    @Environment(DeviceHub.self) private var hub
    @AppStorage(SettingsKey.iosBundleID) private var iosBundleID = ""
    @State private var json = PushTemplates.all.first?.json ?? ""
    @State private var loadedID: UUID? = PushTemplates.all.first?.id
    @State private var saved: [SavedPushPayload] = []
    @State private var loaded = false
    @State private var showingSaveForm = false
    @State private var newName = ""

    private let store = SavedPushPayload.store()

    var body: some View {
        SectionCard(title: "Push notification", systemImage: "bell.badge") {
            if let platform = hub.selectedDevice?.platform,
               let reason = PushSupport.unavailableReason(for: platform) {
                UnavailableNote(reason)
            } else {
                editor
            }
        }
        .onAppear {
            guard !loaded else { return }
            saved = store.load(default: [])
            loaded = true
        }
    }

    @ViewBuilder
    private var editor: some View {
        HStack(spacing: 6) {
            Menu {
                Section("Templates") {
                    ForEach(PushTemplates.all) { item in
                        Button(item.name) { load(item) }
                    }
                }
                if !saved.isEmpty {
                    Section("Saved") {
                        ForEach(saved) { item in
                            Button(item.name) { load(item) }
                        }
                    }
                }
            } label: {
                Text(currentName)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let item = loadedSaved {
                Button {
                    delete(item)
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .help("Delete the saved payload \"\(item.name)\"")
            }
        }

        TextEditor(text: $json)
            .font(.system(.caption, design: .monospaced))
            .autocorrectionDisabled()
            .scrollContentBackground(.hidden)
            .padding(6)
            .frame(height: 110)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.secondary.opacity(0.25), lineWidth: 1))

        validationLine

        HStack(spacing: 6) {
            Text(targetText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
            Button("Send") { send() }
                .simDeckProminentButton()
                .disabled(hub.isBusy || !isValid || trimmedBundleID.isEmpty)
        }

        DisclosureGroup("Save as…", isExpanded: $showingSaveForm) {
            HStack(spacing: 6) {
                TextField("Name, such as Order shipped", text: $newName)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { save() }
                Button("Save") { save() }
                    .disabled(trimmedName.isEmpty || !isValid)
            }
            .padding(.top, 4)
        }
        .font(.callout)
    }

    @ViewBuilder
    private var validationLine: some View {
        switch check {
        case .success(let data):
            Label("Valid · \(data.count) of \(PushPayload.maxBytes) bytes", systemImage: "checkmark.circle")
                .font(.caption)
                .foregroundStyle(.green)
        case .failure(let error):
            Label(error.localizedDescription, systemImage: "exclamationmark.triangle")
                .font(.caption)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - State helpers

    private var check: Result<Data, Error> {
        Result(catching: { try PushPayload.validate(json) })
    }

    private var isValid: Bool {
        if case .success = check { return true }
        return false
    }

    private var trimmedBundleID: String {
        iosBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedName: String {
        newName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var targetText: String {
        trimmedBundleID.isEmpty ? "Set the app's iOS bundle ID first." : "To \(trimmedBundleID)"
    }

    private var loadedSaved: SavedPushPayload? {
        saved.first { $0.id == loadedID }
    }

    private var currentName: String {
        guard let item = loadedSaved ?? PushTemplates.all.first(where: { $0.id == loadedID }) else {
            return "Custom payload"
        }
        return item.json == json ? item.name : "\(item.name) (edited)"
    }

    // MARK: - Actions

    private func load(_ item: SavedPushPayload) {
        json = item.json
        loadedID = item.id
    }

    private func send() {
        let payload: Data
        do {
            payload = try PushPayload.validate(json)
        } catch {
            hub.show(.failure(error.localizedDescription))
            return
        }
        let target = hub.targetApp
        hub.perform("Sending the notification…") { device, controller in
            guard let pusher = controller as? any PushCapable else {
                throw CommandError.unsupported(
                    PushSupport.unavailableReason(for: device.platform)
                        ?? "This device can't get test notifications.")
            }
            let bundleID = try target.requireIdentifier(for: .ios)
            try await pusher.sendPush(payload: payload, bundleID: bundleID, on: device)
            return "Sent the notification to \(bundleID)"
        }
    }

    /// Saves the editor's JSON under the typed name. A saved payload with the same name is replaced.
    private func save() {
        let name = trimmedName
        guard !name.isEmpty else { return }
        do {
            _ = try PushPayload.validate(json)
        } catch {
            hub.show(.failure(error.localizedDescription))
            return
        }
        var updated = saved
        let item: SavedPushPayload
        if let index = updated.firstIndex(where: { $0.name == name }) {
            updated[index].json = json
            item = updated[index]
        } else {
            item = SavedPushPayload(name: name, json: json)
            updated.append(item)
        }
        guard persist(updated) else { return }
        loadedID = item.id
        newName = ""
        showingSaveForm = false
        hub.show(.success("Saved \(name)"))
    }

    private func delete(_ item: SavedPushPayload) {
        let updated = saved.filter { $0.id != item.id }
        guard persist(updated) else { return }
        if loadedID == item.id { loadedID = nil }
    }

    /// Writes the list to disk and shows it. Returns false (and shows why) when saving failed.
    private func persist(_ updated: [SavedPushPayload]) -> Bool {
        do {
            try store.save(updated)
            saved = updated
            return true
        } catch {
            hub.show(.failure("Couldn't save the payloads: \(error.localizedDescription)"))
            return false
        }
    }
}
#endif
