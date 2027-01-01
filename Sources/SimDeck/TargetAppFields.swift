#if os(macOS)
import SwiftUI
import SimDeckCore

/// Shared by the workspace, menu bar and device-specific panels.
struct TargetAppFields: View {
    enum Presentation { case chip, embedded }
    var presentation: Presentation = .chip
    @Environment(DeviceHub.self) private var hub
    @State private var fallback = DevicePlatform.ios

    var body: some View {
        let device = hub.selectedDevice
        VStack(spacing: 6) {
            if device == nil {
                Picker("Platform", selection: $fallback) {
                    ForEach(DevicePlatform.allCases, id: \.self) { Text($0.displayName) }
                }.labelsHidden().pickerStyle(.segmented)
            }
            TargetSelector(device: device, platform: device?.platform ?? fallback)
                .id(device?.id ?? fallback.rawValue)
        }
        .padding(presentation == .chip ? 8 : 0)
        .simDeckChipChrome(presentation == .chip)
    }
}

private struct TargetSelector: View {
    let device: Device?
    let platform: DevicePlatform
    @Environment(DeviceHub.self) private var hub
    @AppStorage private var target: String
    @AppStorage private var saved: Data
    @AppStorage private var lastChoice: Data
    @State private var presented = false
    @State private var installed: [AppChoice] = []
    @State private var loading = false
    @State private var failure: String?
    @State private var refresh = 0
    @State private var query = ""
    @State private var adding = false
    @State private var identifier = ""
    @State private var name = ""
    @FocusState private var focused: Field?
    private enum Field { case search, identifier }

    init(device: Device?, platform: DevicePlatform) {
        self.device = device
        self.platform = platform
        _target = AppStorage(wrappedValue: "", platform == .ios ? SettingsKey.iosBundleID : SettingsKey.androidPackage)
        _lastChoice = AppStorage(wrappedValue: Data(), "lastChoice." + (device?.id ?? platform.rawValue))
        _saved = AppStorage(wrappedValue: Data(), "manualTargets." + platform.rawValue)
    }

