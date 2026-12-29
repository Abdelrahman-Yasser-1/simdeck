import Foundation
import Testing
@testable import SimDeckCore

@Suite struct SupportTests {
    @Test func quotesForTheDeviceShell() {
        #expect(AndroidShell.quote("myapp://a?b=1&c=2") == "'myapp://a?b=1&c=2'")
        #expect(AndroidShell.quote("it's") == "'it'\\''s'")
    }

    @Test func validatesIdentifiers() {
        #expect(AppIdentifier.isValidBundleID("com.example.My-App"))
        #expect(!AppIdentifier.isValidBundleID("com.example;rm -rf"))
        #expect(AppIdentifier.isValidPackageName("com.example.app_2"))
        #expect(!AppIdentifier.isValidPackageName("example"))
        #expect(!AppIdentifier.isValidPackageName("com.1bad"))
        #expect(!AppIdentifier.isValidPackageName("com.example;reboot"))
    }

    @Test func targetAppExplainsWhatIsMissing() throws {
        let app = TargetApp(iosBundleID: " com.example.App ", androidPackage: "")
        #expect(try app.requireIdentifier(for: .ios) == "com.example.App")
        #expect(throws: CommandError.invalidInput("Enter the app's Android package name first.")) {
            try app.requireIdentifier(for: .android)
        }
    }

    @Test func jsonStoreRoundTrips() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathComponent("links.json")
        let store = JSONStore<[String]>(fileURL: url)
        #expect(store.load(default: []) == [])
        try store.save(["a", "b"])
        #expect(store.load(default: []) == ["a", "b"])
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }

    @Test func realRunnerCapturesOutputAndExitCode() async throws {
        let runner = ProcessCommandRunner()
        let ok = try await runner.run(Command(executable: URL(fileURLWithPath: "/bin/sh"), arguments: ["-c", "echo hi; echo oops >&2; exit 3"]))
        #expect(ok.stdoutText == "hi\n")
        #expect(ok.stderrText == "oops\n")
        #expect(ok.exitCode == 3)
    }

    @Test func realRunnerSendsStandardInput() async throws {
        let result = try await ProcessCommandRunner().run(
            Command(executable: URL(fileURLWithPath: "/bin/cat"), arguments: [], input: Data("123456".utf8)))
        #expect(result.stdoutText == "123456")
    }

    @Test func realRunnerInterruptStopsLongCommands() async throws {
        let runner = ProcessCommandRunner()
        let running = try runner.launch(Command(executable: URL(fileURLWithPath: "/bin/sh"), arguments: ["-c", "trap 'echo stopped; exit 0' INT; while true; do sleep 0.1; done"]))
        try await Task.sleep(nanoseconds: 300_000_000)
        running.interrupt()
        let result = await running.wait()
        #expect(result.stdoutText.contains("stopped"))
    }

    @Test func missingExecutableIsALaunchError() async {
        await #expect(throws: CommandError.self) {
            try await ProcessCommandRunner().run(Command(executable: URL(fileURLWithPath: "/nope/tool"), arguments: []))
        }
    }
}
