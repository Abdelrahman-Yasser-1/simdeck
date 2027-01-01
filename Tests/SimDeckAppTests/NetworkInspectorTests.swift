#if os(macOS)
import AppKit
import SimDeckCore
import Testing
@testable import SimDeck

@MainActor @Suite struct NetworkInspectorTests {
    private let target = NetworkSession.Target(platform: .ios, deviceID: "A", appID: "com.example.app")
    private let other = NetworkSession.Target(platform: .ios, deviceID: "A", appID: "com.example.other")

    private func snapshot(_ events: String, device: String = "A") throws -> NetworkSession {
        try NetworkSession.decode(Data("""
            {"version":1,"platform":"ios","deviceID":"\(device)","appID":"com.example.app","events":[\(events)]}
            """.utf8))
    }

    @Test func latestRequestsSearchAndScopedClear() throws {
        let rows = [200, 201, 503, 204, 302].map {
            #"{"method":"GET","url":"https://example.test/private?q=secret","status":\#($0),"durationMs":180}"#
        }.joined(separator: ",")
        let store = TrafficStore()
        let monitor = store.monitor(target)
        monitor.finish(.success(try snapshot(rows)), token: monitor.beginImport(), current: target)
        #expect(monitor.recent.compactMap(\.status) == [302, 204, 503])
        monitor.query = "503"
        #expect(monitor.visible.count == 1)
        #expect(monitor.selected?.status == 503)
        #expect(monitor.prompt == "GET example.test 503 180ms")
        #expect(store.monitor(other).visible.isEmpty)
        #expect(store.monitor(.init(platform: .android, deviceID: "A", appID: target.appID)).visible.isEmpty)
        #expect(store.monitor(.init(platform: .ios, deviceID: "B", appID: target.appID)).visible.isEmpty)
        store.monitor(other).clear()
        #expect(store.monitor(target).recent.count == 3)
        monitor.clear()
        #expect(monitor.selected == nil)
        #expect(monitor.prompt.isEmpty)
        #expect(monitor.query.isEmpty)
    }

    @Test func rejectsMismatchedTargetsAndDiscardsLateResults() throws {
        let monitor = TrafficStore().monitor(target)
        let session = try snapshot(#"{"method":"GET","url":"http://example.test","status":200,"durationMs":5}"#)
        monitor.finish(.success(session), token: monitor.beginImport(), current: other)
        #expect(monitor.visible.isEmpty)
        let wrongApp = TrafficStore().monitor(other)
        wrongApp.finish(.success(session), token: wrongApp.beginImport(), current: other)
        #expect(wrongApp.error != nil)
        #expect(wrongApp.visible.isEmpty)
        monitor.finish(.success(session), token: monitor.beginImport(), current: target)
        monitor.finish(.success(try snapshot("", device: "B")), token: monitor.beginImport(), current: target)
        #expect(monitor.error != nil)
        #expect(monitor.visible.count == 1)
    }

    @Test func androidFileImportAndPrivatePasteboard() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let json = """
            {"version":1,"platform":"android","deviceID":"emulator-5554","appID":"com.example.app","events":[
                {"method":"POST","url":"https://shop.example.test/private?key=secret","status":503,
                 "durationMs":12.5,"body":"secret","headers":{"Authorization":"secret"}},
                {"method":"GET","url":"https://images.example.test","status":200,"durationMs":10}
            ]}
            """
        try Data(json.utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let android = NetworkSession.Target(platform: .android, deviceID: "emulator-5554", appID: target.appID)
        let monitor = TrafficStore().monitor(android)
        let session = try NetworkSession.read(from: file)
        monitor.finish(.success(session), token: monitor.beginImport(), current: android)
        monitor.query = "503"
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        #expect(monitor.copyPrompt(to: pasteboard))
        #expect(pasteboard.string(forType: .string) == "POST shop.example.test 503 12.5ms")
        monitor.finish(.failure(CocoaError(.fileReadCorruptFile)), token: monitor.beginImport(), current: android)
        #expect(monitor.error != nil)
        #expect(monitor.selected?.status == 503)
    }

    @Test func duplicateCompletionAndLateDeliveryAfterClear() throws {
        let monitor = TrafficStore().monitor(target)
        let request = #""id":"6319E002-473F-496F-810C-57C4592216A4","method":"GET","url":"https://example.test""#
        let completed = "{\(request),\"status\":503,\"durationMs\":180}"
        let session = try snapshot("{\(request)},\(completed),\(completed)")
        let token = monitor.beginImport()
        monitor.finish(.success(session), token: token, current: target)
        monitor.query = "example"
        monitor.finish(.success(session), token: token, current: target)
        #expect(monitor.query == "example")
        #expect(monitor.visible.count == 1)
        #expect(monitor.selected?.status == 503)
        let pending = monitor.beginImport()
        monitor.clear()
        monitor.finish(.success(session), token: pending, current: target)
        #expect(monitor.visible.isEmpty)
    }

    @Test func liveSetupFailurePreservesImportAndClearCancelsStart() async throws {
        struct Unavailable: NetworkDiagnosticsCapable {
            func networkDiagnostics(app: String, on device: Device) async throws -> NetworkDiagnostics {
                throw CommandError.unsupported("No eligible debug build.")
            }
        }
        let monitor = TrafficStore().monitor(target)
        let device = Device(id: target.deviceID, name: "Phone", osVersion: "18", platform: target.platform)
        let session = try snapshot(#"{"method":"GET","url":"https://example.test","status":200,"durationMs":10}"#)
        monitor.finish(.success(session), token: monitor.beginImport(), current: target)
        let failed = monitor.start(using: Unavailable(), on: device)
        await failed?.value
        #expect(monitor.error == "No eligible debug build.")
        #expect(!monitor.monitoring)
        #expect(monitor.selected?.status == 200)
        let cancelled = monitor.start(using: Unavailable(), on: device)
        monitor.clear()
        await cancelled?.value
        #expect(monitor.error == nil)
        #expect(!monitor.monitoring)
        #expect(monitor.visible.isEmpty)
    }

    @Test func mergesSafeLogMetadataAndPendingByTimestamp() throws {
        let session = try snapshot("""
            {"kind":"log","level":"warning","message":"secret","timestamp":"2026-12-31T23:59:59Z"},
            {"method":"POST","url":"https://example.test","bytes":42,"timestamp":"2026-12-31T23:59:58Z"}
            """)
        let monitor = TrafficStore().monitor(target)
        monitor.finish(.success(session), token: monitor.beginImport(), current: target)
        #expect(monitor.visible.count == 1)
        #expect(monitor.selected?.status == nil)
        #expect(monitor.selected?.bytes == 42)
        monitor.scope = .all
        #expect(monitor.visible.map(\.summary) == ["Log: warning", "POST example.test Pending"])
        #expect(!monitor.prompt.contains("secret"))
        monitor.scope = .logs
        monitor.query = "WARN"
        #expect(monitor.visible.count == 1)
        #expect(monitor.selected?.curl == nil)
    }
}
#endif