    private var catalog: TargetCatalog { TargetCatalog(saved: saved) }
    private var selected: String { target.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var kind: String { platform == .ios ? "Bundle ID" : "Package name" }
    private var manual: AppChoice? { try? AppChoice.manual(identifier, name: name, platform: platform) }

    var body: some View {
        let cached = try? JSONDecoder().decode(AppChoice.self, from: lastChoice)
        let choice =
            installed.first { $0.id == selected } ?? catalog.saved.first { $0.id == selected }
            ?? (cached?.id == selected ? cached : nil)
        Button {
            query = ""
            adding = false
            presented = true
        } label: {
            HStack(spacing: 9) {
                SimDeckSymbolBadge(systemImage: "app.dashed", color: selected.isEmpty ? .gray : .indigo, size: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(choice?.name.isEmpty == false ? "Target · \(choice?.name ?? "")" : "Target app")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text(selected.isEmpty ? "Choose an app or enter a \(kind.lowercased())" : selected)
                        .font(.caption).foregroundStyle(.secondary).truncationMode(.middle)
                }.lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: "chevron.up.chevron.down").font(.caption.bold()).foregroundStyle(.secondary)
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Search installed apps or add a \(kind.lowercased())")
        .popover(isPresented: $presented) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(adding ? "Add target" : "Target app").font(.headline)
                        Text(device?.name ?? platform.displayName).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if !adding && device != nil {
                        Button("Refresh apps", systemImage: "arrow.clockwise") { refresh += 1 }
                            .disabled(loading).help("Refresh installed apps")
                    }
                    Button("Close", systemImage: "xmark") { presented = false }
                }.labelStyle(.iconOnly).buttonStyle(.borderless)
                if adding { editor } else { browser }
            }
            .padding(15).frame(width: 358)
            .task(id: refresh) { await load() }
            .onAppear { focused = .search }
        }
    }

    private var browser: some View {
        let apps = installed.filter { $0.matches(query) }
        let savedApps = AppChoice.savedOnly(catalog.saved, installed: installed).filter { $0.matches(query) }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search name or \(kind.lowercased())", text: $query)
                    .textFieldStyle(.plain).focused($focused, equals: .search)
                    .onSubmit {
                        if let first = savedApps.first ?? apps.first { select(first) }
                    }
                if !query.isEmpty {
                    Button("Clear search", systemImage: "xmark.circle.fill") { query = "" }
                        .buttonStyle(.plain).labelStyle(.iconOnly)
                }
            }.padding(8).background(.quaternary, in: Capsule())
            if loading {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Looking for apps…")
                }
            } else if let failure {
                Text(failure).font(.caption).foregroundStyle(.secondary).lineLimit(3).help(failure)
            } else if platform == .android && !installed.isEmpty && installed.allSatisfy({ $0.name.isEmpty }) {
                Text("App labels unavailable. Search by package name.").font(.caption).foregroundStyle(.secondary)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 3) {
                    if !savedApps.isEmpty {
                        Text("Saved targets").font(.caption.bold()).foregroundStyle(.secondary)
                        ForEach(savedApps) { app in row(app, savedTarget: true) }
                    }
                    if !apps.isEmpty {
                        Text("Installed · \(apps.count)").font(.caption.bold()).foregroundStyle(.secondary)
                        ForEach(apps) { app in row(app, savedTarget: false) }
                    } else if savedApps.isEmpty && !loading {
                        Text(query.isEmpty ? "No installed apps to show" : "No matches")
                            .foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.top, 52)
                    }
                }.padding(.trailing, 4)
            }.frame(height: 252).id(query)
            Divider()
            HStack {
                Button("Add manually…", systemImage: "plus") {
                    identifier = query.trimmingCharacters(in: .whitespacesAndNewlines)
                    name = ""
                    adding = true
                    focused = .identifier
                }.simDeckButtonStyle()
                Spacer()
                if !selected.isEmpty {
                    Button("Clear target") {
                        target = ""
                        presented = false
                    }.buttonStyle(.link)
                }
            }
        }
    }

    private func row(_ app: AppChoice, savedTarget: Bool) -> some View {
        HStack {
            Button {
                select(app)
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(app.name.isEmpty ? (savedTarget ? "Manual target" : "Name unavailable") : app.name)
                            .font(.body.weight(.medium))
                        Text(app.id).font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.secondary).truncationMode(.middle)
                    }.lineLimit(1)
                    Spacer()
                    if selected == app.id { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) }
                }.padding(7).contentShape(Rectangle())
            }.buttonStyle(.plain).help(app.id)
            if savedTarget {
                Button("Remove saved target", systemImage: "minus.circle") {
                    var updated = catalog
                    updated.remove(app.id)
                    saved = updated.encoded
                    if selected == app.id { target = "" }
                }.labelStyle(.iconOnly).buttonStyle(.borderless).help("Remove saved target")
            }
        }.background(Color.accentColor.opacity(selected == app.id ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 10))
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Save a target even if the app isn’t installed.").foregroundStyle(.secondary)
            Text(kind).font(.callout.weight(.medium))
            TextField("com.example.app", text: $identifier).focused($focused, equals: .identifier)
            if !identifier.isEmpty && manual == nil {
                Text(platform == .ios ? "Enter a valid bundle ID." : "Use a package name like com.example.app.")
                    .foregroundStyle(.red).font(.caption)
            }
            TextField("Display name (optional)", text: $name)
            HStack {
                Button("Back") {
                    adding = false
                    focused = .search
                }
                Spacer()
                Button("Save and select") {
                    guard let manual else { return }
                    var updated = catalog
                    updated.save(manual)
                    saved = updated.encoded
                    select(manual)
                }.keyboardShortcut(.defaultAction).disabled(manual == nil).simDeckProminentButton()
            }
        }.textFieldStyle(.roundedBorder)
    }

    private func select(_ app: AppChoice) {
        lastChoice = (try? JSONEncoder().encode(app)) ?? Data()
        target = app.id
        presented = false
    }

    private func load() async {
        guard let device else { return }
        loading = true
        failure = nil
        do {
            let apps = try await TargetCatalog.load(device: device, hub: hub)
            guard !Task.isCancelled else { return }
            installed = apps
        } catch {
            guard !Task.isCancelled else { return }
            failure = error.localizedDescription
            installed = []
        }
        loading = false
    }
}
#endif
