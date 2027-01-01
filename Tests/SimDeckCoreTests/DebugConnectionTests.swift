import Foundation
import Testing
@testable import SimDeckCore

@Suite struct DebugConnectionTests {
    @Test func connectBindsOneAppAndExpires() throws {
        let target = NetworkSession.Target(platform: .ios, deviceID: "A", appID: "com.example.app")
        let now = Date()
        let pairing = ConnectPairing(target: target, now: now)
        let hello = """
            {"version":1,"deviceID":"A","appID":"com.example.app","token":"\(pairing.token)","pid":42}
            """
        #expect(try pairing.validate(Data(hello.utf8), now: now) == 42)
        for invalid in [hello.replacingOccurrences(of: "com.example.app", with: "com.example.other"),
                        hello.replacingOccurrences(of: "\"A\"", with: "\"B\""),
                        hello.replacingOccurrences(of: "\"version\":1", with: "\"version\":2"),
                        hello.replacingOccurrences(of: pairing.token, with: UUID().uuidString)] {
            #expect(throws: CommandError.self) { try pairing.validate(Data(invalid.utf8), now: now) }
        }
        #expect(throws: CommandError.self) { try pairing.validate(Data(hello.utf8), now: now.addingTimeInterval(301)) }
        let replacement = ConnectPairing(target: target, now: now)
        #expect(throws: CommandError.self) { try replacement.validate(Data(hello.utf8), now: now) }
    }

    @Test func connectSanitizesDetailSeparatelyFromClipboardAndEncoding() throws {
        let message = """
            {"version":1,"id":"7FEE7CF6-BEEF-4594-BE1A-3A1E02673CC6","method":"POST",
             "origin":"https://shop.example.test","path":"/v1/orders/123",
             "status":201,"bytes":42,"durationMs":38.5,
             "requestHeaders":{"Authorization":"secret","Content-Type":"application/json"},
             "responseHeaders":{"Set-Cookie":"secret","Content-Length":"42"},
             "requestJSON":{"count":2,"password":"secret"},"responseJSON":{"success":true,"token":"secret"}}
            """
        let event = try ConnectPairing.event(Data(message.utf8))
        let detail = try #require(event.details)
        #expect(event.summary == "POST shop.example.test 201 38.5ms")
        #expect(detail.path == "/v1/orders/:redacted")
        #expect(detail.requestHeaders == ["Content-Type": "application/json"])
        #expect(detail.responseHeaders == ["Content-Length": "42"])
        #expect(detail.requestJSON?.contains("count") == true)
        #expect(detail.responseJSON?.contains("success") == true)
        #expect(!(detail.requestJSON ?? "").contains("secret"))
        #expect(!(detail.responseJSON ?? "").contains("secret"))
        let encoded = String(decoding: try JSONEncoder().encode(event), as: UTF8.self)
        #expect(!encoded.contains("orders"))
        #expect(!encoded.contains("secret"))
        #expect(!encoded.contains("count"))
        #expect(throws: CommandError.self) {
            try ConnectPairing.event(Data(message.replacingOccurrences(of: "\"version\":1", with: "\"version\":9").utf8))
        }
    }

    @Test func simulatorSummariesDoNotInventMethodOrHost() throws {
        let line = """
            {"processID":42,"eventMessage":"Task <private> summary for task {transaction_duration_ms=101, response_status=503, request_bytes=550, response_bytes=31100, private=secret}"}
            """
        let event = try #require(NetworkDiagnostics.event(line, platform: .ios, pid: 42))
        #expect(event.status == 503)
        #expect(event.durationMs == 101)
        #expect(event.bytes == 31100)
        #expect(event.isRequest)
        #expect(event.curl == nil)
        #expect(event.summary == "HTTP 503 101ms")
        #expect(NetworkDiagnostics.event(line, platform: .ios, pid: 43) == nil)
        #expect(!String(decoding: try JSONEncoder().encode(event), as: UTF8.self).contains("secret"))
    }

    @Test func androidLogpointAndOkHttpResponseOnly() throws {
        let logpoint = "SimDeckHTTP GET https://example.test 200 14"
        let event = try #require(NetworkDiagnostics.event(logpoint, platform: .android, pid: 12))
        #expect(event.summary == "GET example.test 200 14ms")
        let line = "<-- 503 Service Unavailable https://user:secret@example.test/users?key=private (123ms, 40-byte body)"
        let response = try #require(NetworkDiagnostics.event(line, platform: .android, pid: 12))
        #expect(response.summary == "HTTP example.test 503 123ms")
        #expect(response.curl == nil)
        for invalid in ["--> GET https://example.test", "Authorization: secret", "SimDeckHTTP GET file:///bad 200 1",
                        "SimDeckHTTP GET https://example.test 601 1", "SimDeckHTTP GET https://example.test 200 -1"] {
            #expect(NetworkDiagnostics.event(invalid, platform: .android, pid: 12) == nil)
        }
    }

    @Test func resolvesExactProcessAndRefusesAmbiguousTargets() {
        let listing = "98 - UIKitApplication:com.example.app.beta[123]\n42 0 UIKitApplication:com.example.app[abc]"
        #expect(NetworkDiagnostics.pid(in: listing, platform: .ios, app: "com.example.app") == 42)
        #expect(NetworkDiagnostics.pid(in: listing, platform: .ios, app: "com.example") == nil)
        #expect(NetworkDiagnostics.pid(in: "33 44", platform: .android, app: "com.example.app") == nil)
        #expect(NetworkDiagnostics.pid(in: "0", platform: .android, app: "com.example.app") == nil)
    }

    @Test func refusesAndroidReleaseBeforeOpeningLogs() async {
        let runner = FakeCommandRunner()
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        let device = Device(id: "emulator-5554", name: "Phone", osVersion: "17", platform: .android)
        runner.stub(where: { $0.last?.hasPrefix("dumpsys package") == true },
                    CommandResult(stdout: "Packages:\n  Package [com.example.app] (12):\n    flags=[ HAS_CODE ]"))
        await #expect(throws: CommandError.unsupported("Use a debuggable Android build for live monitoring.")) {
            try await controller.networkDiagnostics(app: "com.example.app", on: device)
        }
        #expect(runner.calls.count == 1)
    }

    @Test func androidStreamIsBoundToOneDebugProcessAndStopsOnRestart() async throws {
        let runner = FakeCommandRunner()
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        let device = Device(id: "emulator-5554", name: "Phone", osVersion: "17", platform: .android)
        runner.stub(where: { $0.last?.hasPrefix("dumpsys package") == true },
                    CommandResult(stdout: "Packages:\n  Package [com.example.app] (12):\n    flags=[ DEBUGGABLE ]"))
        runner.stub(where: { $0.last == "date +%s.%3N" }, CommandResult(stdout: "1798809899.311\n"))
        let lookup = ["-s", device.id, "shell", "pidof 'com.example.app'"]
        runner.stub(lookup, CommandResult(stdout: "42\n"))
        let stream = try await controller.networkDiagnostics(app: "com.example.app", on: device)
        #expect(stream.command.arguments == [
            "-s", device.id, "logcat", "--pid=42", "-T", "1798809899.311", "-v", "raw", "SimDeckHTTP:I", "OkHttp:I", "*:S",
        ])
        try await stream.checkProcess()
        runner.stub(lookup, CommandResult(stdout: "43\n"))
        await #expect(throws: CommandError.self) { try await stream.checkProcess() }
    }
}
