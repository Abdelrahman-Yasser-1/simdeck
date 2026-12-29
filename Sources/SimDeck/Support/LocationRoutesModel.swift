#if os(macOS)
import Foundation
import Observation
import SimDeckCore

/// Keeps the playing route and the route list for the Route card. It lives for the whole app,
/// so a route keeps playing (and keeps its progress) after the menu window closes.
@MainActor
@Observable
final class LocationRoutesModel {
    static let shared = LocationRoutesModel()

    private static let selectedRouteKey = "locationRouteSelectedID"

    private(set) var routes: [LocationRoute]
    var selectedRouteID: UUID? {
        didSet { AppSettings.defaults.set(selectedRouteID?.uuidString, forKey: Self.selectedRouteKey) }
    }
    private(set) var playback: LocationRoutePlayback?
    private(set) var progress: LocationRouteProgress?
    private var followTask: Task<Void, Never>?

    private init() {
        routes = LocationRoute.all()
        let saved = AppSettings.defaults.string(forKey: Self.selectedRouteKey).flatMap(UUID.init(uuidString:))
        selectedRouteID = routes.contains { $0.id == saved } ? saved : routes.first?.id
    }

    var selectedRoute: LocationRoute? {
        routes.first { $0.id == selectedRouteID } ?? routes.first
    }

    var isPlaying: Bool { progress?.state.isPlaying == true }

    /// Shows and follows a playback that just started.
    func attach(_ playback: LocationRoutePlayback) {
        followTask?.cancel()
        self.playback = playback
        progress = playback.progress
        followTask = Task { @MainActor [weak self] in
            for await update in playback.updates {
                guard let self, self.playback === playback else { return }
                self.progress = update
            }
        }
    }

    /// Stops the playing route, if any, on whichever device it plays on.
    func stop() async throws {
        guard let playback, playback.progress.state.isPlaying else { return }
        defer { progress = playback.progress }
        try await playback.stop()
    }

    /// Saves a route the user added and picks it.
    func add(_ route: LocationRoute) throws {
        let store = LocationRoute.store
        try store.save(store.load(default: []) + [route])
        routes = LocationRoute.all(from: store)
        selectedRouteID = route.id
    }

    /// Removes a route the user added. Built-in routes stay.
    func delete(_ route: LocationRoute) throws {
        guard !route.isBuiltIn else { return }
        let store = LocationRoute.store
        try store.save(store.load(default: []).filter { $0.id != route.id })
        routes = LocationRoute.all(from: store)
        if selectedRouteID == route.id { selectedRouteID = routes.first?.id }
    }

    /// A name for pasted points, such as "My route 2".
    func nextPastedName() -> String {
        let custom = routes.filter { !$0.isBuiltIn }.count
        return "My route \(custom + 1)"
    }
}
#endif
