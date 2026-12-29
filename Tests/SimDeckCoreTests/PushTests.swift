import Foundation
import Testing
@testable import SimDeckCore

@Suite struct PushTests {
    private let iPhone = Device(id: "UDID-1", name: "iPhone 16", osVersion: "iOS 18.2", platform: .ios)
    private let pixel = Device(id: "emulator-5554", name: "Pixel 8", osVersion: "Android 14", platform: .android, apiLevel: 34)

    private func controller(_ runner: FakeCommandRunner) -> IOSSimulatorController {
        IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
    }

    // MARK: Sending

    @Test func sendsThePayloadOnStandardInput() async throws {
        let runner = FakeCommandRunner()
        runner.stub(["simctl", "push", "UDID-1", "com.example.App", "-"],
                    CommandResult(stdout: "Notification sent to 'com.example.App'\n"))
        let json = "  {\"aps\":{\"alert\":\"Hi\"}}\n"
        try await controller(runner).sendPush(payload: Data(json.utf8), bundleID: " com.example.App ", on: iPhone)

        #expect(runner.argumentLists == [["simctl", "push", "UDID-1", "com.example.App", "-"]])
        #expect(runner.calls.first?.executable == .fakeXcrun)
        #expect(runner.calls.first?.input == Data("{\"aps\":{\"alert\":\"Hi\"}}".utf8))
    }

    @Test func sendsUnicodeTextUnchanged() async throws {
        let runner = FakeCommandRunner()
        runner.stub(["simctl", "push", "UDID-1", "com.example.App", "-"], CommandResult())
        let json = "{\"aps\":{\"alert\":\"مرحبا 👋 it's “quoted”\"}}"
        try await controller(runner).sendPush(payload: Data(json.utf8), bundleID: "com.example.App", on: iPhone)
        #expect(runner.calls.first?.input == Data(json.utf8))
    }

