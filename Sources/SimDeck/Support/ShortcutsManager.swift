#if os(macOS)
import AppKit
import Carbon.HIToolbox
import Observation
import SimDeckCore

/// Owns SimDeck's global hot keys. Uses Carbon's `RegisterEventHotKey`, which works in
/// any app without the Accessibility permission (NSEvent global monitors would need it).
/// Only touched from the main thread.
@MainActor
@Observable
final class ShortcutsManager {
    static let shared = ShortcutsManager()

    private(set) var configuration: ShortcutsConfiguration
    private(set) var statuses: [ShortcutsAction: ShortcutsStatus] = [:]
    /// Set when Carbon wouldn't install the key handler at all; no shortcut can work then.
    private(set) var handlerProblem: String?

    @ObservationIgnored private weak var hub: DeviceHub?
    @ObservationIgnored private var hotKeyRefs: [EventHotKeyRef] = []
    @ObservationIgnored private var handlerRef: EventHandlerRef?
    @ObservationIgnored private var started = false

    private init() {
        configuration = ShortcutsConfiguration.decode(
            AppSettings.defaults.data(forKey: ShortcutsDefaultsKey.configuration))
    }

    /// Called once at launch. Later calls do nothing, so the first hub is the one kept.
    func start(hub: DeviceHub) {
        guard !started else { return }
        started = true
        self.hub = hub
        installHandler()
        registerAll()
    }

    func status(for action: ShortcutsAction) -> ShortcutsStatus {
        statuses[action] ?? .off
    }

    /// Saves a changed shortcut and registers the keys again.
    func update(_ binding: ShortcutsBinding) {
        var updated = configuration
        updated.update(binding)
        guard updated != configuration else { return }
        configuration = updated
        if let data = try? updated.encoded() {
            AppSettings.defaults.set(data, forKey: ShortcutsDefaultsKey.configuration)
        }
        registerAll()
    }

    /// Puts every shortcut back to ⌃⌥⌘ with S, R and L, turned on.
    func resetToDefaults() {
        configuration = .standard
        AppSettings.defaults.removeObject(forKey: ShortcutsDefaultsKey.configuration)
        registerAll()
    }

    // MARK: Carbon

    private func installHandler() {
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let result = InstallEventHandler(
            GetEventDispatcherTarget(), shortcutsHotKeyHandler, 1, &eventType, nil, &handlerRef)
        if result != OSStatus(noErr) {
            handlerProblem = "macOS wouldn't let SimDeck listen for shortcuts (error \(result))."
        }
    }

    private func registerAll() {
        for ref in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs = []

        var newStatuses: [ShortcutsAction: ShortcutsStatus] = [:]
        let conflicts = configuration.conflicts()
        let signature = OSType(ShortcutsCarbon.fourCharCode(ShortcutsCarbon.signature) ?? 0)
        for binding in configuration.bindings {
            if !binding.isEnabled {
                newStatuses[binding.action] = .off
            } else if let other = conflicts[binding.action] {
                newStatuses[binding.action] = .sameAs(other)
            } else if handlerRef == nil {
                newStatuses[binding.action] = .failed(-1)
            } else {
                let hotKeyID = EventHotKeyID(signature: signature, id: binding.action.hotKeyID)
                var ref: EventHotKeyRef?
                let result = RegisterEventHotKey(
                    binding.carbonKeyCode, binding.carbonModifiers, hotKeyID,
                    GetEventDispatcherTarget(), OptionBits(ShortcutsCarbon.exclusiveOption), &ref)
                if result == OSStatus(noErr), let ref {
                    hotKeyRefs.append(ref)
                    newStatuses[binding.action] = .registered
                } else {
                    // A success with no hot key back shouldn't happen; show it as a failure, not "Ready".
                    newStatuses[binding.action] = result == OSStatus(noErr) ? .failed(-1) : .fromRegistration(Int32(result))
                }
            }
        }
        statuses = newStatuses
    }

    // MARK: Presses

    /// Called on the main thread by the Carbon handler below.
    fileprivate func handlePress(hotKeyID: UInt32) {
        guard let action = ShortcutsAction(hotKeyID: hotKeyID) else { return }
        guard let hub else {
            NSSound.beep()
            return
        }
        ShortcutsRunner.run(action, binding: configuration.binding(for: action), hub: hub)
    }
}

/// Carbon calls this C function for every hot key press of this app. It captures nothing
/// and hands the press to the shared manager on the main actor.
private func shortcutsHotKeyHandler(
    _ nextHandler: EventHandlerCallRef?, _ event: EventRef?, _ userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let event else { return OSStatus(eventNotHandledErr) }
    var hotKeyID = EventHotKeyID()
    let result = GetEventParameter(
        event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
        nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
    guard result == OSStatus(noErr),
          hotKeyID.signature == OSType(ShortcutsCarbon.fourCharCode(ShortcutsCarbon.signature) ?? 0)
    else { return OSStatus(eventNotHandledErr) }
    let id = hotKeyID.id
    Task { @MainActor in
        ShortcutsManager.shared.handlePress(hotKeyID: id)
    }
    return OSStatus(noErr)
}
#endif
