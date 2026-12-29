#if os(macOS)
import SimDeckCore
import SwiftUI

/// Saves an Android emulator's whole state and brings it back later, such as before a risky test.
/// iOS simulators have no snapshot command, so they get a short explanation instead.
@MainActor
struct SnapshotsSection: View {
    @Environment(DeviceHub.self) private var hub
    @State private var snapshots: [SnapshotEntry] = []
    /// The device the list belongs to, so a list never shows for another device.
    @State private var listedDeviceID: String?
    @State private var listProblem: String?
    @State private var isListing = false
    @State private var newName = SnapshotsSupport.defaultName()
    @State private var pendingDelete: SnapshotEntry?
    @State private var confirmingOverwrite = false

    var body: some View {
        SectionCard(title: "Snapshots", systemImage: "clock.arrow.circlepath") {
            switch hub.selectedDevice?.platform {
            case .android?:
                androidControls
            case .ios?:
                UnavailableNote(SnapshotsSupport.iosUnavailableReason)
            case nil:
                UnavailableNote("Pick a running simulator or emulator first.")
            }
        }
        .onAppear { reloadList() }
        .onChange(of: hub.selectedDeviceID) { _, _ in
            snapshots = []
            listedDeviceID = nil
            listProblem = nil
            reloadList()
        }
    }

    private var shownSnapshots: [SnapshotEntry] {
        listedDeviceID == hub.selectedDeviceID ? snapshots : []
    }

    private var androidControls: some View {
        VStack(alignment: .leading, spacing: 6) {
            UnavailableNote("Save this emulator's whole state, then load it later to go back, such as before a risky test.")

            HStack(spacing: 6) {
                TextField("Snapshot name", text: $newName)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(saveTapped)
                Button("Save snapshot", action: saveTapped)
                    .simDeckProminentButton()
            }
            .confirmationDialog(
                "Replace the snapshot \"\(newName.trimmingCharacters(in: .whitespacesAndNewlines))\"?",
                isPresented: $confirmingOverwrite,
                titleVisibility: .visible
            ) {
                Button("Replace Snapshot", role: .destructive) { save() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("A snapshot with this name already exists. Saving replaces it with the emulator's state right now.")
            }

            HStack(spacing: 6) {
                Text(listTitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if isListing {
                    ProgressView().controlSize(.mini)
                }
                Spacer()
                Button {
                    reloadList()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .help("Refresh the snapshot list")
            }

            if let listProblem {
                UnavailableNote(listProblem)
            }

            VStack(alignment: .leading, spacing: 4) {
                ForEach(shownSnapshots) { snapshot in
                    row(for: snapshot)
                }
            }
            .confirmationDialog(
                "Delete the snapshot \"\(pendingDelete?.name ?? "")\"?",
                isPresented: deleteDialogShown,
                titleVisibility: .visible,
                presenting: pendingDelete
            ) { snapshot in
                Button("Delete Snapshot", role: .destructive) { delete(snapshot) }
                Button("Cancel", role: .cancel) {}
            } message: { snapshot in
                Text(snapshot.isQuickBoot
                    ? "This is the emulator's Quick Boot snapshot. Without it, the next start is a slower cold boot. This can't be undone."
                    : "This can't be undone.")
            }
        }
        .controlSize(.small)
        .disabled(hub.isBusy)
    }

    private var listTitle: String {
        if listedDeviceID != hub.selectedDeviceID { return "Saved snapshots" }
        return shownSnapshots.isEmpty ? "No saved snapshots yet." : "Saved snapshots"
    }

    private func row(for snapshot: SnapshotEntry) -> some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                Text(snapshot.name)
                    .font(.callout)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let line = details(of: snapshot) {
                    Text(line)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            Button("Load") { load(snapshot) }
                .help("Puts the emulator back to this saved state. Anything done since then is lost.")
            Button {
                pendingDelete = snapshot
            } label: {
                Image(systemName: "trash")
            }
            .help("Delete this snapshot")
        }
    }

    private func details(of snapshot: SnapshotEntry) -> String? {
        var parts: [String] = []
        if snapshot.isQuickBoot { parts.append("Quick Boot") }
        if let date = snapshot.date { parts.append(date) }
        if let size = snapshot.size { parts.append(size) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var deleteDialogShown: Binding<Bool> {
        Binding(
            get: { pendingDelete != nil },
            set: { shown in if !shown { pendingDelete = nil } })
    }

    // MARK: Actions

    /// Reads the list without touching the panel's status line, so it can run whenever the device changes.
    private func reloadList() {
        guard let device = hub.selectedDevice, device.platform == .android,
              let capable = hub.controller(for: device.platform) as? any SnapshotsCapable else { return }
        isListing = true
        Task { @MainActor in
            do {
                let list = try await capable.listSnapshots(on: device)
                if hub.selectedDeviceID == device.id {
                    snapshots = list
                    listedDeviceID = device.id
                    listProblem = nil
                }
            } catch {
                if hub.selectedDeviceID == device.id {
                    listProblem = "Couldn't read the snapshots: \(error.localizedDescription)"
                }
            }
            isListing = false
        }
    }

    private func saveTapped() {
        let name: String
        do {
            name = try SnapshotsSupport.validatedName(newName)
        } catch {
            hub.show(.failure(error.localizedDescription))
            return
        }
        if shownSnapshots.contains(where: { $0.name == name }) {
            confirmingOverwrite = true
        } else {
            save()
        }
    }

    private func save() {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        hub.perform("Saving snapshot \"\(name)\"…") { device, controller in
            try await Self.capable(controller).saveSnapshot(named: name, on: device)
            newName = SnapshotsSupport.defaultName()
            reloadList()
            return "Saved snapshot \"\(name)\"."
        }
    }

    private func load(_ snapshot: SnapshotEntry) {
        let name = snapshot.name
        hub.perform("Loading snapshot \"\(name)\"…") { device, controller in
            try await Self.capable(controller).loadSnapshot(named: name, on: device)
            return "Loaded snapshot \"\(name)\"."
        }
    }

    private func delete(_ snapshot: SnapshotEntry) {
        pendingDelete = nil
        let name = snapshot.name
        hub.perform("Deleting snapshot \"\(name)\"…") { device, controller in
            // The dialog above is the confirmation, including for the Quick Boot snapshot.
            try await Self.capable(controller).deleteSnapshot(named: name, on: device, allowQuickBoot: true)
            snapshots.removeAll { $0.name == name }
            reloadList()
            return "Deleted snapshot \"\(name)\"."
        }
    }

    private static func capable(_ controller: any DeviceController) throws -> any SnapshotsCapable {
        guard let capable = controller as? any SnapshotsCapable else {
            throw CommandError.unsupported("Snapshots aren't available for this device.")
        }
        return capable
    }
}
#endif
