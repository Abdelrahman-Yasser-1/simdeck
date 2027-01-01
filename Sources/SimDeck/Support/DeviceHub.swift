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

    /// The hub this one is pinned under, for a device's own window. A pinned hub shares
    /// the parent's device list, tools and controllers (so nothing polls twice) but keeps
    /// its own device, status and busy flag, so its window can't act on another device.
    let parent: DeviceHub?
    /// Pinned hubs made from this hub, one per device ID, so a window that is closed and
    /// opened again gets the same one back (with any action still running).
    @ObservationIgnored private var pinnedHubs: [String: DeviceHub] = [:]

    private var ownDevices: [Device] = []
    private var ownProblems: [DevicePlatform: String] = [:]
    private var ownXcrunURL: URL?
    private var ownAdbURL: URL?
    private var ownIOS: IOSSimulatorController?
    private var ownAndroid: AndroidEmulatorController?
    private var ownHasScanned = false
    private var ownIsPreview = false
    private var storedSelectedDeviceID: String?

    private(set) var status: Status?
    private(set) var isBusy = false

    var devices: [Device] { parent?.devices ?? ownDevices }
    var problems: [DevicePlatform: String] { parent?.problems ?? ownProblems }
    var xcrunURL: URL? { parent?.xcrunURL ?? ownXcrunURL }
    var adbURL: URL? { parent?.adbURL ?? ownAdbURL }
    var ios: IOSSimulatorController? { parent?.ios ?? ownIOS }
    var android: AndroidEmulatorController? { parent?.android ?? ownAndroid }
    /// True once the device list has been read at least once.
    var hasScanned: Bool { parent?.hasScanned ?? ownHasScanned }
    /// True for the sample hub used to render screenshots: it never polls or runs commands.
    var isPreview: Bool { parent?.isPreview ?? ownIsPreview }
    /// True for a hub pinned to one device (a device's own window).
    var isPinned: Bool { parent != nil }

    /// The device actions go to. A pinned hub ignores changes: its device is fixed.
    var selectedDeviceID: String? {
        get { storedSelectedDeviceID }
        set {
            guard parent == nil else { return }
            storedSelectedDeviceID = newValue
            AppSettings.defaults.set(newValue, forKey: SettingsKey.selectedDeviceID)
        }
    }

    var targetApp: TargetApp {
        TargetApp(
            iosBundleID: AppSettings.defaults.string(forKey: SettingsKey.iosBundleID) ?? "",
            androidPackage: AppSettings.defaults.string(forKey: SettingsKey.androidPackage) ?? "")
    }

    var requestedSection: FeatureSectionID?
    var historyPage: HistoryPage?
    var captureFiles: [String: URL] = [:]
    var workspace: DeviceHub { parent ?? self }
    private let ownTraffic = TrafficStore()
    var traffic: TrafficStore { parent?.traffic ?? ownTraffic }
    private var focusTask: Task<Void, Never>?
    let runner: any CommandRunner = ProcessCommandRunner()
    private var pollTask: Task<Void, Never>?

    init() {
        parent = nil
        storedSelectedDeviceID = AppSettings.defaults.string(forKey: SettingsKey.selectedDeviceID)
        reloadTools()
    }

    private init(pinnedTo deviceID: String, parent: DeviceHub) {
        self.parent = parent
        storedSelectedDeviceID = deviceID
    }

    /// A hub pinned to one device, for that device's own window: same devices, tools and
    /// controllers as `parent`, with its own status. Asking twice for the same device
    /// gives the same hub.
    static func pinned(to deviceID: String, parent: DeviceHub) -> DeviceHub {
        let root = parent.parent ?? parent
        if let existing = root.pinnedHubs[deviceID] { return existing }
        let hub = DeviceHub(pinnedTo: deviceID, parent: root)
        root.pinnedHubs[deviceID] = hub
        return hub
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
        if let parent { return parent.reloadTools() }
        guard !isPreview else { return }
        let locator = ToolLocator()
        let newXcrun = locator.locateXcrunIfXcodeInstalled(
            override: AppSettings.defaults.string(forKey: SettingsKey.xcrunPath))
        let newAdb = locator.locateAdb(override: AppSettings.defaults.string(forKey: SettingsKey.adbPath))
        if newXcrun != ownXcrunURL || ownIOS == nil {
            ownXcrunURL = newXcrun
            ownIOS = newXcrun.map { IOSSimulatorController(runner: runner, xcrun: $0) }
        }
        if newAdb != ownAdbURL || ownAndroid == nil {
            ownAdbURL = newAdb
            ownAndroid = newAdb.map { AndroidEmulatorController(runner: runner, adb: $0) }
        }
    }

    /// Refreshes the device list every few seconds. A pinned hub asks its parent.
    func startPolling() {
        if let parent { return parent.startPolling() }
        guard pollTask == nil, !isPreview else { return }
        focusTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(450))
                guard let self, !Task.isCancelled else { return }
                if !isBusy, devices.count > 1,
                   AppSettings.defaults.object(forKey: "followActiveDevice") as? Bool ?? true,
                   let active = PanelFrameSource.focusedDevice(in: devices),
                   active.id != selectedDeviceID {
                    selectedDeviceID = active.id
                }
            }
        }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(nanoseconds: 3_000_000_000)
            }
        }
    }

    func stopPolling() {
        focusTask?.cancel()
        pollTask?.cancel()
        pollTask = nil
    }

    func refresh() async {
        if let parent { return await parent.refresh() }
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
        ownDevices = scan.devices
        ownProblems = scan.problems.merging(missing) { current, _ in current }
        ownHasScanned = true
        if selectedDevice == nil {
            selectedDeviceID = devices.first?.id
        }
    }

    /// Runs an action on the picked device (a pinned hub: its own device) and shows its result.
    /// Return a short message to show on success, or nil for "Done".
    func perform(
        _ label: String,
        _ work: @escaping @MainActor (Device, any DeviceController) async throws -> String?
    ) {
        guard let device = selectedDevice, let controller = controller(for: device.platform) else {
            setStatus(.failure(isPinned
                ? "This device isn't running any more."
                : "Pick a running simulator or emulator first."))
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
        hub.ownIsPreview = true
        hub.stopPolling()
        hub.ownIOS = nil
        hub.ownAndroid = nil
        hub.ownXcrunURL = tools.xcrun
        hub.ownAdbURL = tools.adb
        hub.ownDevices = devices
        hub.ownProblems = [:]
        hub.ownHasScanned = true
        hub.selectedDeviceID = selected
        return hub
    }

    /// Shows a status line in the sample hub.
    func previewStatus(_ status: Status?) {
        self.status = status
    }
}
#endif
