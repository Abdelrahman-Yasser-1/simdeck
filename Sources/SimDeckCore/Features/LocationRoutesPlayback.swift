import Foundation

/// Waits between location updates. Tests swap in one that doesn't really wait.
public protocol LocationRouteSleeper: Sendable {
    /// Waits, or throws `CancellationError` when the playback is stopped.
    func sleep(seconds: Double) async throws
}

/// Really waits, with `Task.sleep`.
public struct LocationRouteTaskSleeper: LocationRouteSleeper {
    public init() {}

    public func sleep(seconds: Double) async throws {
        guard seconds > 0 else { return }
        try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }
}

public enum LocationRoutePlaybackState: Equatable, Sendable {
    case playing
    /// Reached the last point.
    case finished
    /// Stopped by the user.
    case stopped
    /// Ended by a problem, in plain words.
    case failed(String)

    public var isPlaying: Bool { self == .playing }
}

/// A snapshot of where the playback is.
public struct LocationRouteProgress: Equatable, Sendable {
    public var state: LocationRoutePlaybackState
    public var point: LocationRoutePoint
    public var elapsedSeconds: Double
    public var totalSeconds: Double

    /// 0 at the start, 1 at the end.
    public var fraction: Double {
        guard totalSeconds > 0 else { return state == .playing ? 0 : 1 }
        return min(max(elapsedSeconds / totalSeconds, 0), 1)
    }
}

/// One route playing on one device. Read `progress`, or follow `updates`, and call `stop()` to end it.
/// Safe to share between tasks.
public final class LocationRoutePlayback: @unchecked Sendable {
    public let route: LocationRoute
    public let deviceName: String
    /// Every change of progress, ending when the playback ends. Meant for one reader.
    public let updates: AsyncStream<LocationRouteProgress>

    private let lock = NSLock()
    private var current: LocationRouteProgress
    private var task: Task<Void, Never>?
    private let continuation: AsyncStream<LocationRouteProgress>.Continuation
    private let stopDevice: @Sendable () async throws -> Void

    /// `stopDevice` runs when the user stops a route that is still playing, such as `simctl location clear`.
    public init(route: LocationRoute, deviceName: String, stopDevice: @escaping @Sendable () async throws -> Void) {
        self.route = route
        self.deviceName = deviceName
        self.stopDevice = stopDevice
        self.current = LocationRouteProgress(
            state: .playing,
            point: route.waypoints.first ?? LocationRoutePoint(latitude: 0, longitude: 0),
            elapsedSeconds: 0,
            totalSeconds: route.durationSeconds)
        let (stream, continuation) = AsyncStream.makeStream(
            of: LocationRouteProgress.self, bufferingPolicy: .bufferingNewest(8))
        self.updates = stream
        self.continuation = continuation
        continuation.yield(current)
    }

    public var progress: LocationRouteProgress { lock.withLock { current } }

    /// Runs the steps that move the device. Ending normally means the route is finished.
    func play(_ steps: @escaping @Sendable (LocationRoutePlayback) async throws -> Void) {
        let task = Task { [self] in
            do {
                try await steps(self)
                end(.finished, elapsed: route.durationSeconds, point: route.waypoints.last)
            } catch is CancellationError {
                end(.stopped)
            } catch {
                if Task.isCancelled {
                    end(.stopped)
                } else {
                    end(.failed(error.localizedDescription))
                }
            }
        }
        lock.withLock { self.task = task }
    }

    /// Records that the device reached `sample`.
    func report(_ sample: LocationRouteSample) {
        let snapshot: LocationRouteProgress? = lock.withLock {
            guard current.state == .playing else { return nil }
            current.point = sample.point
            current.elapsedSeconds = sample.time
            return current
        }
        if let snapshot { continuation.yield(snapshot) }
    }

    /// Stops moving the device. Does nothing more when the route already ended.
    public func stop() async throws {
        let (task, wasPlaying): (Task<Void, Never>?, Bool) = lock.withLock { (self.task, current.state == .playing) }
        task?.cancel()
        await task?.value
        // The steps may have ended on their own a moment before; only mark it stopped if not.
        end(.stopped)
        if wasPlaying {
            try await stopDevice()
        }
    }

    /// Waits until the playback ends, and returns how it ended.
    @discardableResult
    public func waitUntilDone() async -> LocationRouteProgress {
        let task = lock.withLock { self.task }
        await task?.value
        return progress
    }

    private func end(_ state: LocationRoutePlaybackState, elapsed: Double? = nil, point: LocationRoutePoint? = nil) {
        let snapshot: LocationRouteProgress? = lock.withLock {
            guard current.state == .playing else { return nil }
            current.state = state
            if let elapsed { current.elapsedSeconds = elapsed }
            if let point { current.point = point }
            return current
        }
        if let snapshot {
            continuation.yield(snapshot)
            continuation.finish()
        }
    }
}
