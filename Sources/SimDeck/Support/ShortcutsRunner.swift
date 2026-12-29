#if os(macOS)
import AppKit
import SimDeckCore

/// What each global shortcut does. Uses the same core calls, save folder, clipboard
/// setting and recording model as the Screenshot, Recording and Deep links cards, and
/// reports through the hub's status line. Beeps when a shortcut can't do its job.
@MainActor
enum ShortcutsRunner {
    static func run(_ action: ShortcutsAction, binding: ShortcutsBinding, hub: DeviceHub) {
        Task { @MainActor in
            // Stopping a running recording doesn't need a picked device.
            let recording = RecordingSectionModel.shared
            if action == .recordToggle, recording.session != nil || recording.isStopping {
                Self.toggleRecording(hub: hub, binding: binding)
                return
            }
            // The device list only starts refreshing once the panel has been opened,
            // so look for devices now if none are known yet.
            if hub.selectedDevice == nil {
                await hub.refresh()
            }
            guard hub.selectedDevice != nil else {
                Self.fail(hub, "\(binding.displayString): no simulator or emulator is running.")
                return
            }
            switch action {
            case .screenshot:
                guard !hub.isBusy else { return Self.busy(hub, binding) }
                Self.takeScreenshot(hub: hub)
            case .recordToggle:
                Self.toggleRecording(hub: hub, binding: binding)
            case .lastDeepLink:
                guard !hub.isBusy else { return Self.busy(hub, binding) }
                Self.resendLastLink(hub: hub)
            }
        }
    }

    // MARK: Screenshot

    private static func takeScreenshot(hub: DeviceHub) {
        // Same setting and default as the Screenshot card's "Copy to clipboard".
        let copy = AppSettings.defaults.object(forKey: "screenshotCopyToClipboard") as? Bool ?? true
        performBeepingOnFailure(hub, "Taking a screenshot…") { device, controller in
            guard let capable = controller as? any ScreenshotCapable else {
                throw CommandError.unsupported("This device can't take screenshots.")
            }
            let folder = try AppSettings.ensuredSaveFolder()
            let name = ScreenshotNaming.fileName(deviceName: device.name, date: Date())
            let url = ScreenshotNaming.uniqueURL(in: folder, fileName: name)
            try await capable.takeScreenshot(on: device, to: url)
            guard copy else { return "Saved \(url.lastPathComponent)" }
            if ScreenshotClipboard.copy(fileAt: url) {
                return "Saved \(url.lastPathComponent) and copied it"
            }
            return "Saved \(url.lastPathComponent), but couldn't copy it to the clipboard"
        }
    }

    // MARK: Recording

    private static func toggleRecording(hub: DeviceHub, binding: ShortcutsBinding) {
        let model = RecordingSectionModel.shared
        if model.isStopping {
            return busy(hub, binding)
        }
        if let session = model.session {
            stopRecording(session, model: model, hub: hub)
            return
        }
        guard !hub.isBusy else { return busy(hub, binding) }
        let keys = binding.displayString
        performBeepingOnFailure(hub, "Starting the recording…") { device, controller in
            guard let recorder = controller as? any RecordingCapable else {
                throw CommandError.unsupported("This device can't record its screen.")
            }
            let folder = try AppSettings.ensuredSaveFolder()
            let url = folder.appendingPathComponent(RecordingFiles.fileName(deviceName: device.name))
            let session = try await recorder.startRecording(on: device, to: url)
            model.session = session
            model.lastRecording = nil
            return "Recording \(device.name). Press \(keys) again to stop."
        }
    }

    /// Same steps as the Recording card's Stop button.
    private static func stopRecording(_ session: RecordingSession, model: RecordingSectionModel, hub: DeviceHub) {
        model.isStopping = true
        hub.show(.working("Saving the recording…"))
        Task { @MainActor in
            do {
                let url = try await session.stop()
                model.lastRecording = url
                hub.show(.success("Saved \(url.lastPathComponent)"))
            } catch {
                NSSound.beep()
                hub.show(.failure(error.localizedDescription))
            }
            model.session = nil
            model.isStopping = false
        }
    }

    // MARK: Last deep link

    private static func resendLastLink(hub: DeviceHub) {
        let url: String
        do {
            url = try ShortcutsLastLink.validated(AppSettings.defaults.string(forKey: ShortcutsDefaultsKey.lastDeepLink))
        } catch {
            fail(hub, error.localizedDescription)
            return
        }
        let package = hub.targetApp.identifier(for: .android)
        performBeepingOnFailure(hub, "Opening the link…") { device, controller in
            guard let opener = controller as? any DeepLinkCapable else {
                throw CommandError.unsupported("This device can't open links.")
            }
            try await opener.openDeepLink(url, on: device, package: device.platform == .android ? package : nil)
            return "Opened \(url)"
        }
    }

    // MARK: Helpers

    private static func performBeepingOnFailure(
        _ hub: DeviceHub,
        _ label: String,
        _ work: @escaping @MainActor (Device, any DeviceController) async throws -> String?
    ) {
        hub.perform(label) { device, controller in
            do {
                return try await work(device, controller)
            } catch {
                NSSound.beep()
                throw error
            }
        }
    }

    private static func busy(_ hub: DeviceHub, _ binding: ShortcutsBinding) {
        fail(hub, "\(binding.displayString): SimDeck is still busy with the last action. Try again in a moment.")
    }

    private static func fail(_ hub: DeviceHub, _ message: String) {
        NSSound.beep()
        hub.show(.failure(message))
    }
}
#endif
