import Foundation

/// A sanitized snapshot, not a replayable archive. Raw URLs never leave the decoder.
public struct NetworkSession: Encodable, Sendable {
    public struct Target: Hashable, Encodable, Sendable {
        public let platform: DevicePlatform
        public let deviceID: String
        public let appID: String

        public init(platform: DevicePlatform, deviceID: String, appID: String) {
            self.platform = platform
            self.deviceID = deviceID
            self.appID = appID
        }
    }

    public struct Event: Identifiable, Encodable, Sendable {
        public enum Level: String, Codable, Sendable {
            case debug, info, warning, error
        }

        public enum Kind: Encodable, Sendable {
            case request(method: String, scheme: String, host: String)
            case transaction(host: String?)
            case log(Level)
        }

        public let id: UUID
        public let kind: Kind
        public let timestamp: Date?
        public let bytes: Int?
        public let status: Int?
        public let durationMs: Double?
        public internal(set) var details: ConnectDetails?

        // Paired details are for the local inspector, not saved sessions or exports.
        private enum CodingKeys: CodingKey {
            case id, kind, timestamp, bytes, status, durationMs
        }

        public var isRequest: Bool {
            if case .log = kind { return false }
            return true
        }

        public var elapsed: String? {
            durationMs.map { $0.formatted(.number.locale(Locale(identifier: "en_US_POSIX")).grouping(.never)) + "ms" }
        }

        public var summary: String {
            switch kind {
            case .request(let method, _, let host):
                return [method, host, status.map(String.init) ?? "Pending", elapsed].compactMap { $0 }.joined(separator: " ")
            case .transaction(let host):
                return ["HTTP", host, status.map(String.init), elapsed].compactMap { $0 }.joined(separator: " ")
            case .log(let level):
                return "Log: \(level.rawValue)"
            }
        }

        public var curl: String? {
            guard case .request(let method, let scheme, let host) = kind else { return nil }
            return "curl -X \(method) '\(scheme)://\(host)'"
        }
    }

    public let target: Target
    public private(set) var events: [Event]

    public init(liveTarget: Target) {
        target = liveTarget
        events = []
    }

    private init(target: Target, events: [Event]) {
        self.target = target
        self.events = events
    }

    public mutating func prepend(_ event: Event) {
        events.insert(event, at: 0)
        if events.count > 1000 { events.removeLast() }
    }

    private static let limit = 5 * 1024 * 1024
    private static let tooLarge = CommandError.invalidInput("Choose a session up to 5 MiB.")

    public static func read(from url: URL) throws -> Self {
        let info = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard info.isRegularFile == true else { throw CommandError.invalidInput("Choose a local JSON file.") }
        guard let size = info.fileSize, size <= limit else { throw tooLarge }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        return try decode(file.read(upToCount: limit + 1) ?? Data())
    }

    public static func decode(_ data: Data) throws -> Self {
        guard data.count <= limit else { throw tooLarge }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let input: Envelope
        do {
            input = try decoder.decode(Envelope.self, from: data)
        } catch is DecodingError {
            throw CommandError.invalidInput("Choose a valid SimDeck network session JSON file.")
        }
        guard input.version == 1 else { throw CommandError.invalidInput("Only session version 1 is supported.") }
        let validApp = input.platform == .ios
            ? AppIdentifier.isValidBundleID(input.appID) : AppIdentifier.isValidPackageName(input.appID)
        guard validApp, (1...255).contains(input.deviceID.utf8.count),
              input.deviceID.utf8.allSatisfy(deviceCharacters.contains),
              input.deviceID.utf8.contains(where: alphanumeric.contains)
        else { throw CommandError.invalidInput("Invalid device or app identifier.") }

        var rows: [Event] = []
        var indices: [UUID: Int] = [:]
        for (index, raw) in input.events.enumerated() {
            guard let event = raw.sanitized else {
                throw CommandError.invalidInput("Invalid network event at row \(index + 1).")
            }
            if let i = indices[event.id] {
                // A completion replaces its pending request once, never a finished row.
                if rows[i].isRequest, rows[i].status == nil, event.status != nil {
                    rows[i] = event
                }
            } else {
                indices[event.id] = rows.count
                rows.append(event)
            }
        }
        if rows.allSatisfy({ $0.timestamp != nil }) {
            rows.sort { ($0.timestamp ?? .distantPast) < ($1.timestamp ?? .distantPast) }
        }
        return Self(target: Target(platform: input.platform, deviceID: input.deviceID, appID: input.appID),
                    events: Array(rows.suffix(1000).reversed()))
    }

    private struct Envelope: Decodable {
        let version: Int
        let platform: DevicePlatform
        let deviceID, appID: String
        let events: [RawEvent]
    }

    private static let alphanumeric = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789".utf8)
    private static let hostCharacters = alphanumeric.union(".-".utf8)
    private static let deviceCharacters = hostCharacters.union("_".utf8)

    static func requestKind(method: String, url: String) -> Event.Kind? {
        guard ["GET", "HEAD", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"].contains(method),
              let origin = origin(url) else { return nil }
        return .request(method: method, scheme: origin.scheme, host: origin.host)
    }

    static func origin(_ url: String) -> (scheme: String, host: String)? {
        guard let parts = URLComponents(string: url),
              let scheme = parts.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = parts.host, !host.isEmpty, host.utf8.count <= 253,
              host.utf8.allSatisfy(hostCharacters.contains),
              host.split(separator: ".", omittingEmptySubsequences: false).allSatisfy({
                  (1...63).contains($0.count) && !$0.hasPrefix("-") && !$0.hasSuffix("-")
              })
        else { return nil }
        return (scheme, host)
    }

    private struct RawEvent: Decodable {
        enum Kind: String, Decodable { case request, log }
        let id: UUID?
        let kind: Kind?
        let timestamp: Date?
        let bytes: Int?
        let method, url: String?
        let status: Int?
        let durationMs: Double?
        let level: Event.Level?

        var sanitized: Event? {
            guard (bytes ?? 0) >= 0 else { return nil }
            if kind == .log {
                guard let level else { return nil }
                return Event(id: id ?? UUID(), kind: .log(level), timestamp: timestamp,
                             bytes: bytes, status: nil, durationMs: nil)
            }
            guard let method, let url, let kind = NetworkSession.requestKind(method: method, url: url) else { return nil }
            if let status {
                guard (100...599).contains(status), let durationMs, durationMs.isFinite, durationMs >= 0
                else { return nil }
            } else if durationMs != nil { return nil }
            return Event(id: id ?? UUID(), kind: kind,
                         timestamp: timestamp, bytes: bytes, status: status, durationMs: durationMs)
        }
    }
}
