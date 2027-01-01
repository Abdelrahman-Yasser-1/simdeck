import Foundation

public struct ConnectPairing: Sendable {
    public let target: NetworkSession.Target
    public let token = UUID().uuidString
    public let confirmation = UUID().uuidString
    public let expires: Date

    public init(target: NetworkSession.Target, now: Date = Date()) {
        self.target = target
        expires = now.addingTimeInterval(300)
    }

    public func validate(_ data: Data, now: Date = Date()) throws -> Int32 {
        struct Hello: Decodable {
            let version: Int
            let token, appID, deviceID: String
            let pid: Int32
        }
        guard target.platform == .ios, now < expires,
              let hello = try? JSONDecoder().decode(Hello.self, from: data),
              hello.version == 1, hello.token == token, hello.pid > 0,
              hello.deviceID == target.deviceID, hello.appID == target.appID else {
            throw CommandError.invalidInput("Connect pairing failed. Check the app, simulator and setup code.")
        }
        return hello.pid
    }

    public static func event(_ data: Data) throws -> NetworkSession.Event {
        struct Message: Decodable {
            let version, status, bytes: Int
            let id: UUID
            let method, origin, path: String
            let durationMs: Double
            let requestHeaders, responseHeaders: [String: String]
        }
        guard data.count <= 16384, let message = try? JSONDecoder().decode(Message.self, from: data),
              message.version == 1, (100...599).contains(message.status), message.bytes >= 0,
              message.durationMs.isFinite, message.durationMs >= 0,
              let kind = NetworkSession.requestKind(method: message.method, url: message.origin),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CommandError.invalidOutput("Invalid Connect event. Check the debug package version.")
        }
        var event = NetworkSession.Event(id: message.id, kind: kind, timestamp: Date(), bytes: message.bytes,
                                         status: message.status, durationMs: message.durationMs)
        event.details = ConnectDetails(
            path: ConnectDetails.route(message.path),
            requestHeaders: ConnectDetails.headers(message.requestHeaders),
            responseHeaders: ConnectDetails.headers(message.responseHeaders),
            requestJSON: try ConnectDetails.preview(json["requestJSON"]),
            responseJSON: try ConnectDetails.preview(json["responseJSON"]))
        return event
    }
}

public struct ConnectDetails: Sendable {
    public let path: String
    public let requestHeaders, responseHeaders: [String: String]
    public let requestJSON, responseJSON: String?

    fileprivate static func route(_ path: String) -> String {
        let allowed = Set("api v1 v2 v3 v4 users products items categories orders cart stores search menu profile home settings status health".split(separator: " "))
        return "/" + path.split(separator: "/").prefix(20).map {
            allowed.contains($0) ? String($0) : ":redacted"
        }.joined(separator: "/")
    }

    fileprivate static func headers(_ headers: [String: String]) -> [String: String] {
        headers.filter { name, value in
            switch name {
            case "Content-Type", "Accept":
                return ["application/json", "text/plain", "text/html", "application/octet-stream", "*/*"].contains(value)
            case "Content-Encoding": return ["gzip", "br", "deflate", "identity"].contains(value)
            case "Content-Length": return Int(value).map { $0 >= 0 } ?? false
            default: return false
            }
        }
    }

    fileprivate static func preview(_ object: Any?) throws -> String? {
        guard let fields = object as? [String: Any] else { return nil }
        var safe: [String: Any] = [:]
        for key in ["count", "total", "page", "limit", "offset", "status", "code", "success", "ok"] {
            if let value = fields[key] as? NSNumber { safe[key] = value }
        }
        if fields["redacted"] != nil || fields.count > safe.count { safe["redacted"] = true }
        let data = try JSONSerialization.data(withJSONObject: safe, options: [.prettyPrinted, .sortedKeys])
        return String(decoding: data, as: UTF8.self)
    }
}
