#if os(macOS)
import AppKit
import Observation
import SimDeckCore

@MainActor @Observable final class NetworkMonitor {
    enum Scope: String, CaseIterable {
        case network = "Network"
        case logs = "Logs"
        case all = "All"
    }

    let target: NetworkSession.Target
    private(set) var session: NetworkSession?
    private(set) var error: String?
    private var pending: UUID?
    private var capture: Task<Void, Never>?
    private var receiver: ConnectReceiver?
    private(set) var setupCode: String?
    private(set) var paired = false
    private var generation: UUID?
    private(set) var fromDiagnostics = false
    private(set) var waiting = false
    var monitoring: Bool { generation != nil }
    var selection: UUID?
    var scope = Scope.network
    var query = ""

    init(target: NetworkSession.Target) { self.target = target }

    var importing: Bool { pending != nil }
    var recent: [NetworkSession.Event] {
        Array((session?.events ?? []).lazy.filter(\.isRequest).prefix(3))
    }

    var visible: [NetworkSession.Event] {
        (session?.events ?? []).filter { event in
            (scope == .all || (scope == .network) == event.isRequest)
                && (query.isEmpty || event.summary.localizedCaseInsensitiveContains(query)
                    || event.details?.path.localizedCaseInsensitiveContains(query) == true)
        }
    }

    var selected: NetworkSession.Event? {
        let rows = visible
        return rows.first { $0.id == selection } ?? rows.first
    }

    var prompt: String { visible.map(\.summary).joined(separator: "\n") }

    func copyPrompt(to pasteboard: NSPasteboard) -> Bool {
        let text = prompt
        guard !text.isEmpty else { return false }
        pasteboard.clearContents()
        return pasteboard.setString(text, forType: .string)
    }

    func reveal(_ event: NetworkSession.Event) {
        scope = .network
        query = ""
        selection = event.id
    }

    func clear() {
        stop()
        fromDiagnostics = false
        session = nil
        pending = nil
        error = nil
        query = ""
        selection = nil
        scope = .network
    }

    func beginImport() -> UUID {
        stop()
        let token = UUID()
        pending = token
        error = nil
        return token
    }

    func cancel(_ token: UUID) {
        if pending == token { pending = nil }
    }

    func finish(_ result: Result<NetworkSession, Error>, token: UUID, current: NetworkSession.Target?) {
        guard pending == token else { return }
        pending = nil
        guard current == target else { return }
        switch result {
        case .success(let snapshot):
            guard snapshot.target == target else {
                error = "This session belongs to another platform, device or app. Check the selected target."
                return
            }
            clear()
            session = snapshot
        case .failure(let failure):
            error = failure.localizedDescription
        }
    }

    @discardableResult
    func start(using controller: (any NetworkDiagnosticsCapable)?, on device: Device) -> Task<Void, Never>? {
        guard !monitoring, !importing else { return nil }
        guard let controller, device.id == target.deviceID, device.platform == target.platform else {
            error = "Select the running device and check its developer tools."
            return nil
        }
        let token = UUID()
        generation = token
        waiting = true
        error = nil
        capture = Task {
            do {
                try Task.checkCancellation()
                let source = try await controller.networkDiagnostics(app: target.appID, on: device)
                guard generation == token else { return }
                guard source.target == target else {
                    throw CommandError.invalidOutput("The diagnostic target changed. Start monitoring again.")
                }
                try await read(source, token: token)
            } catch {
                guard generation == token else { return }
                self.error = error.localizedDescription
                stop()
            }
        }
        return capture
    }

    func connect(using controller: (any NetworkDiagnosticsCapable)?, on device: Device) {
        guard !monitoring, !importing else { return }
        guard let controller, device.platform == .ios, device.id == target.deviceID, target.platform == .ios else {
            error = "Select an iOS Simulator and check Xcode."
            return
        }
        let token = UUID()
        generation = token
        waiting = true
        error = nil
        do {
            receiver = try ConnectReceiver(target: target, controller: controller, device: device) { [weak self] update in
                guard let self, generation == token else { return }
                switch update {
                case .ready(let code): setupCode = code
                case .connected:
                    setupCode = nil
                    paired = true
                case .response(let event): accept(event)
                case .failed(let reason):
                    self.error = reason
                    stop()
                }
            }
        } catch {
            self.error = error.localizedDescription
            stop()
        }
    }

    func stop() {
        generation = nil
        receiver?.stop()
        receiver = nil
        paired = false
        setupCode = nil
        waiting = false
        capture?.cancel()
        capture = nil
    }

    private func accept(_ event: NetworkSession.Event) {
        if waiting {
            waiting = false
            session = NetworkSession(liveTarget: target)
            scope = .network
            query = ""
            selection = nil
            fromDiagnostics = true
        }
        session?.prepend(event)
    }

    private func read(_ source: NetworkDiagnostics, token: UUID) async throws {
        let process = Process()
        process.executableURL = source.command.executable
        process.arguments = source.command.arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        try process.run()
        try? pipe.fileHandleForWriting.close()
        let check = Task {
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(2))
                    try await source.checkProcess()
                } catch {
                    guard !Task.isCancelled, generation == token else { return }
                    self.error = error.localizedDescription
                    stop()
                    return
                }
            }
        }
        defer {
            check.cancel()
            if process.isRunning { process.terminate() }
        }
        try await withTaskCancellationHandler {
            for try await line in pipe.fileHandleForReading.bytes.lines {
                guard generation == token else { return }
                guard let event = source.event(line) else { continue }
                accept(event)
            }
            throw CommandError.invalidOutput("The device log stream ended. Check the app and developer tools.")
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
    }
}
#endif
