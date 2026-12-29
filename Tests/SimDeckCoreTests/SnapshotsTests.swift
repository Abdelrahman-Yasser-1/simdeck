import Foundation
import Testing
@testable import SimDeckCore

@Suite struct SnapshotsTests {
    private let emulator = Device(id: "emulator-5554", name: "Pixel 7", osVersion: "Android 14", platform: .android, apiLevel: 34)
    private let simulator = Device(id: "ABC-123", name: "iPhone 16", osVersion: "iOS 18.2", platform: .ios)

    /// Assumed output of `adb emu avd snapshot list`, modelled on the emulator's QEMU snapshot table.
    /// Not captured from a real emulator.
    private let sampleList = """
        List of snapshots present on all disks:
        ID        TAG                 VM SIZE                DATE       VM CLOCK
        --        default_boot           741M 2026-12-29 09:12:44   00:03:12.517
        --        before-login           802M 2026-12-29 10:41:07   00:12:40.002
        --        simdeck-2026-12-29-1102  1.1G 2026-12-29 11:02:55   00:20:01.900
        OK

        """

    private func android(_ runner: FakeCommandRunner) -> AndroidEmulatorController {
        AndroidEmulatorController(runner: runner, adb: .fakeAdb)
    }

    // MARK: Parsing

    @Test func parsesTheSnapshotTable() {
        let entries = SnapshotsSupport.parseList(sampleList)
        #expect(entries.map(\.name) == ["default_boot", "before-login", "simdeck-2026-12-29-1102"])
        #expect(entries[0].size == "741M")
        #expect(entries[0].date == "2026-12-29 09:12:44")
        #expect(entries[0].consoleID == "--")
        #expect(entries[0].isQuickBoot)
        #expect(!entries[1].isQuickBoot)
        #expect(entries[2].size == "1.1G")
    }

    @Test func parsesNewerQemuSizesWithASeparateUnit() {
        let text = """
            ID        TAG               VM SIZE                DATE     VM CLOCK     ICOUNT
            1         checkout          741 MiB 2026-12-29 09:12:44 00:03:12.517
            OK
            """
        let entries = SnapshotsSupport.parseList(text)
        #expect(entries == [SnapshotEntry(name: "checkout", consoleID: "1", size: "741 MiB", date: "2026-12-29 09:12:44")])
    }

    @Test func emptyListsGiveNoSnapshots() {
        #expect(SnapshotsSupport.parseList("OK\n").isEmpty)
        #expect(SnapshotsSupport.parseList("").isEmpty)
        #expect(SnapshotsSupport.parseList("There is no snapshot available.\nOK\n").isEmpty)
        #expect(SnapshotsSupport.parseList("List of snapshots present on all disks:\nID        TAG                 VM SIZE                DATE       VM CLOCK\nOK\n").isEmpty)
    }

    @Test func ignoresLinesBeforeTheHeader() {
        let text = "Android Console: type 'help' for a list of commands\nOK\n" + sampleList
        #expect(SnapshotsSupport.parseList(text).count == 3)
    }

