import Foundation

public protocol NetworkDiagnosticsCapable: Sendable {
    func networkDiagnostics(app: String, on device: Device) async throws -> NetworkDiagnostics
}

/// Read-only, process-scoped OS diagnostics. No device-wide fallback.
public struct NetworkDiagnostics: Sendable {
    public let target: NetworkSession.Target
    public let command: Command
    public let processID: Int32
    private let lookup: Command
    private let runner: any CommandRunner

    fileprivate init(app: String, device: Device, runner: any CommandRunner, lookup: Command,
                     stream: (Int32) -> Command) async throws {
        let result = try await runner.run(lookup)
        guard result.succeeded, let pid = Self.pid(in: result.stdoutText, platform: device.platform, app: app) else {
            throw CommandError.invalidInput("Open the selected app on this device, then start monitoring again.")
        }
        self.target = .init(platform: device.platform, deviceID: device.id, appID: app)
        self.processID = pid
        self.lookup = lookup
        self.runner = runner
        self.command = stream(pid)
    }

    public func checkProcess() async throws {
        let result = try await runner.run(lookup)
        guard result.succeeded,
              Self.pid(in: result.stdoutText, platform: target.platform, app: target.appID) == processID
        else { throw CommandError.invalidInput("The app stopped or restarted. Start monitoring again.") }
    }

    static func pid(in text: String, platform: DevicePlatform, app: String) -> Int32? {
        let value: Int32?
        if platform == .android {
            value = Int32(text.trimmingCharacters(in: .whitespacesAndNewlines))
        } else {
            let matches = text.split(whereSeparator: \.isNewline).compactMap { line -> Int32? in
                let fields = line.split(whereSeparator: \.isWhitespace)
                guard fields.count == 3, fields[2].hasPrefix("UIKitApplication:\(app)[") else { return nil }
                return Int32(fields[0])
            }
            value = matches.count == 1 ? matches.first : nil
        }
        guard let value, value > 0 else { return nil }
        return value
    }

    public func event(_ line: String) -> NetworkSession.Event? {
        Self.event(line, platform: target.platform, pid: processID)
    }

    private struct LogLine: Decodable {
        let processID: Int32
        let eventMessage: String
    }

    static func event(_ line: String, platform: DevicePlatform, pid: Int32) -> NetworkSession.Event? {
        let kind: NetworkSession.Event.Kind
        let status: Int
        let duration: Double
        var bytes: Int?
        switch platform {
        case .ios:
            guard let log = try? JSONDecoder().decode(LogLine.self, from: Data(line.utf8)),
                  log.processID == pid, log.eventMessage.contains("summary for task") else { return nil }
            func number(_ key: String) -> String? {
                guard let match = log.eventMessage.range(of: key + "=") else { return nil }
                return String(log.eventMessage[match.upperBound...].prefix { $0.isNumber || $0 == "." })
            }
            guard let code = Int(number("response_status") ?? ""),
                  let ms = Double(number("transaction_duration_ms") ?? "") else { return nil }
            status = code
            duration = ms
            bytes = number("response_bytes").flatMap(Int.init)
            kind = .transaction(host: nil)
        case .android:
            let fields = line.split(separator: " ")
            if fields.count == 5, fields[0] == "SimDeckHTTP",
               let request = NetworkSession.requestKind(method: String(fields[1]), url: String(fields[2])),
               let code = Int(fields[3]), let ms = Double(fields[4]) {
                kind = request
                status = code
                duration = ms
            } else {
                // OkHttp BASIC responses omit the method; never guess it from a concurrent request.
                guard fields.count >= 4, fields[0] == "<--", let code = Int(fields[1]),
                      let index = fields.firstIndex(where: { $0.hasPrefix("https://") || $0.hasPrefix("http://") }),
                      index + 1 < fields.count,
                      let origin = NetworkSession.origin(String(fields[index])),
                      fields[index + 1].hasPrefix("("),
                      let ms = Double(fields[index + 1].dropFirst().dropLast(3)),
                      fields[index + 1].hasSuffix("ms)") || fields[index + 1].hasSuffix("ms,")
                else { return nil }
                kind = .transaction(host: origin.host)
                status = code
                duration = ms
            }
        }
        guard (100...599).contains(status), duration.isFinite, duration >= 0 else { return nil }
        return NetworkSession.Event(id: UUID(), kind: kind, timestamp: Date(), bytes: bytes,
                                    status: status, durationMs: duration)
    }
}

extension IOSSimulatorController: NetworkDiagnosticsCapable {
    public func networkDiagnostics(app: String, on device: Device) async throws -> NetworkDiagnostics {
        guard device.platform == .ios, AppIdentifier.isValidBundleID(app) else {
            throw CommandError.invalidInput("Select an iOS Simulator app.")
        }
        let bundle = try await runner.runChecked(simctl(["get_app_container", device.id, app, "app"]))
        let path = bundle.stdoutText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard path.hasPrefix("/"), path.hasSuffix(".app"),
              try FileManager.default.contentsOfDirectory(atPath: path).contains(where: { $0.hasSuffix(".debug.dylib") })
        else { throw CommandError.unsupported("Use an Xcode Simulator debug build with a debug dylib.") }
        let spawn = ["spawn", device.id]
        return try await NetworkDiagnostics(app: app, device: device, runner: runner,
                                            lookup: simctl(spawn + ["launchctl", "list"])) { pid in
            simctl(spawn + ["log", "stream", "--style", "ndjson", "--level", "info", "--process", String(pid),
                            "--predicate", "subsystem == 'com.apple.CFNetwork' AND eventMessage CONTAINS 'summary for task'"])
        }
    }
}

extension AndroidEmulatorController: NetworkDiagnosticsCapable {
    public func networkDiagnostics(app: String, on device: Device) async throws -> NetworkDiagnostics {
        guard device.platform == .android, try await appInfo(app: app, on: device).isDebuggable == true else {
            throw CommandError.unsupported("Use a debuggable Android build for live monitoring.")
        }
        let clock = try await runner.runChecked(shell(device.id, "date +%s.%3N"))
        let start = clock.stdoutText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let seconds = Double(start), seconds.isFinite, seconds > 0 else {
            throw CommandError.invalidOutput("Couldn't read the emulator clock.")
        }
        return try await NetworkDiagnostics(app: app, device: device, runner: runner,
                                            lookup: shell(device.id, "pidof \(AndroidShell.quote(app))")) { pid in
            adb(device.id, ["logcat", "--pid=\(pid)", "-T", start, "-v", "raw", "SimDeckHTTP:I", "OkHttp:I", "*:S"])
        }
    }
}
