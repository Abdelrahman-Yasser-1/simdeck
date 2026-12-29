#if os(macOS)
import Foundation
import Observation
import SimDeckCore

/// The app's state: which devices are running, which one is picked, and the
/// result of the last action. Feature sections call `perform` to run actions.
@MainActor
@Observable
final class DeviceHub {
    enum Status: Equatable {
        case working(String)
        case success(String)
        case failure(String)
    }

    private(set) var devices: [Device] = []
    private(set) var problems: [DevicePlatform: String] = [:]
    private(set) var status: Status?
    private(set) var isBusy = false
    private(set) var xcrunURL: URL?
    private(set) var adbURL: URL?

    var selectedDeviceID: String? {
        didSet { AppSettings.defaults.set(selectedDeviceID, forKey: SettingsKey.selectedDeviceID) }
    }

    var targetApp: TargetApp {
        TargetApp(
            iosBundleID: AppSettings.defaults.string(forKey: SettingsKey.iosBundleID) ?? "",
            androidPackage: AppSettings.defaults.string(forKey: SettingsKey.androidPackage) ?? "")
    }

    let runner: any CommandRunner = ProcessCommandRunner()
    private(set) var ios: IOSSimulatorController?
    private(set) var android: AndroidEmulatorController?
    private var pollTask: Task<Void, Never>?
    /// True for the sample hub used to render screenshots: it never polls or runs commands.
    private(set) var isPreview = false

    init() {
        selectedDeviceID = AppSettings.defaults.string(forKey: SettingsKey.selectedDeviceID)
        reloadTools()
    }

    var selectedDevice: Device? {
        devices.first { $0.id == selectedDeviceID }
    }

    func controller(for platform: DevicePlatform) -> (any DeviceController)? {
        switch platform {
        case .ios: return ios
        case .android: return android
        }
    }

    /// Finds xcrun and adb again, using any paths set in Settings.
    func reloadTools() {
        guard !isPreview else { return }
        let locator = ToolLocator()
        let newXcrun = locator.locateXcrunIfXcodeInstalled(
            override: AppSettings.defaults.string(forKey: SettingsKey.xcrunPath))
        let newAdb = locator.locateAdb(override: AppSettings.defaults.string(forKey: SettingsKey.adbPath))
        if newXcrun != xcrunURL || ios == nil {
            xcrunURL = newXcrun
            ios = newXcrun.map { IOSSimulatorController(runner: runner, xcrun: $0) }
        }
        if newAdb != adbURL || android == nil {
            adbURL = newAdb
            android = newAdb.map { AndroidEmulatorController(runner: runner, adb: $0) }
        }
    }

    /// Refreshes the device list every few seconds.
    func startPolling() {
        guard pollTask == nil, !isPreview else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(nanoseconds: 3_000_000_000)
            }
        }
    }

    func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    func refresh() async {
        guard !isPreview else { return }
        reloadTools()
        var controllers: [any DeviceController] = []
        var missing: [DevicePlatform: String] = [:]
        if let ios { controllers.append(ios) } else {
            missing[.ios] = "Xcode's command line tools weren't found. Install Xcode, or set the xcrun path in Settings."
        }
        if let android { controllers.append(android) } else {
            missing[.android] = "adb wasn't found. Install Android Studio's platform tools, or set the adb path in Settings."
        }
        let scan = await DeviceScanner.scan(controllers)
        devices = scan.devices
        problems = scan.problems.merging(missing) { current, _ in current }
        if selectedDevice == nil {
            selectedDeviceID = devices.first?.id
        }
    }

    /// Runs an action on the picked device and shows its result.
    /// Return a short message to show on success, or nil for "Done".
    func perform(
        _ label: String,
        _ work: @escaping @MainActor (Device, any DeviceController) async throws -> String?
    ) {
        guard let device = selectedDevice, let controller = controller(for: device.platform) else {
            setStatus(.failure("Pick a running simulator or emulator first."))
            return
        }
        isBusy = true
        setStatus(.working(label))
        Task {
            do {
                let message = try await work(device, controller)
                setStatus(.success(message ?? "Done"))
            } catch {
                setStatus(.failure(error.localizedDescription))
            }
            isBusy = false
        }
    }

    /// Shows a message without running anything, such as a validation error.
    func show(_ status: Status?) {
        setStatus(status)
    }

    /// Hides the status toast now, such as when its close button is pressed.
    func dismissStatus() {
        setStatus(nil)
    }

    private var statusClearTask: Task<Void, Never>?

    /// Shows a status and hides it by itself after a while: successes after 4 seconds,
    /// errors after 12 so there's time to read them. "Working…" stays until the action ends.
    private func setStatus(_ newStatus: Status?) {
        statusClearTask?.cancel()
        statusClearTask = nil
        status = newStatus
        let seconds: Double
        switch newStatus {
        case .success: seconds = 4
        case .failure: seconds = 12
        case .working, nil: return
        }
        statusClearTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self, self.status == newStatus else { return }
            self.status = nil
        }
    }
}
extension DeviceHub {
    /// A hub filled with sample devices, for rendering screenshots of the panel.
    /// It never polls or runs commands, so no simulator or emulator is needed.
    static func preview(devices: [Device], selected: String?, tools: (xcrun: URL?, adb: URL?)) -> DeviceHub {
        let hub = DeviceHub()
        hub.isPreview = true
        hub.stopPolling()
        hub.ios = nil
        hub.android = nil
        hub.xcrunURL = tools.xcrun
        hub.adbURL = tools.adb
        hub.devices = devices
        hub.problems = [:]
        hub.selectedDeviceID = selected
        return hub
    }

    /// Shows a status line in the sample hub.
    func previewStatus(_ status: Status?) {
        self.status = status
    }
}
#endif
