import Foundation
import Testing
@testable import SimDeckCore

@Suite struct NetworkSessionTests {
    private let request = """
        {"method":"GET","url":"https://user:secret@example.test/users/42?token=secret#private",
         "status":503,"durationMs":180,"headers":{"Authorization":"secret"},"body":"private"}
        """

    private func data(_ events: String, version: Int = 1) -> Data {
        Data("""
            {"version":\(version),"platform":"ios","deviceID":"ABC-123","appID":"com.example.app",
             "events":[\(events)]}
            """.utf8)
    }

    @Test func testImportStripsSecrets() throws {
        let session = try NetworkSession.decode(data(request))
        let event = try #require(session.events.first)
        #expect(event.summary == "GET example.test 503 180ms")
        #expect(event.curl == "curl -X GET 'https://example.test'")
        let encoded = String(decoding: try JSONEncoder().encode(session), as: UTF8.self)
        for value in ["secret", "private", "users", "Authorization", "token"] {
            #expect(!encoded.contains(value))
        }
    }

    @Test func testInvalidImportIsAtomic() throws {
        var session = try NetworkSession.decode(data(request))
        let previous = session.events.first?.id
        let invalid = request.replacingOccurrences(of: "180", with: "-1")
        #expect(throws: (any Error).self) {
            session = try NetworkSession.decode(data("\(request),\(invalid)"))
        }
        #expect(session.events.first?.id == previous)
    }

    @Test func rejectsInvalidFields() {
        let json = String(decoding: data(request), as: UTF8.self)
        for (field, replacement) in [
            ("GET", "GET;echo"), ("https:", "file:"), ("example.test", "bad host"),
            ("503", "600"), ("180", "1e400"), ("ABC-123", "../device"), ("com.example.app", "bad id"),
        ] {
            #expect(throws: (any Error).self) {
                try NetworkSession.decode(Data(json.replacingOccurrences(of: field, with: replacement).utf8))
            }
        }
    }

    @Test func emptySessionAndImportLimits() throws {
        #expect(throws: (any Error).self) { try NetworkSession.decode(data("", version: 2)) }
        var bytes = data("")
        bytes.append(Data(repeating: 32, count: 5 * 1024 * 1024 - bytes.count))
        #expect(try NetworkSession.decode(bytes).events.isEmpty)
        bytes.append(32)
        #expect(throws: CommandError.invalidInput("Choose a session up to 5 MiB.")) { try NetworkSession.decode(bytes) }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try bytes.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(throws: CommandError.invalidInput("Choose a session up to 5 MiB.")) { try NetworkSession.read(from: url) }
    }

    @Test func keepsNewestThousandAfterValidatingEveryRow() throws {
        let rows = Array(repeating: request, count: 1000).joined(separator: ",")
        let oldest = request.replacingOccurrences(of: "503", with: "200")
        let events = try NetworkSession.decode(data("\(oldest),\(rows)")).events
        #expect(events.count == 1000)
        #expect(events.allSatisfy { $0.status == 503 })
        #expect(throws: (any Error).self) { try NetworkSession.decode(data("{},\(rows)")) }
    }
}
