#if os(macOS)
import SimDeckCore
import SwiftUI

/// Opens a typed link, or a saved one, on the picked device. Saved links can have
/// `{name}` placeholders that are filled in before sending.
struct DeepLinksSection: View {
    @Environment(DeviceHub.self) private var hub
    @State private var quickURL = ""
    @State private var links: [SavedDeepLink] = []
    @State private var loaded = false
    @State private var selectedID: UUID?
    @State private var values: [String: String] = [:]
    @State private var showingAddForm = false
    @State private var newName = ""
    @State private var newTemplate = ""

    private let store = DeepLinkStore()

    var body: some View {
        SectionCard(title: "Deep links", systemImage: "link") {
            HStack(spacing: 6) {
                TextField("myapp://product/42?ref=home", text: $quickURL)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { open(quickURL) }
                Button("Open") { open(quickURL) }
                    .simDeckProminentButton()
                    .disabled(hub.isBusy || quickURL.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            if links.isEmpty {
                UnavailableNote("No saved links yet. Save one below to open it with one click.")
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(links) { link in
                        row(for: link)
                        if selectedID == link.id && !link.placeholders.isEmpty {
                            placeholderFields(for: link)
                        }
                    }
                }
            }

            DisclosureGroup("Save a link", isExpanded: $showingAddForm) {
                VStack(alignment: .leading, spacing: 6) {
                    TextField("Name, such as Product page", text: $newName)
                    TextField("Link, such as myapp://product/{id}", text: $newTemplate)
                        .onSubmit { addLink() }
                    UnavailableNote("Put {name} where a value goes; you fill it in each time you open the link.")
                    Button("Save") { addLink() }
                        .disabled(newTemplate.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .textFieldStyle(.roundedBorder)
                .padding(.top, 4)
            }
            .font(.callout)

            if hub.selectedDevice?.platform == .ios {
                UnavailableNote("iOS opens the link in whichever app handles it; the target app isn't used.")
            }
        }
        .onAppear {
            guard !loaded else { return }
            links = store.load()
            loaded = true
        }
    }

    private func row(for link: SavedDeepLink) -> some View {
        HStack(spacing: 6) {
            Button {
                select(link)
            } label: {
                VStack(alignment: .leading, spacing: 1) {
                    Text(link.name)
                        .lineLimit(1)
                    Text(link.template)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button("Open") {
                if link.placeholders.isEmpty {
                    open(link.template)
                } else {
                    select(link)
                }
            }
            .disabled(hub.isBusy)

            Button {
                delete(link)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .help("Delete this saved link")
        }
    }

    private func placeholderFields(for link: SavedDeepLink) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(link.placeholders, id: \.self) { name in
                TextField(name, text: binding(for: name))
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { openFilled(link) }
            }
            if let preview = try? DeepLinkTemplate.fill(link.template, values: values) {
                Text(preview)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }
            HStack {
                Spacer()
                Button("Cancel") { selectedID = nil }
                Button("Send") { openFilled(link) }
                    .disabled(hub.isBusy)
            }
        }
        .padding(.leading, 12)
        .padding(.bottom, 4)
    }

    private func binding(for name: String) -> Binding<String> {
        Binding(
            get: { values[name] ?? "" },
            set: { values[name] = $0 })
    }

    private func select(_ link: SavedDeepLink) {
        if selectedID == link.id {
            selectedID = nil
        } else {
            selectedID = link.id
            values = [:]
        }
    }

    private func openFilled(_ link: SavedDeepLink) {
        do {
            open(try DeepLinkTemplate.fill(link.template, values: values))
        } catch {
            hub.show(.failure(error.localizedDescription))
        }
    }

    private func open(_ raw: String) {
        let url: String
        do {
            url = try DeepLinkURL.validate(raw)
        } catch {
            hub.show(.failure(error.localizedDescription))
            return
        }
        let package = hub.targetApp.identifier(for: .android)
        hub.perform("Opening the link…") { device, controller in
            guard let opener = controller as? any DeepLinkCapable else {
                throw CommandError.unsupported("This device can't open links.")
            }
            try await opener.openDeepLink(url, on: device, package: device.platform == .android ? package : nil)
            AppSettings.defaults.set(url, forKey: ShortcutsDefaultsKey.lastDeepLink) // for the resend shortcut
            return "Opened \(url)"
        }
    }

    private func addLink() {
        let template: String
        do {
            template = try DeepLinkTemplate.validate(newTemplate)
        } catch {
            hub.show(.failure(error.localizedDescription))
            return
        }
        let trimmedName = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        let link = SavedDeepLink(name: trimmedName.isEmpty ? template : trimmedName, template: template)
        var updated = links
        updated.append(link)
        guard persist(updated) else { return }
        newName = ""
        newTemplate = ""
        hub.show(.success("Saved \(link.name)"))
    }

    private func delete(_ link: SavedDeepLink) {
        let updated = links.filter { $0.id != link.id }
        guard persist(updated) else { return }
        if selectedID == link.id { selectedID = nil }
    }

    /// Saves the list to disk and shows it. Returns false (and shows why) when saving failed.
    private func persist(_ updated: [SavedDeepLink]) -> Bool {
        do {
            try store.save(updated)
            links = updated
            return true
        } catch {
            hub.show(.failure("Couldn't save the links: \(error.localizedDescription)"))
            return false
        }
    }
}
#endif
