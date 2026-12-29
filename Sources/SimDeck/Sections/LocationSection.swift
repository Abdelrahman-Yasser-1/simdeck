#if os(macOS)
import SimDeckCore
import SwiftUI

/// Moves the picked device to a saved place or to typed coordinates.
struct LocationSection: View {
    @Environment(DeviceHub.self) private var hub
    @State private var places: [SavedPlace] = []
    @State private var didLoad = false
    @State private var latitudeText = ""
    @State private var longitudeText = ""
    @State private var nameText = ""

    private var canRun: Bool { hub.selectedDevice != nil && !hub.isBusy }

    var body: some View {
        SectionCard(title: "Location", systemImage: "location") {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(places) { place in
                    HStack(spacing: 6) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(place.name).lineLimit(1)
                            Text(place.coordinateText)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 4)
                        Button("Set") {
                            setLocation(latitude: place.latitude, longitude: place.longitude, name: place.name)
                        }
                        .disabled(!canRun)
                    }
                    .contextMenu {
                        Button("Remove from list") { remove(place) }
                    }
                }
                if places.isEmpty {
                    UnavailableNote("No saved places. Type coordinates and a name below to add one.")
                }

                Divider()

                HStack(spacing: 6) {
                    TextField("Latitude", text: $latitudeText)
                        .onSubmit { splitPastedPair() }
                    TextField("Longitude", text: $longitudeText)
                    Button("Set") { setTypedLocation() }
                        .disabled(!canRun)
                }
                HStack(spacing: 6) {
                    TextField("Name, to save this place", text: $nameText)
                        .onSubmit { addPlace() }
                    Button("Save") { addPlace() }
                        .disabled(nameText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                if let device = hub.selectedDevice, let reason = LocationFeature.clearUnavailableReason(on: device) {
                    UnavailableNote(reason)
                } else {
                    Button("Clear location") { clearLocation() }
                        .disabled(!canRun)
                        .help("Go back to the simulator's own location")
                }
            }
            .textFieldStyle(.roundedBorder)
            .controlSize(.small)
        }
        .onAppear {
            guard !didLoad else { return }
            places = SavedPlace.load()
            didLoad = true
        }
    }

    // MARK: Actions

    private func setLocation(latitude: Double, longitude: Double, name: String) {
        hub.perform("Setting location…") { device, controller in
            guard let c = controller as? any LocationCapable else {
                throw CommandError.unsupported("This device can't change its location.")
            }
            try await c.setLocation(latitude: latitude, longitude: longitude, on: device)
            return "Location set to \(name)."
        }
    }

    private func setTypedLocation() {
        splitPastedPair()
        guard let point = typedCoordinates() else { return }
        let name = LocationFeature.format(point.latitude, digits: 4) + ", "
            + LocationFeature.format(point.longitude, digits: 4)
        setLocation(latitude: point.latitude, longitude: point.longitude, name: name)
    }

    private func clearLocation() {
        hub.perform("Clearing location…") { device, controller in
            guard let c = controller as? any LocationCapable else {
                throw CommandError.unsupported("This device can't change its location.")
            }
            try await c.clearLocation(on: device)
            return "Location cleared."
        }
    }

    private func addPlace() {
        let name = nameText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            hub.show(.failure("Give the place a name to save it."))
            return
        }
        splitPastedPair()
        guard let point = typedCoordinates() else { return }
        places.append(SavedPlace(name: name, latitude: point.latitude, longitude: point.longitude))
        if save() {
            nameText = ""
            hub.show(.success("Saved \(name)."))
        }
    }

    private func remove(_ place: SavedPlace) {
        places.removeAll { $0.id == place.id }
        _ = save()
    }

    // MARK: Helpers

    /// Lets someone paste `30.0444, 31.2357` from a maps app into the latitude field.
    private func splitPastedPair() {
        guard let pair = LocationFeature.parsePair(latitudeText) else { return }
        latitudeText = LocationFeature.format(pair.latitude)
        longitudeText = LocationFeature.format(pair.longitude)
    }

    /// The typed coordinates, or nil after showing what's wrong.
    private func typedCoordinates() -> (latitude: Double, longitude: Double)? {
        guard let latitude = LocationFeature.parseNumber(latitudeText),
              let longitude = LocationFeature.parseNumber(longitudeText) else {
            hub.show(.failure("Type a latitude and a longitude as numbers, such as 30.0444 and 31.2357."))
            return nil
        }
        do {
            try LocationFeature.validate(latitude: latitude, longitude: longitude)
        } catch {
            hub.show(.failure(error.localizedDescription))
            return nil
        }
        return (latitude, longitude)
    }

    private func save() -> Bool {
        do {
            try SavedPlace.store.save(places)
            return true
        } catch {
            hub.show(.failure("Couldn't save the places list: \(error.localizedDescription)"))
            return false
        }
    }
}
#endif
