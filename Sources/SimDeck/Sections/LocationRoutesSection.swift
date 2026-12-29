#if os(macOS)
import AppKit
import SimDeckCore
import SwiftUI
import UniformTypeIdentifiers

/// Moves the picked device along a route, for map, ride and delivery apps.
@MainActor
struct LocationRoutesSection: View {
    @Environment(DeviceHub.self) private var hub
    @AppStorage("locationRouteSpeed") private var speed: LocationRouteSpeed = .car
    @State private var showAdd = false
    @State private var pasted = ""
    @State private var addMessage: String?

    private var model: LocationRoutesModel { LocationRoutesModel.shared }

    var body: some View {
        @Bindable var model = model
        SectionCard(title: "Route", systemImage: "point.topleft.down.to.point.bottomright.curvepath") {
            VStack(alignment: .leading, spacing: 6) {
                Picker("Route", selection: $model.selectedRouteID) {
                    ForEach(model.routes) { route in
                        Text(route.name).tag(Optional(route.id))
                    }
                }
                .pickerStyle(.menu)
                .disabled(model.isPlaying)

                Picker("Speed", selection: $speed) {
                    ForEach(LocationRouteSpeed.allCases) { option in
                        Text(option.label).tag(option)
                    }
                }
                .pickerStyle(.menu)
                .disabled(model.isPlaying)

                if let route = model.selectedRoute {
                    Text(summary(of: route.withSpeed(speed.metersPerSecond)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                HStack {
                    if model.isPlaying {
                        Button("Stop", role: .destructive) { stop() }
                    } else {
                        Button("Start") { start() }
                            .simDeckProminentButton()
                            .disabled(hub.isBusy || hub.selectedDevice == nil || model.selectedRoute == nil)
                    }
                    Spacer()
                    if let route = model.selectedRoute, !route.isBuiltIn, !model.isPlaying {
                        Button {
                            delete(route)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                        .help("Remove this route from the list")
                    }
                }

                if let progress = model.progress {
                    progressView(progress)
                }

                DisclosureGroup("Add a route", isExpanded: $showAdd) {
                    VStack(alignment: .leading, spacing: 6) {
                        TextField("Paste points, one \"latitude, longitude\" per line", text: $pasted, axis: .vertical)
                            .lineLimit(3...6)
                            .textFieldStyle(.roundedBorder)
                        HStack {
                            Button("Add Points") { addPasted() }
                                .disabled(pasted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            Button("Import GPX…") { importGPX() }
                        }
                        if let addMessage {
                            UnavailableNote(addMessage)
                        }
                    }
                    .padding(.top, 4)
                }
                .font(.callout)
            }
            .controlSize(.small)
        }
    }

    private func summary(of route: LocationRoute) -> String {
        "\(LocationRouteFormat.distance(route.totalDistanceMeters)), about "
            + "\(LocationRouteFormat.clock(route.durationSeconds)) at this speed"
    }

    private func progressView(_ progress: LocationRouteProgress) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ProgressView(value: progress.fraction)
            HStack(alignment: .top) {
                stateLabel(progress.state)
                Spacer()
                Text("\(LocationRouteFormat.clock(progress.elapsedSeconds)) / \(LocationRouteFormat.clock(progress.totalSeconds))")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .font(.caption)
        }
    }

    @ViewBuilder
    private func stateLabel(_ state: LocationRoutePlaybackState) -> some View {
        let name = model.playback?.deviceName ?? "The device"
        switch state {
        case .playing:
            Text("Moving \(name)")
        case .finished:
            Text("Arrived. \(name) stays at the last point.")
                .fixedSize(horizontal: false, vertical: true)
        case .stopped:
            Text("Stopped")
        case .failed(let message):
            Text(message)
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }

    // MARK: Actions

    private func start() {
        guard let route = model.selectedRoute?.withSpeed(speed.metersPerSecond) else { return }
        let model = model
        hub.perform("Starting the route…") { device, controller in
            guard let mover = controller as? any LocationRouteCapable else {
                throw CommandError.unsupported("This device can't follow a route.")
            }
            // One route at a time.
            try? await model.stop()
            let playback = try await mover.startRoute(route, on: device)
            model.attach(playback)
            return "Moving \(device.name) along \"\(route.name)\"."
        }
    }

    private func stop() {
        let model = model
        let hub = hub
        hub.show(.working("Stopping the route…"))
        Task { @MainActor in
            do {
                try await model.stop()
                hub.show(.success("Route stopped."))
            } catch {
                hub.show(.failure(error.localizedDescription))
            }
        }
    }

    private func delete(_ route: LocationRoute) {
        do {
            try model.delete(route)
            addMessage = nil
        } catch {
            addMessage = "Couldn't remove the route: \(error.localizedDescription)"
        }
    }

    private func addPasted() {
        do {
            let route = try LocationRouteImport.route(
                from: pasted, fallbackName: model.nextPastedName(), speedMetersPerSecond: speed.metersPerSecond)
            try model.add(route)
            pasted = ""
            addMessage = "Added \"\(route.name)\" with \(route.waypoints.count) points."
        } catch {
            addMessage = error.localizedDescription
        }
    }

    private func importGPX() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [UTType(filenameExtension: "gpx") ?? .xml, .xml]
        panel.prompt = "Import"
        NSApplication.shared.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            let route = try LocationRouteImport.route(
                from: String(decoding: data, as: UTF8.self),
                fallbackName: url.deletingPathExtension().lastPathComponent,
                speedMetersPerSecond: speed.metersPerSecond)
            try model.add(route)
            addMessage = "Imported \"\(route.name)\" with \(route.waypoints.count) points."
        } catch {
            addMessage = "Couldn't import \(url.lastPathComponent): \(error.localizedDescription)"
        }
    }
}
#endif
