#if os(macOS)
import Foundation
import Observation
import SimDeckCore

enum TrafficFilter: String, CaseIterable {
    case all = "All"
    case failed = "Failed"
    case slow = "Slow"
}

struct TrafficEntry: Identifiable, Sendable {
    let id = UUID()
    let method: String
    let url: String
    let status: Int
    let duration: Double
    let size: Int
    let headers: String
    let body: String
    let timings: [String: Double]
    var failed: Bool { status == 0 || status >= 400 }
    var host: String { URL(string: url)?.host ?? "" }
    var path: String { URL(string: url)?.path ?? url }
    var summary: String { "\(method) \(path)" }
    var bytes: String { ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file) }
    var elapsed: String { String(format: "%.0f ms", duration) }

    func matches(_ query: String, filter: TrafficFilter, threshold: Double) -> Bool {
        (query.isEmpty || "\(method) \(url) \(status)".localizedCaseInsensitiveContains(query))
            && (filter == .all || (filter == .failed ? failed : duration >= threshold))
    }

    func report(hideBody: Bool) -> String {
        "\(method) \(url)\n\(status) · \(elapsed) · \(bytes)\n\(headers)" + (hideBody ? "" : "\n\(body)")
    }

    private struct Archive: Decodable {
        struct Header: Decodable { let name, value: String }
        struct Request: Decodable {
            let method, url: String
            let headers: [Header]?
        }
        struct Content: Decodable {
            let size: Int?
            let text, encoding: String?
        }
        struct Response: Decodable {
            let status: Int
            let headers: [Header]?
            let content: Content?
        }
        struct Entry: Decodable {
            let request: Request
            let response: Response
            let time: Double
            let timings: [String: Double]?
        }
        struct Log: Decodable { let entries: [Entry] }
        let log: Log
    }

    static func read(_ data: Data) throws -> [Self] {
        let archive = try JSONDecoder().decode(Archive.self, from: data)
        func safe(_ headers: [Archive.Header]?) -> String {
            let allowed = ["accept", "content-type", "content-length", "cache-control", "date", "content-encoding"]
            return (headers ?? []).filter { allowed.contains($0.name.lowercased()) }
                .map { "\($0.name): \($0.value)" }.joined(separator: "\n")
        }
        return archive.log.entries.suffix(500).reversed().compactMap { entry in
            let request = entry.request
            let response = entry.response
            guard var parts = URLComponents(string: request.url),
                ["https", "http"].contains(parts.scheme?.lowercased()), parts.host != nil
            else { return nil }
            parts.user = nil
            parts.password = nil
            parts.query = nil
            parts.fragment = nil
            guard let url = parts.string else { return nil }
            let text = response.content?.encoding == "base64" ? "Encoded content" : response.content?.text ?? ""
            return Self(
                method: request.method, url: url, status: response.status,
                duration: max(0, entry.time), size: min(Int.max / 500, max(0, response.content?.size ?? 0)),
                headers: "Request\n\(safe(request.headers))\n\nResponse\n\(safe(response.headers))",
                body: String(text.prefix(16384)),
                timings: (entry.timings ?? [:]).filter { $0.value >= 0 })
        }
    }
}

@MainActor final class TrafficStore {
    private var sessions: [String: TrafficSession] = [:]
    private var monitors: [NetworkSession.Target: NetworkMonitor] = [:]

    func monitor(_ target: NetworkSession.Target) -> NetworkMonitor {
        if let existing = monitors[target] { return existing }
        let monitor = NetworkMonitor(target: target)
        monitors[target] = monitor
        return monitor
    }

    func session(_ id: String) -> TrafficSession {
        if let existing = sessions[id] { return existing }
        let session = TrafficSession()
        sessions[id] = session
        return session
    }
}

@MainActor @Observable final class TrafficSession {
    var showMonitor = true
    private(set) var rows: [TrafficEntry] = []
    var paused = false
    var sampleSpeed = NetworkProfile.full
    private(set) var sample = true
    var selection: UUID?
    var query = ""
    var filter = TrafficFilter.all

    func clear() {
        rows = []
        query = ""
        filter = .all
        selection = nil
        sample = true
    }

    func load(_ entries: [TrafficEntry]) {
        clear()
        rows = entries
        sample = false
    }

    func simulate(replaying entry: TrafficEntry? = nil) {
        guard !paused, sample else { return }
        let examples = [
            ("weather", 503, 1280), ("trails/42", 200, 92), ("favorites", 201, 182),
            ("regions", 200, 725), ("profile", 401, 86),
        ]
        let example = examples[rows.count % examples.count]
        let offline = sampleSpeed == .offline
        let status = offline ? 0 : entry != nil ? 200 : example.1
        let delay = sampleSpeed == .full ? 0 : sampleSpeed == .lte ? 25 : sampleSpeed == .umts ? 220 : 500
        let duration = offline ? 0 : Double((entry == nil ? example.2 : 135) + delay)
        let body = offline ? "" : status >= 400 ? #"{"error":"Request failed"}"# : #"{"result":"ok"}"#
        let row = TrafficEntry(
            method: entry?.method ?? (example.1 == 201 ? "POST" : "GET"),
            url: entry?.url ?? "https://api.trails.test/v1/" + example.0, status: status,
            duration: duration, size: body.utf8.count, headers: offline ? "" : "Content-Type: application/json",
            body: body,
            timings: [
                "dns": duration * 0.06, "connect": duration * 0.12, "wait": duration * 0.76, "receive": duration * 0.06,
            ])
        rows.insert(row, at: 0)
        if rows.count > 500 { rows.removeLast() }
        selection = row.id
    }
}
#endif
