import Foundation

/// Records a simulator's or emulator's screen to a video file.
public protocol RecordingCapable: DeviceController {
    /// Starts recording `device` into `url` (an `.mp4` file). Call `stop()` on the
    /// returned session to finish the file.
    func startRecording(on device: Device, to url: URL) async throws -> RecordingSession
}

public enum RecordingLimits {
    /// `screenrecord` stops by itself after this many seconds (Android's own maximum).
    public static let androidMaxSeconds = 180
}

/// Tells how many bytes a file has, or nil when it doesn't exist. Tests swap it out.
public typealias RecordingFileSize = @Sendable (URL) -> Int64?

public enum RecordingFiles {
    /// Reads the size from the real file system.
    public static let realFileSize: RecordingFileSize = { url in
        let fresh = URL(fileURLWithPath: url.path)
        guard let size = try? fresh.resourceValues(forKeys: [.fileSizeKey]).fileSize else { return nil }
        return Int64(size)
    }

    /// A readable file name such as `Recording Pixel 7 2026-12-29 at 14.05.33.mp4`.
    public static func fileName(
        deviceName: String, date: Date = Date(), timeZone: TimeZone = .current, fileExtension: String = "mp4"
    ) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let unsafe = CharacterSet(charactersIn: "/:\\").union(.newlines).union(.controlCharacters)
        let cleaned = deviceName.components(separatedBy: unsafe).joined(separator: "-")
            .trimmingCharacters(in: .whitespaces)
        let name = cleaned.isEmpty ? "Recording" : "Recording \(cleaned)"
        return "\(name) \(formatter.string(from: date)).\(fileExtension)"
    }
}

/// A recording in progress. It keeps going even if another device is picked in the app.
public final class RecordingSession: Sendable {
    public let device: Device
    /// Where the finished video is saved on this Mac.
    public let fileURL: URL
    public let startedAt: Date
    /// How long the device can record before it stops by itself, if it has a limit.
    public let maxDuration: TimeInterval?
    private let stopper: RecordingStopper

    init(
        device: Device, fileURL: URL, startedAt: Date = Date(), maxDuration: TimeInterval?,
        stop: @escaping @Sendable () async throws -> URL
    ) {
        self.device = device
        self.fileURL = fileURL
        self.startedAt = startedAt
        self.maxDuration = maxDuration
        self.stopper = RecordingStopper(action: stop)
    }

    /// Stops recording and returns the saved file. Calling it twice returns the same result.
    public func stop() async throws -> URL {
        try await stopper.stop()
    }
}

/// Makes sure the stop steps run only once.
actor RecordingStopper {
    private let action: @Sendable () async throws -> URL
    private var task: Task<URL, Error>?

    init(action: @escaping @Sendable () async throws -> URL) {
        self.action = action
    }

    func stop() async throws -> URL {
        if let task { return try await task.value }
        let action = self.action
        let newTask = Task { try await action() }
        task = newTask
        return try await newTask.value
    }
}

// MARK: - iOS

extension IOSSimulatorController: RecordingCapable {
    public func startRecording(on device: Device, to url: URL) async throws -> RecordingSession {
        try await startRecording(on: device, to: url, fileSize: RecordingFiles.realFileSize)
    }

    func startRecording(on device: Device, to url: URL, fileSize: @escaping RecordingFileSize) async throws -> RecordingSession {
        guard device.platform == .ios else {
            throw CommandError.invalidInput("\(device.name) isn't an iOS simulator.")
        }
        let command = simctl(["io", device.id, "recordVideo", "--codec=h264", "--force", url.path])
        let running = try runner.launch(command)
        return RecordingSession(device: device, fileURL: url, maxDuration: nil) {
            // simctl finishes writing the video when it gets Ctrl+C.
            running.interrupt()
            let result = await running.wait()
            guard let size = fileSize(url), size > 0 else {
                let output = CommandError.bestMessage(stderr: result.stderrText, stdout: result.stdoutText)
                let message = output.isEmpty
                    ? "The recording wasn't saved. Check that the simulator is still running and try again."
                    : "The recording wasn't saved: \(output)"
                throw CommandError.failed(command: command.description, exitCode: result.exitCode, message: message)
            }
            return url
        }
    }
}

// MARK: - Android

extension AndroidEmulatorController: RecordingCapable {
    public func startRecording(on device: Device, to url: URL) async throws -> RecordingSession {
        try await startRecording(
            on: device, to: url,
            remotePath: "/sdcard/simdeck-\(UUID().uuidString).mp4",
            fileSize: RecordingFiles.realFileSize)
    }

    /// `remotePath` is made by SimDeck (letters, digits and dashes only), so it is safe in the device shell.
    func startRecording(
        on device: Device, to url: URL, remotePath: String, fileSize: @escaping RecordingFileSize
    ) async throws -> RecordingSession {
        guard device.platform == .android else {
            throw CommandError.invalidInput("\(device.name) isn't an Android emulator.")
        }
        let serial = device.id
        let quotedRemote = AndroidShell.quote(remotePath)
        let command = shell(serial, "screenrecord --time-limit \(RecordingLimits.androidMaxSeconds) \(quotedRemote)")
        let running = try runner.launch(command)
        let runner = self.runner
        let pkill = shell(serial, "pkill -INT screenrecord")
        let pull = adb(serial, ["pull", remotePath, url.path])
        let remove = shell(serial, "rm -f \(quotedRemote)")
        return RecordingSession(
            device: device, fileURL: url, maxDuration: TimeInterval(RecordingLimits.androidMaxSeconds)
        ) {
            // Stop screenrecord on the device so it finishes the file. Interrupting the local
            // adb client alone can leave the file unfinished. pkill fails when the 3-minute
            // limit already ended the recording, which is fine.
            let killed = try? await runner.run(pkill)
            if killed?.succeeded != true {
                // pkill may be missing on very old images: stop the local client so we don't hang.
                running.interrupt()
            }
            let recorded = await running.wait()
            let pulled = try? await runner.run(pull)
            _ = try? await runner.run(remove)
            guard let pulled, pulled.succeeded, let size = fileSize(url), size > 0 else {
                let recordOutput = CommandError.bestMessage(stderr: recorded.stderrText, stdout: recorded.stdoutText)
                let pullOutput = pulled.map { CommandError.bestMessage(stderr: $0.stderrText, stdout: $0.stdoutText) } ?? ""
                let detail = [recordOutput, pullOutput].first { !$0.isEmpty }
                let message = detail.map { "The recording wasn't saved: \($0)" }
                    ?? "The recording wasn't saved. Check that the emulator is still running and try again."
                throw CommandError.failed(
                    command: command.description, exitCode: pulled?.exitCode ?? recorded.exitCode, message: message)
            }
            return url
        }
    }
}
