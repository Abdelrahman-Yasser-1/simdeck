import Foundation
import Testing
@testable import SimDeckCore

@Suite struct DeepLinksTests {
    static let iPhone = Device(id: "B2C1", name: "iPhone 16", osVersion: "iOS 18.2", platform: .ios)
    static let pixel = Device(id: "emulator-5554", name: "Pixel 7", osVersion: "Android 14", platform: .android, apiLevel: 34)

    // MARK: iOS

    @Test func iosOpensWithSimctlOpenurl() async throws {
        let runner = FakeCommandRunner()
        let url = "myapp://product/42?ref=home&x=a b"
        runner.stub(["simctl", "openurl", "B2C1", url], CommandResult(stdout: ""))
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        try await controller.openDeepLink("  \(url)\n", on: Self.iPhone, package: "com.ignored.app")
        #expect(runner.argumentLists == [["simctl", "openurl", "B2C1", url]])
        #expect(runner.calls.first?.executable == .fakeXcrun)
    }

    @Test func iosExplainsWhenNoAppHandlesTheLink() async {
        let runner = FakeCommandRunner()
        runner.stub(["simctl", "openurl", "B2C1", "nope://x"], CommandResult(
            exitCode: 1, stdout: "",
            stderr: "An error was encountered processing the command (domain=NSOSStatusErrorDomain, code=-10814):"))
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        await #expect(throws: CommandError.invalidInput("No app on the simulator handles this link.")) {
            try await controller.openDeepLink("nope://x", on: Self.iPhone, package: nil)
        }
    }

    @Test func iosPassesOtherFailuresThrough() async {
        let runner = FakeCommandRunner()
        runner.stub(["simctl", "openurl", "B2C1", "myapp://x"], CommandResult(exitCode: 2, stdout: "", stderr: "Invalid device: B2C1"))
        let controller = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        await #expect(throws: CommandError.failed(command: "xcrun simctl openurl B2C1 myapp://x", exitCode: 2, message: "Invalid device: B2C1")) {
            try await controller.openDeepLink("myapp://x", on: Self.iPhone, package: nil)
        }
    }

    // MARK: Android

    @Test func androidShellLineQuotesTrickyCharacters() throws {
        let url = "myapp://a b?x=1&y='q'$HOME;reboot"
        let line = try AndroidEmulatorController.deepLinkShellLine(url, package: nil)
        #expect(line == #"am start -W -a android.intent.action.VIEW -d 'myapp://a b?x=1&y='\''q'\''$HOME;reboot'"#)
    }

    @Test func androidShellLineAddsPackage() throws {
        #expect(try AndroidEmulatorController.deepLinkShellLine("https://example.com/p?id=1&s=2", package: "com.example.app")
            == "am start -W -a android.intent.action.VIEW -d 'https://example.com/p?id=1&s=2' com.example.app")
        #expect(try AndroidEmulatorController.deepLinkShellLine("myapp://x", package: "  ")
            == "am start -W -a android.intent.action.VIEW -d 'myapp://x'")
    }

    @Test func androidShellLineRejectsBadPackages() {
        #expect(throws: CommandError.self) {
            try AndroidEmulatorController.deepLinkShellLine("myapp://x", package: "com.example;reboot")
        }
    }

    @Test func androidSendsOneShellLine() async throws {
        let runner = FakeCommandRunner()
        let line = "am start -W -a android.intent.action.VIEW -d 'myapp://p?a=1&b=it'\\''s' com.example.app"
        runner.stub(["-s", "emulator-5554", "shell", line], CommandResult(stdout: """
            Starting: Intent { act=android.intent.action.VIEW dat=myapp://p?a=1&b=it's pkg=com.example.app }
            Status: ok
            LaunchState: COLD
            Activity: com.example.app/.MainActivity
            TotalTime: 512
            WaitTime: 515
            Complete

            """))
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        try await controller.openDeepLink("myapp://p?a=1&b=it's", on: Self.pixel, package: " com.example.app ")
        #expect(runner.argumentLists == [["-s", "emulator-5554", "shell", line]])
        #expect(runner.calls.first?.executable == .fakeAdb)
    }

    @Test func androidDetectsUnresolvedIntentDespiteExitZero() async {
        let runner = FakeCommandRunner()
        runner.stub(["-s", "emulator-5554", "shell", "am start -W -a android.intent.action.VIEW -d 'nope://x'"], CommandResult(
            exitCode: 0,
            stdout: "Starting: Intent { act=android.intent.action.VIEW dat=nope://x }\n",
            stderr: "Error: Activity not started, unable to resolve Intent { act=android.intent.action.VIEW dat=nope://x flg=0x10000000 }\n"))
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        await #expect(throws: CommandError.invalidInput("No app on the emulator handles this link.")) {
            try await controller.openDeepLink("nope://x", on: Self.pixel, package: nil)
        }
    }

    @Test func androidErrorOutputParsing() {
        #expect(DeepLinkAndroidOutput.error(stdout: "Status: ok\nComplete\n", stderr: "", package: nil) == nil)
        #expect(DeepLinkAndroidOutput.error(
            stdout: "Error: Activity not started, unable to resolve Intent { act=VIEW }", stderr: "", package: "com.example.app")
            == .invalidInput("The app com.example.app isn't installed or doesn't handle this link."))
        #expect(DeepLinkAndroidOutput.error(
            stdout: "Starting: Intent {}\r\nError type 3\r\nError: Activity class {com.x/.Main} does not exist.\r\n", stderr: "", package: nil)
            == .invalidInput("The emulator couldn't open the link: Activity class {com.x/.Main} does not exist."))
        // A warning is not an error.
        #expect(DeepLinkAndroidOutput.error(
            stdout: "Warning: Activity not started, its current task has been brought to the front", stderr: "", package: nil) == nil)
    }

    @Test func androidPassesAdbFailuresThrough() async {
        let runner = FakeCommandRunner()
        runner.stub(where: { $0.first == "-s" }, CommandResult(exitCode: 1, stdout: "", stderr: "error: device 'emulator-5554' not found"))
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        await #expect(throws: CommandError.self) {
            try await controller.openDeepLink("myapp://x", on: Self.pixel, package: nil)
        }
    }

    @Test func invalidLinksAreNotSent() async {
        let runner = FakeCommandRunner()
        let controller = AndroidEmulatorController(runner: runner, adb: .fakeAdb)
        await #expect(throws: CommandError.self) {
            try await controller.openDeepLink("no scheme here", on: Self.pixel, package: nil)
        }
        #expect(runner.calls.isEmpty)
    }

    // MARK: URL checks

    @Test func validatesLinks() throws {
        #expect(try DeepLinkURL.validate("  myapp://home  ") == "myapp://home")
        #expect(try DeepLinkURL.validate("x-my.app+1:open") == "x-my.app+1:open")
        #expect(try DeepLinkURL.validate("tel:123") == "tel:123")
        #expect(throws: CommandError.invalidInput("Type a link first, such as myapp://home.")) { try DeepLinkURL.validate("   ") }
        #expect(throws: CommandError.self) { try DeepLinkURL.validate("myapp://a\nb") }
        #expect(throws: CommandError.self) { try DeepLinkURL.validate("myapp://a\rb") }
        #expect(throws: CommandError.self) { try DeepLinkURL.validate("/just/a/path") }
        #expect(throws: CommandError.self) { try DeepLinkURL.validate("://nothing") }
        #expect(throws: CommandError.self) { try DeepLinkURL.validate("1app://x") }
        #expect(throws: CommandError.self) { try DeepLinkURL.validate("my app://x") }
    }

    // MARK: Templates

    @Test func findsPlaceholders() {
        #expect(DeepLinkTemplate.placeholders(in: "myapp://p/{id}?ref={source}&again={id}&{user_name-2}")
            == ["id", "source", "user_name-2"])
        #expect(DeepLinkTemplate.placeholders(in: "myapp://p?json={\"a\":1}&{}&{ id }&{ok") == [])
        #expect(DeepLinkTemplate.placeholders(in: "{{x}}") == ["x"])
    }

    @Test func fillsAndEncodesValues() throws {
        let filled = try DeepLinkTemplate.fill(
            "myapp://search/{q}?ref={ref}&same={q}",
            values: ["q": "a b&c=d?e/f'g$h;i#j~k_l.m-n", "ref": "café"])
        #expect(filled == "myapp://search/a%20b%26c%3Dd%3Fe%2Ff%27g%24h%3Bi%23j~k_l.m-n?ref=caf%C3%A9&same=a%20b%26c%3Dd%3Fe%2Ff%27g%24h%3Bi%23j~k_l.m-n")
        #expect(try DeepLinkTemplate.fill("myapp://home", values: [:]) == "myapp://home")
        #expect(DeepLinkTemplate.percentEncode("{x}+%") == "%7Bx%7D%2B%25")
    }

    @Test func fillComplainsAboutMissingValues() {
        #expect(DeepLinkTemplate.missingValues(in: "a://{x}/{y}/{z}", values: ["x": "1", "y": ""]) == ["y", "z"])
        #expect(throws: CommandError.invalidInput("Enter a value for {y}, {z}.")) {
            try DeepLinkTemplate.fill("a://{x}/{y}/{z}", values: ["x": "1", "y": ""])
        }
    }

    @Test func validatesTemplates() throws {
        #expect(try DeepLinkTemplate.validate(" myapp://p/{id} ") == "myapp://p/{id}")
        #expect(try DeepLinkTemplate.validate("{scheme}://p") == "{scheme}://p")
        #expect(throws: CommandError.self) { try DeepLinkTemplate.validate("p/{id}") }
    }

    // MARK: Storage

    @Test func storeRoundTrips() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = DeepLinkStore(fileURL: folder.appendingPathComponent("deep-links.json"))
        #expect(store.load().isEmpty)
        let links = [
            SavedDeepLink(name: "Home", template: "myapp://home"),
            SavedDeepLink(name: "Product", template: "myapp://product/{id}?ref={ref}"),
        ]
        try store.save(links)
        let loaded = store.load()
        #expect(loaded == links)
        #expect(loaded[1].placeholders == ["id", "ref"])
    }

    @Test func storeUsesTheDeepLinksFile() {
        #expect(DeepLinkStore().store.fileURL.lastPathComponent == "deep-links.json")
    }
}