    @Test func toleratesRowsWithoutSizeOrDate() {
        let text = """
            ID        TAG                 VM SIZE                DATE       VM CLOCK
            --        quick
            --        nosize 2026-12-29 09:12:44 00:00:01.000
            """
        let entries = SnapshotsSupport.parseList(text)
        #expect(entries == [
            SnapshotEntry(name: "quick", consoleID: "--"),
            SnapshotEntry(name: "nosize", consoleID: "--", size: nil, date: "2026-12-29 09:12:44"),
        ])
    }

    // MARK: Names

    @Test func validatesNames() throws {
        #expect(try SnapshotsSupport.validatedName("  before-login_2.v1 ") == "before-login_2.v1")
        #expect(try SnapshotsSupport.validatedName(String(repeating: "a", count: 64)).count == 64)
        #expect(throws: CommandError.invalidInput("Enter a name for the snapshot.")) {
            try SnapshotsSupport.validatedName("   ")
        }
        #expect(throws: CommandError.self) { try SnapshotsSupport.validatedName(String(repeating: "a", count: 65)) }
        #expect(throws: CommandError.self) { try SnapshotsSupport.validatedName("two words") }
        #expect(throws: CommandError.self) { try SnapshotsSupport.validatedName("a;kill") }
        #expect(throws: CommandError.self) { try SnapshotsSupport.validatedName("../etc") }
        #expect(throws: CommandError.self) { try SnapshotsSupport.validatedName(".hidden") }
        #expect(throws: CommandError.self) { try SnapshotsSupport.validatedName("-flag") }
        #expect(throws: CommandError.self) { try SnapshotsSupport.validatedName("café") }
    }

    @Test func defaultNameIsValidAndDated() throws {
        let date = Date(timeIntervalSince1970: 1_798_540_860) // 2026-12-29 10:41 UTC
        let name = SnapshotsSupport.defaultName(for: date, timeZone: TimeZone(identifier: "UTC")!)
        #expect(name == "simdeck-2026-12-29-1041")
        #expect(try SnapshotsSupport.validatedName(name) == name)
    }

    // MARK: Commands

    @Test func listsWithTheConsoleCommand() async throws {
        let runner = FakeCommandRunner()
        let args = ["-s", "emulator-5554", "emu", "avd", "snapshot", "list"]
        runner.stub(args, CommandResult(stdout: sampleList))
        let entries = try await android(runner).listSnapshots(on: emulator)
        #expect(entries.count == 3)
        #expect(runner.argumentLists == [args])
    }

    @Test func savesLoadsAndDeletesByName() async throws {
        let runner = FakeCommandRunner()
        runner.stub(where: { $0.starts(with: ["-s", "emulator-5554", "emu", "avd", "snapshot"]) }, CommandResult(stdout: "OK\n"))
        let controller = android(runner)
        try await controller.saveSnapshot(named: " before-login ", on: emulator)
        try await controller.loadSnapshot(named: "before-login", on: emulator)
        try await controller.deleteSnapshot(named: "before-login", on: emulator, allowQuickBoot: false)
        #expect(runner.argumentLists == [
            ["-s", "emulator-5554", "emu", "avd", "snapshot", "save", "before-login"],
            ["-s", "emulator-5554", "emu", "avd", "snapshot", "load", "before-login"],
            ["-s", "emulator-5554", "emu", "avd", "snapshot", "delete", "before-login"],
        ])
    }

    @Test func badNamesSendNothing() async {
        let runner = FakeCommandRunner()
        let controller = android(runner)
        await #expect(throws: CommandError.self) { try await controller.saveSnapshot(named: "a b", on: emulator) }
        await #expect(throws: CommandError.self) { try await controller.loadSnapshot(named: "x\nkill", on: emulator) }
        await #expect(throws: CommandError.self) {
            try await controller.deleteSnapshot(named: "$(reboot)", on: emulator, allowQuickBoot: true)
        }
        #expect(runner.argumentLists.isEmpty)
    }

    @Test func quickBootSnapshotIsProtected() async throws {
        let runner = FakeCommandRunner()
        runner.stub(where: { _ in true }, CommandResult(stdout: "OK\n"))
        let controller = android(runner)
        await #expect(throws: CommandError.self) { try await controller.saveSnapshot(named: "default_boot", on: emulator) }
        await #expect(throws: CommandError.self) {
            try await controller.deleteSnapshot(named: "default_boot", on: emulator, allowQuickBoot: false)
        }
        #expect(runner.argumentLists.isEmpty)
        try await controller.deleteSnapshot(named: "default_boot", on: emulator, allowQuickBoot: true)
        #expect(runner.argumentLists == [["-s", "emulator-5554", "emu", "avd", "snapshot", "delete", "default_boot"]])
    }

    // MARK: Errors

    @Test func detectsKOEvenWithExitCodeZero() async {
        let runner = FakeCommandRunner()
        runner.stub(["-s", "emulator-5554", "emu", "avd", "snapshot", "load", "missing"],
                    CommandResult(exitCode: 0, stdout: "KO: snapshot 'missing' does not exist\n"))
        do {
            try await android(runner).loadSnapshot(named: "missing", on: emulator)
            Issue.record("Expected an error")
        } catch let error as CommandError {
            let message = error.localizedDescription
            #expect(message.contains("couldn't load the snapshot \"missing\""))
            #expect(message.contains("snapshot 'missing' does not exist"))
            #expect(!message.contains(".emulator_console_auth_token"))
        } catch {
            Issue.record("Unexpected error \(error)")
        }
    }

    @Test func authProblemsMentionTheTokenFile() async {
        let runner = FakeCommandRunner()
        runner.stub(["-s", "emulator-5554", "emu", "avd", "snapshot", "list"],
                    CommandResult(exitCode: 0, stdout: "Android Console: Authentication required\nKO: unknown command, try 'help'\n"))
        do {
            _ = try await android(runner).listSnapshots(on: emulator)
            Issue.record("Expected an error")
        } catch {
            #expect(error.localizedDescription.contains("~/.emulator_console_auth_token"))
        }
    }

    @Test func adbFailuresAreExplained() async {
        let runner = FakeCommandRunner()
        runner.stub(["-s", "emulator-5554", "emu", "avd", "snapshot", "save", "x"],
                    CommandResult(exitCode: 1, stdout: "", stderr: "error: device 'emulator-5554' not found\n"))
        await #expect(throws: CommandError.failed(
            command: "adb -s emulator-5554 emu avd snapshot save x", exitCode: 1,
            message: "Couldn't save the snapshot \"x\": error: device 'emulator-5554' not found")) {
            try await android(runner).saveSnapshot(named: "x", on: emulator)
        }
    }

    @Test func consoleFailureParsing() {
        #expect(SnapshotsSupport.consoleFailure(stdout: "OK\n", stderr: "") == nil)
        #expect(SnapshotsSupport.consoleFailure(stdout: "KO\n", stderr: "") == "the emulator refused the command")
        #expect(SnapshotsSupport.consoleFailure(stdout: "", stderr: "KO: bad name") == "bad name")
        #expect(SnapshotsSupport.consoleFailure(stdout: "--  KOtag 741M\n", stderr: "") == nil)
    }

    // MARK: iOS

    @Test func iosIsUnsupportedAndSendsNothing() async {
        let runner = FakeCommandRunner()
        let ios = IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
        let reason = CommandError.unsupported(SnapshotsSupport.iosUnavailableReason)
        await #expect(throws: reason) { _ = try await ios.listSnapshots(on: simulator) }
        await #expect(throws: reason) { try await ios.saveSnapshot(named: "a", on: simulator) }
        await #expect(throws: reason) { try await ios.loadSnapshot(named: "a", on: simulator) }
        await #expect(throws: reason) { try await ios.deleteSnapshot(named: "a", on: simulator, allowQuickBoot: false) }
        #expect(runner.argumentLists.isEmpty)
        #expect(SnapshotsSupport.iosUnavailableReason.contains("no snapshot command"))
    }

    @Test func androidControllerRejectsIOSDevices() async {
        let runner = FakeCommandRunner()
        await #expect(throws: CommandError.self) { _ = try await android(runner).listSnapshots(on: simulator) }
        #expect(runner.argumentLists.isEmpty)
    }
}
