#if os(macOS)
import Foundation
import Network
import SimDeckCore

/// One loopback listener per explicit setup. Consume the code on the first handshake.
@MainActor final class ConnectReceiver {
    private let listener: NWListener
    private let pairing: ConnectPairing
    private let controller: any NetworkDiagnosticsCapable
    private let device: Device
    private var client: NWConnection?
    private var timeout: Task<Void, Never>?
    private var buffer = Data()
    private enum Phase { case hello, registration, paired }
    private var phase = Phase.hello
    private let update: (Update) -> Void

    enum Update {
        case ready(String)
        case connected
        case response(NetworkSession.Event)
        case failed(String)
    }

    init(target: NetworkSession.Target, controller: any NetworkDiagnosticsCapable, device: Device,
         update: @escaping (Update) -> Void) throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        listener = try NWListener(using: parameters)
        self.controller = controller
        self.device = device
        self.update = update
        pairing = ConnectPairing(target: target)
        listener.stateUpdateHandler = { [weak self] state in
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch state {
                case .ready:
                    guard let port = listener.port else { return }
                    update(.ready("\(port.rawValue):\(pairing.token):\(pairing.confirmation)"))
                case .failed(let error): update(.failed(error.localizedDescription))
                default: break
                }
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            Task { @MainActor [weak self] in
                guard let self, client == nil else { connection.cancel(); return }
                client = connection
                connection.start(queue: .main)
                receive(connection)
            }
        }
        listener.start(queue: .main)
        timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(300))
            guard !Task.isCancelled else { return }
            self?.update(.failed("Connect setup expired. Start again for a new code."))
        }
    }

    func stop() {
        timeout?.cancel()
        listener.cancel()
        client?.cancel()
        client = nil
        buffer.removeAll()
    }

    private func receive(_ connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] data, _, done, error in
            Task { @MainActor [weak self] in
                guard let self, client === connection else { return }
                do {
                    if let data { buffer.append(data) }
                    while let end = buffer.firstIndex(of: 10) {
                        let frame = Data(buffer[..<end])
                        buffer.removeSubrange(...end)
                        switch phase {
                        case .hello:
                            let pid = try pairing.validate(frame)
                            let source = try await controller.networkDiagnostics(app: pairing.target.appID, on: device)
                            guard client === connection else { return }
                            guard source.target == pairing.target, source.processID == pid else {
                                throw CommandError.invalidInput("Connect could not verify the running app.")
                            }
                            phase = .registration
                            listener.cancel()
                            connection.send(content: Data(pairing.confirmation.utf8), completion: .contentProcessed { failure in
                                if failure != nil { connection.cancel() }
                            })
                        case .registration:
                            guard frame == Data("ready:1".utf8) else {
                                throw CommandError.invalidOutput("Connect v1 did not register its URLSession adapter.")
                            }
                            timeout?.cancel()
                            phase = .paired
                            update(.connected)
                        case .paired:
                            update(.response(try ConnectPairing.event(frame)))
                        }
                    }
                    guard buffer.count <= 16384 else { throw CommandError.invalidOutput("Connect event too large.") }
                    if done || error != nil {
                        update(.failed("Connect disconnected. Pair again after relaunching the app."))
                    } else {
                        receive(connection)
                    }
                } catch {
                    update(.failed(error.localizedDescription))
                }
            }
        }
    }
}
#endif
