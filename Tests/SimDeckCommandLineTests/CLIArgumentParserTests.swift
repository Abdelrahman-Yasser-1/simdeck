import Foundation
import Testing
@testable import SimDeckCommandLine

@Suite struct CLIArgumentParserTests {
    @Test func optionsCanComeBeforeOrAfterTheCommand() throws {
        let parsed = try CLIArgumentParser.parse(["--device", "Pixel 7", "cache", "clear", "--app", "com.example.app", "--json"])
        #expect(parsed.positionals == ["cache", "clear"])
        #expect(parsed.values == ["--device": "Pixel 7", "--app": "com.example.app"])
        #expect(parsed.flags == ["--json"])
    }

    @Test func equalsFormWorks() throws {
        let parsed = try CLIArgumentParser.parse(["--device=iPhone 16", "--adb=/opt/adb", "devices"])
        #expect(parsed.values == ["--device": "iPhone 16", "--adb": "/opt/adb"])
        #expect(parsed.positionals == ["devices"])
    }

    @Test func doubleDashEndsOptions() throws {
        let parsed = try CLIArgumentParser.parse(["sms", "5551234", "--", "--yes", "-h", "is", "text"])
        #expect(parsed.positionals == ["sms", "5551234", "--yes", "-h", "is", "text"])
        #expect(parsed.flags.isEmpty)
    }

    @Test func negativeNumbersAreWordsNotOptions() throws {
        let parsed = try CLIArgumentParser.parse(["location", "set", "-33.8688", "-151.2093"])
        #expect(parsed.positionals == ["location", "set", "-33.8688", "-151.2093"])
        let dot = try CLIArgumentParser.parse(["location", "set", "-.5", "10"])
        #expect(dot.positionals == ["location", "set", "-.5", "10"])
    }

    @Test func refusesUnknownOptions() {
        #expect(throws: CLIError.self) { try CLIArgumentParser.parse(["devices", "--colour"]) }
        #expect(throws: CLIError.self) { try CLIArgumentParser.parse(["devices", "-x"]) }
    }

    @Test func refusesMissingEmptyOrRepeatedValues() {
        #expect(throws: CLIError.usage("--device needs a value.")) { try CLIArgumentParser.parse(["devices", "--device"]) }
        #expect(throws: CLIError.usage("--app needs a value.")) { try CLIArgumentParser.parse(["cache", "clear", "--app", "--yes"]) }
        #expect(throws: CLIError.usage("--app needs a value.")) { try CLIArgumentParser.parse(["cache", "--app="]) }
        #expect(throws: CLIError.usage("--device was given more than once.")) {
            try CLIArgumentParser.parse(["--device", "a", "--device", "b", "devices"])
        }
    }

    @Test func flagsDontTakeValues() {
        #expect(throws: CLIError.usage("--json doesn't take a value.")) { try CLIArgumentParser.parse(["devices", "--json=yes"]) }
    }

    @Test func globalOptionsAreRead() throws {
        let parsed = try CLIArgumentParser.parse(["--xcrun", "/x", "--adb", "/a", "--device", "d", "--json", "devices"])
        #expect(CLIGlobalOptions(parsed) == CLIGlobalOptions(device: "d", xcrunPath: "/x", adbPath: "/a", json: true))
    }
}
