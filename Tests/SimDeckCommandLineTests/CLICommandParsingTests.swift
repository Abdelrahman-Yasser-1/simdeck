import Foundation
import Testing
import SimDeckCore
@testable import SimDeckCommandLine

@Suite struct CLICommandParsingTests {
    func parse<A: CLIAction & Equatable>(_ arguments: [String], as type: A.Type) throws -> A {
        let action = try CLIFixture.action(arguments)
        return try #require(action as? A, "\(arguments) parsed to \(action)")
    }

    @Test func devices() throws {
        #expect(try parse(["devices"], as: CLIDevicesAction.self) == CLIDevicesAction())
        #expect(try SimDeckCLI.parse(["devices", "--json"]).options.json)
        #expect(CLIFixture.usageMessage(["devices", "extra"]) != nil)
    }

    @Test func screenshot() throws {
        #expect(try parse(["screenshot"], as: CLIScreenshotAction.self) == CLIScreenshotAction(path: nil))
        #expect(try parse(["screenshot", "shots/a.png"], as: CLIScreenshotAction.self) == CLIScreenshotAction(path: "shots/a.png"))
        #expect(CLIFixture.usageMessage(["screenshot", "a.png", "b.png"]) != nil)
    }

    @Test func open() throws {
        #expect(try parse(["open", "myapp://home"], as: CLIOpenAction.self) == CLIOpenAction(url: "myapp://home", package: nil))
        #expect(try parse(["open", "https://example.com/a?b=1", "--package", "com.example.app"], as: CLIOpenAction.self)
            == CLIOpenAction(url: "https://example.com/a?b=1", package: "com.example.app"))
        #expect(CLIFixture.usageMessage(["open"]) != nil)
        #expect(CLIFixture.usageMessage(["open", "no-scheme"])?.contains("scheme") == true)
    }

    @Test func location() throws {
        #expect(try parse(["location", "set", "30.0444", "31.2357"], as: CLILocationSetAction.self)
            == CLILocationSetAction(latitude: 30.0444, longitude: 31.2357))
        #expect(try parse(["location", "set", "-33.8688", "151.2093"], as: CLILocationSetAction.self)
            == CLILocationSetAction(latitude: -33.8688, longitude: 151.2093))
        #expect(try parse(["location", "set", "30.0444,31.2357"], as: CLILocationSetAction.self)
            == CLILocationSetAction(latitude: 30.0444, longitude: 31.2357))
        #expect(try parse(["location", "clear"], as: CLILocationClearAction.self) == CLILocationClearAction())
        #expect(CLIFixture.usageMessage(["location"]) != nil)
        #expect(CLIFixture.usageMessage(["location", "set", "abc", "1"])?.contains("latitude") == true)
        #expect(CLIFixture.usageMessage(["location", "set", "91", "0"])?.contains("-90 to 90") == true)
        #expect(CLIFixture.usageMessage(["location", "set", "1", "2", "3"]) != nil)
        #expect(CLIFixture.usageMessage(["location", "clear", "now"]) != nil)
        #expect(CLIFixture.usageMessage(["location", "move"]) != nil)
    }

    @Test func appearance() throws {
        #expect(try parse(["appearance", "dark"], as: CLIAppearanceSetAction.self) == CLIAppearanceSetAction(appearance: .dark))
        #expect(try parse(["appearance", "Light"], as: CLIAppearanceSetAction.self) == CLIAppearanceSetAction(appearance: .light))
        #expect(try parse(["appearance", "get"], as: CLIAppearanceGetAction.self) == CLIAppearanceGetAction())
        #expect(CLIFixture.usageMessage(["appearance", "auto"]) != nil)
        #expect(CLIFixture.usageMessage(["appearance"]) != nil)
    }

    @Test func cache() throws {
        #expect(try parse(["cache", "clear", "--app", "com.example.app"], as: CLICacheClearAction.self)
            == CLICacheClearAction(app: "com.example.app"))
        #expect(CLIFixture.usageMessage(["cache", "clear"])?.contains("--app") == true)
        #expect(CLIFixture.usageMessage(["cache", "wipe", "--app", "a.b"]) != nil)
        #expect(CLIFixture.usageMessage(["cache", "clear", "--app", "a.b", "--yes"])?.contains("doesn't take --yes") == true)
    }

    @Test func dataDeleteNeedsYes() throws {
        #expect(try parse(["data", "delete", "--app", "com.example.app", "--yes"], as: CLIDataDeleteAction.self)
            == CLIDataDeleteAction(app: "com.example.app"))
        let message = try #require(CLIFixture.usageMessage(["data", "delete", "--app", "com.example.app"]))
        #expect(message.contains("deletes everything com.example.app saved"))
        #expect(message.contains("Add --yes"))
        #expect(CLIFixture.usageMessage(["data", "delete", "--yes"])?.contains("--app") == true)
    }

    @Test func sms() throws {
        #expect(try parse(["sms", "5551234", "Your", "code", "is", "123456"], as: CLISMSAction.self)
            == CLISMSAction(number: "5551234", text: "Your code is 123456"))
        #expect(try parse(["sms", "+15551234567", "--", "-42 is the code"], as: CLISMSAction.self)
            == CLISMSAction(number: "+15551234567", text: "-42 is the code"))
        #expect(CLIFixture.usageMessage(["sms", "5551234"]) != nil)
        #expect(CLIFixture.usageMessage(["sms", "call-me", "hi"])?.contains("digits") == true)
    }

    @Test func clipboard() throws {
        #expect(try parse(["clipboard", "123", "456"], as: CLIClipboardAction.self) == CLIClipboardAction(text: "123 456"))
        #expect(CLIFixture.usageMessage(["clipboard"]) != nil)
    }

    @Test func network() throws {
        #expect(try parse(["network", "edge"], as: CLINetworkAction.self) == CLINetworkAction(profile: .edge))
        #expect(try parse(["network", "OFFLINE"], as: CLINetworkAction.self) == CLINetworkAction(profile: .offline))
        #expect(try parse(["network", "list"], as: CLINetworkListAction.self) == CLINetworkListAction())
        let message = try #require(CLIFixture.usageMessage(["network", "5g"]))
        #expect(message.contains("full, lte, hsdpa, umts, edge, gprs, gsm, offline"))
    }

    @Test func battery() throws {
        #expect(try parse(["battery", "20"], as: CLIBatteryAction.self) == CLIBatteryAction(level: 20, charging: nil))
        #expect(try parse(["battery", "5%", "--charging"], as: CLIBatteryAction.self) == CLIBatteryAction(level: 5, charging: true))
        #expect(try parse(["battery", "100", "--unplugged"], as: CLIBatteryAction.self) == CLIBatteryAction(level: 100, charging: false))
        #expect(CLIFixture.usageMessage(["battery", "101"]) != nil)
        #expect(CLIFixture.usageMessage(["battery", "half"]) != nil)
        #expect(CLIFixture.usageMessage(["battery", "50", "--charging", "--unplugged"])?.contains("not both") == true)
    }

    @Test func appInfo() throws {
        #expect(try parse(["appinfo", "--app", "com.example.notes"], as: CLIAppInfoAction.self)
            == CLIAppInfoAction(app: "com.example.notes"))
        #expect(CLIFixture.usageMessage(["appinfo"])?.contains("--app") == true)
    }

    @Test func snapshot() throws {
        #expect(try parse(["snapshot", "list"], as: CLISnapshotListAction.self) == CLISnapshotListAction())
        #expect(try parse(["snapshot", "save"], as: CLISnapshotSaveAction.self) == CLISnapshotSaveAction(name: nil))
        #expect(try parse(["snapshot", "save", "logged-in"], as: CLISnapshotSaveAction.self) == CLISnapshotSaveAction(name: "logged-in"))
        #expect(try parse(["snapshot", "load", "logged-in"], as: CLISnapshotLoadAction.self) == CLISnapshotLoadAction(name: "logged-in"))
        #expect(try parse(["snapshot", "delete", "logged-in"], as: CLISnapshotDeleteAction.self)
            == CLISnapshotDeleteAction(name: "logged-in", allowQuickBoot: false))
        #expect(try parse(["snapshot", "delete", "default_boot", "--yes"], as: CLISnapshotDeleteAction.self)
            == CLISnapshotDeleteAction(name: "default_boot", allowQuickBoot: true))
        #expect(CLIFixture.usageMessage(["snapshot", "delete", "default_boot"])?.contains("--yes") == true)
        #expect(CLIFixture.usageMessage(["snapshot", "save", "default_boot"]) != nil)
        #expect(CLIFixture.usageMessage(["snapshot", "load"]) != nil)
        #expect(CLIFixture.usageMessage(["snapshot", "load", "two words"])?.contains("no spaces") == true)
        #expect(CLIFixture.usageMessage(["snapshot", "list", "--yes"]) != nil)
        #expect(CLIFixture.usageMessage(["snapshot"]) != nil)
    }

    @Test func helpAndVersion() throws {
        #expect(try parse(["help"], as: CLIHelpAction.self) == CLIHelpAction(topic: nil))
        #expect(try parse(["help", "sms"], as: CLIHelpAction.self) == CLIHelpAction(topic: "sms"))
        #expect(try parse(["--help"], as: CLIHelpAction.self) == CLIHelpAction(topic: nil))
        #expect(try parse(["battery", "-h"], as: CLIHelpAction.self) == CLIHelpAction(topic: "battery"))
        #expect(try parse(["--version"], as: CLIVersionAction.self) == CLIVersionAction())
        #expect(CLIFixture.usageMessage(["help", "fly"]) != nil)
        #expect(CLIFixture.usageMessage(["fly"])?.contains("no command called \"fly\"") == true)
        #expect(CLIFixture.usageMessage([])?.contains("No command given.") == true)
    }

    @Test func everyCommandHasHelp() {
        let general = CLIHelp.general()
        for spec in CLICommands.all {
            #expect(general.contains(spec.usage[0]), "general help is missing \(spec.name)")
            #expect(CLIHelp.command(spec).contains(spec.summary))
        }
        #expect(Set(CLICommands.all.map(\.name)).count == CLICommands.all.count)
    }
}