    @Test func explainsAFailedSend() async {
        let runner = FakeCommandRunner()
        runner.stub(["simctl", "push", "UDID-1", "com.example.App", "-"],
                    CommandResult(exitCode: 149, stdout: "", stderr: "Unable to boot device in current state: Shutdown\n"))
        await #expect(throws: CommandError.failed(
            command: "xcrun simctl push UDID-1 com.example.App -", exitCode: 149,
            message: "Couldn't send the notification. Unable to boot device in current state: Shutdown")) {
            try await controller(runner).sendPush(
                payload: Data("{\"aps\":{}}".utf8), bundleID: "com.example.App", on: iPhone)
        }
    }

    @Test func refusesBadBundleIDsWithoutRunningAnything() async {
        let runner = FakeCommandRunner()
        let payload = Data("{\"aps\":{\"alert\":\"Hi\"}}".utf8)
        await #expect(throws: CommandError.invalidInput("Enter the app's iOS bundle ID first.")) {
            try await controller(runner).sendPush(payload: payload, bundleID: "  ", on: iPhone)
        }
        await #expect(throws: CommandError.invalidInput("\"com.example;reboot\" doesn't look like a valid iOS bundle ID.")) {
            try await controller(runner).sendPush(payload: payload, bundleID: "com.example;reboot", on: iPhone)
        }
        await #expect(throws: CommandError.self) {
            try await controller(runner).sendPush(payload: Data("[1]".utf8), bundleID: "com.example.App", on: iPhone)
        }
        #expect(runner.calls.isEmpty)
    }

    @Test func androidHasAnHonestReasonAndNoConformance() async {
        #expect(PushSupport.unavailableReason(for: .ios) == nil)
        let reason = PushSupport.unavailableReason(for: .android)
        #expect(reason?.contains("Firebase") == true)
        #expect(reason?.contains("receiver") == true)

        let android: any DeviceController = AndroidEmulatorController(runner: FakeCommandRunner(), adb: .fakeAdb)
        #expect(!(android is any PushCapable))

        let runner = FakeCommandRunner()
        await #expect(throws: CommandError.unsupported(reason ?? "")) {
            try await controller(runner).sendPush(
                payload: Data("{\"aps\":{}}".utf8), bundleID: "com.example.App", on: pixel)
        }
        #expect(runner.calls.isEmpty)
    }

    // MARK: Validation

    @Test func acceptsAMinimalPayload() throws {
        let data = try PushPayload.validate("\n {\"aps\": {\"badge\": 1}} \n")
        #expect(data == Data("{\"aps\": {\"badge\": 1}}".utf8))
    }

    @Test func rejectsEmptyText() {
        #expect(throws: CommandError.invalidInput("Enter the notification's JSON first.")) {
            try PushPayload.validate("   \n")
        }
    }

    @Test func rejectsTextThatIsNotJSON() {
        #expect(throws: CommandError.invalidInput("This isn't valid JSON. Check for a missing quote, comma or brace.")) {
            try PushPayload.validate("{\"aps\": {\"alert\": \"Hi\"}")
        }
        #expect(throws: CommandError.invalidInput("This isn't valid JSON. Check for a missing quote, comma or brace.")) {
            try PushPayload.validate("hello")
        }
    }

    @Test func rejectsAnArray() {
        #expect(throws: CommandError.invalidInput("The payload must be one JSON object in { }, not a list in [ ].")) {
            try PushPayload.validate("[{\"aps\": {}}]")
        }
    }

    @Test func rejectsAMissingOrWrongAps() {
        #expect(throws: CommandError.invalidInput(
            "The payload needs an \"aps\" section, such as \"aps\": { \"alert\": \"Hello\" }.")) {
            try PushPayload.validate("{\"alert\": \"Hi\"}")
        }
        #expect(throws: CommandError.invalidInput("\"aps\" must be an object in { }.")) {
            try PushPayload.validate("{\"aps\": \"Hi\"}")
        }
    }

    @Test func enforcesTheSizeLimitInUTF8Bytes() throws {
        let wrapper = "{\"aps\":{\"alert\":\"\"}}"
        let fill = PushPayload.maxBytes - wrapper.utf8.count
        let atLimit = "{\"aps\":{\"alert\":\"\(String(repeating: "a", count: fill))\"}}"
        #expect(try PushPayload.validate(atLimit).count == 4096)

        let overByOne = "{\"aps\":{\"alert\":\"\(String(repeating: "a", count: fill + 1))\"}}"
        #expect(throws: CommandError.invalidInput("The payload is 4097 bytes; a notification can be at most 4096 bytes.")) {
            try PushPayload.validate(overByOne)
        }

        // 2,100 Arabic letters are 2,100 characters but 4,200 bytes, so this is too big.
        let arabic = "{\"aps\":{\"alert\":\"\(String(repeating: "م", count: 2100))\"}}"
        #expect(arabic.count < 4096)
        #expect(throws: CommandError.self) { try PushPayload.validate(arabic) }
    }

    @Test func fixesSmartQuotesOnlyWhenNeeded() throws {
        let smart = "{\u{201C}aps\u{201D}: {\u{201C}alert\u{201D}: \u{201C}Hi\u{201D}}}"
        #expect(try PushPayload.validate(smart) == Data("{\"aps\": {\"alert\": \"Hi\"}}".utf8))

        // Already valid JSON with curly quotes inside a string stays as typed.
        let valid = "{\"aps\": {\"alert\": \"She said \u{201C}hi\u{201D}\"}}"
        #expect(try PushPayload.validate(valid) == Data(valid.utf8))
    }

    // MARK: Templates and saved payloads

    @Test func everyTemplateIsValid() throws {
        #expect(PushTemplates.all.count == 10)
        for template in PushTemplates.all {
            #expect(throws: Never.self, "\(template.name)") { try PushPayload.validate(template.json) }
        }
    }

    @Test func templatesCoverTheCommonKinds() throws {
        func aps(_ name: String) throws -> [String: Any] {
            let template = try #require(PushTemplates.all.first { $0.name == name })
            let root = try #require(try JSONSerialization.jsonObject(with: Data(template.json.utf8)) as? [String: Any])
            return try #require(root["aps"] as? [String: Any])
        }
        #expect(try aps("Badge only")["badge"] as? Int == 5)
        #expect(try aps("Silent (background)")["content-available"] as? Int == 1)
        #expect(try aps("Rich (needs a service extension)")["mutable-content"] as? Int == 1)
        #expect(try aps("Category with actions")["category"] as? String == "INVITE")
        #expect(try aps("Time sensitive")["interruption-level"] as? String == "time-sensitive")
        let localized = try #require(try aps("Localized alert")["alert"] as? [String: Any])
        #expect(localized["loc-key"] as? String == "INVITE_BODY")
    }

    @Test func templateIDsAreFixedAndUnique() {
        let ids = PushTemplates.all.map(\.id)
        #expect(Set(ids).count == ids.count)
        #expect(ids.first == UUID(uuidString: "5D0C0000-0000-4000-8000-000000000001"))
        #expect(ids.last == UUID(uuidString: "5D0C0000-0000-4000-8000-00000000000A"))
    }

    @Test func savedPayloadsRoundTrip() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathComponent("push-payloads.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = JSONStore<[SavedPushPayload]>(fileURL: url)
        #expect(store.load(default: []) == [])
        let saved = [
            SavedPushPayload(name: "Order shipped", json: "{\"aps\":{\"alert\":\"Shipped\"}}"),
            SavedPushPayload(name: "Unicode ✓", json: "{\"aps\":{\"alert\":\"مرحبا\"}}"),
        ]
        try store.save(saved)
        #expect(store.load(default: []) == saved)
        #expect(SavedPushPayload.store().fileURL.lastPathComponent == "push-payloads.json")
    }
}
