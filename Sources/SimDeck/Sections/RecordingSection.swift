#if os(macOS)
import AppKit
import Observation
import SimDeckCore
import SwiftUI

/// Keeps the recording alive even if the panel's views are rebuilt while it runs.
/// Only touched from the main thread (views and `hub.perform`).
@Observable
final class RecordingSectionModel {
    static let shared = RecordingSectionModel()

    var session: RecordingSession?
    var isStopping = false
    var lastRecording: URL?
    var isMakingGIF = false
}

/// Records the screen of the picked device to an .mp4 in the save folder.
struct RecordingSection: View {
    @Environment(DeviceHub.self) private var hub
    @State private var model = RecordingSectionModel.shared

    /// On Android, warn this many seconds in, before the 3-minute limit.
    private let androidWarningSeconds: TimeInterval = 150

    var body: some View {
        SectionCard(title: "Screen recording", systemImage: "record.circle") {
            if let session = model.session {
                recordingView(session)
            } else {
                idleView
            }
            if let last = model.lastRecording, model.session == nil {
                savedView(last)
            }
        }
    }

    // MARK: Idle

    @ViewBuilder
    private var idleView: some View {
        Button {
            start()
        } label: {
            Label("Start recording", systemImage: "record.circle")
        }
        .simDeckProminentButton()
        .disabled(hub.isBusy || hub.selectedDevice == nil || model.isStopping)
        if let device = hub.selectedDevice {
            UnavailableNote(platformNote(for: device.platform))
        }
    }

    private func platformNote(for platform: DevicePlatform) -> String {
        switch platform {
        case .android:
            return "Android recordings stop at 3 minutes and have no sound."
        case .ios:
            return "Simulator recordings have no sound."
        }
    }

    // MARK: Recording

    @ViewBuilder
    private func recordingView(_ session: RecordingSession) -> some View {
        TimelineView(.periodic(from: session.startedAt, by: 1)) { context in
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Image(systemName: "circle.fill")
                        .foregroundStyle(.red)
                        .font(.caption)
                    Text(Self.clock(Self.elapsed(session, at: context.date)))
                        .font(.body.monospacedDigit())
                    Text(session.device.name)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer()
                    Button {
                        stop(session)
                    } label: {
                        Label("Stop", systemImage: "stop.fill")
                    }
                    .disabled(model.isStopping)
                }
                limitNote(session: session, elapsed: Self.elapsed(session, at: context.date))
            }
        }
        if session.device.id != hub.selectedDeviceID {
            UnavailableNote("Still recording \(session.device.name), not the device picked above.")
        }
    }

    @ViewBuilder
    private func limitNote(session: RecordingSession, elapsed: TimeInterval) -> some View {
        if let limit = session.maxDuration {
            if elapsed >= limit {
                warning("The recording stopped at 3 minutes. Press Stop to save it.")
            } else if elapsed >= androidWarningSeconds {
                warning("Stops by itself in \(Int(limit - elapsed)) seconds (Android's 3-minute limit).")
            } else {
                UnavailableNote("Android recordings stop at 3 minutes and have no sound.")
            }
        }
    }

    private func warning(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle")
            .font(.caption)
            .foregroundStyle(.orange)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Saved

    @ViewBuilder
    private func savedView(_ url: URL) -> some View {
        Text(url.lastPathComponent)
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.middle)
        HStack {
            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
            Button {
                makeGIF(from: url)
            } label: {
                Text(model.isMakingGIF ? "Making GIF…" : "Make GIF")
            }
            .disabled(model.isMakingGIF)
        }
    }

    // MARK: Actions

    private func start() {
        let model = self.model
        hub.perform("Starting the recording…") { device, controller in
            guard let recorder = controller as? any RecordingCapable else {
                throw CommandError.unsupported("This device can't record its screen.")
            }
            let folder = try AppSettings.ensuredSaveFolder()
            let url = folder.appendingPathComponent(RecordingFiles.fileName(deviceName: device.name))
            let session = try await recorder.startRecording(on: device, to: url)
            model.session = session
            model.lastRecording = nil
            return "Recording \(device.name)"
        }
    }

    private func stop(_ session: RecordingSession) {
        let model = self.model
        let hub = self.hub
        model.isStopping = true
        hub.show(.working("Saving the recording…"))
        Task { @MainActor in
            do {
                let url = try await session.stop()
                model.lastRecording = url
                hub.show(.success("Saved \(url.lastPathComponent)"))
            } catch {
                hub.show(.failure(error.localizedDescription))
            }
            model.session = nil
            model.isStopping = false
        }
    }

    private func makeGIF(from url: URL) {
        let model = self.model
        let hub = self.hub
        model.isMakingGIF = true
        hub.show(.working("Making a GIF…"))
        Task { @MainActor in
            do {
                let gif = try await RecordingGIFExporter.makeGIF(from: url)
                hub.show(.success("Saved \(gif.lastPathComponent)"))
                NSWorkspace.shared.activateFileViewerSelecting([gif])
            } catch {
                hub.show(.failure(error.localizedDescription))
            }
            model.isMakingGIF = false
        }
    }

    private static func elapsed(_ session: RecordingSession, at date: Date) -> TimeInterval {
        max(0, date.timeIntervalSince(session.startedAt))
    }

    /// 75 seconds becomes "1:15".
    private static func clock(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
#endif
