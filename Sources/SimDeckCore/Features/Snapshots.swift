import Foundation

/// One saved emulator state, as listed by `adb emu avd snapshot list`.
public struct SnapshotEntry: Sendable, Equatable, Identifiable, Hashable {
    /// The snapshot's name (the console calls it the tag).
    public var name: String
    /// The console's ID column. Recent emulators show `--` here.
    public var consoleID: String
    /// Size as the console prints it, such as `741M` or `741 MiB`, or nil when missing.
    public var size: String?
    /// When it was saved, as the console prints it, such as `2026-12-29 10:41:07`, or nil when missing.
    public var date: String?

    public var id: String { name }

    public init(name: String, consoleID: String = "--", size: String? = nil, date: String? = nil) {
        self.name = name
        self.consoleID = consoleID
        self.size = size
        self.date = date
    }

    /// True for the snapshot the emulator saves on close and loads on start (Quick Boot).
    public var isQuickBoot: Bool { name == SnapshotsSupport.quickBootName }
}

/// Devices whose whole state can be saved and restored.
public protocol SnapshotsCapable: Sendable {
    func listSnapshots(on device: Device) async throws -> [SnapshotEntry]
    func saveSnapshot(named name: String, on device: Device) async throws
    func loadSnapshot(named name: String, on device: Device) async throws
    /// Deleting the Quick Boot snapshot needs `allowQuickBoot`, so it isn't removed by accident.
    func deleteSnapshot(named name: String, on device: Device, allowQuickBoot: Bool) async throws
}

/// Texts, name checks and output parsing for emulator snapshots.
public enum SnapshotsSupport {
    /// The snapshot the emulator saves when it closes and loads when it starts.
    public static let quickBootName = "default_boot"
    public static let maxNameLength = 64

    public static let iosUnavailableReason =
        "iOS simulators can't save and restore snapshots: simctl has no snapshot command. "
        + "Erasing a simulator only resets it to factory settings. To keep a copy, shut the simulator down "
        + "and duplicate it in Xcode's Devices window (or with xcrun simctl clone)."

    /// Told to the user when the console refused a command, which often means it didn't accept adb's token.
    public static let consoleTokenHint =
        "If the emulator asks for a console token, check that ~/.emulator_console_auth_token exists "
        + "and is readable, or make it an empty file, then try again."

    /// A ready-to-use name such as `simdeck-2026-12-29-1041`.
    public static func defaultName(for date: Date = Date(), timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        func two(_ value: Int?) -> String {
            let number = value ?? 0
            return number < 10 ? "0\(number)" : String(number)
        }
        return "simdeck-\(parts.year ?? 0)-\(two(parts.month))-\(two(parts.day))-\(two(parts.hour))\(two(parts.minute))"
    }

    /// Checks a snapshot name and returns it trimmed, or throws a plain-words error.
    /// Names go to the emulator console as one word, so only letters, digits, `-`, `_` and `.` are allowed.
    public static func validatedName(_ raw: String) throws -> String {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            throw CommandError.invalidInput("Enter a name for the snapshot.")
        }
        guard name.count <= maxNameLength else {
            throw CommandError.invalidInput("Snapshot names can be at most \(maxNameLength) characters long.")
        }
        guard name.unicodeScalars.allSatisfy(isAllowed) else {
            throw CommandError.invalidInput(
                "Snapshot names can only use letters, digits, dashes (-), underscores (_) and dots (.), with no spaces.")
        }
        guard let first = name.unicodeScalars.first, first != ".", first != "-" else {
            throw CommandError.invalidInput("Snapshot names can't start with a dot or a dash.")
        }
        return name
    }

    private static func isAllowed(_ s: Unicode.Scalar) -> Bool {
        (s >= "a" && s <= "z") || (s >= "A" && s <= "Z") || (s >= "0" && s <= "9")
            || s == "-" || s == "_" || s == "."
    }

    /// Parses `adb -s <serial> emu avd snapshot list`. Expected output (the exact layout varies
    /// between emulator versions, so columns are found by content, not by position):
    ///
    ///     List of snapshots present on all disks:
    ///     ID        TAG                 VM SIZE                DATE       VM CLOCK
    ///     --        default_boot           741M 2026-12-29 09:12:44   00:03:12.517
    ///     OK
    ///
    /// Only lines after the `ID … TAG` header are read, so messages such as
    /// "There is no snapshot available." give an empty list.
    public static func parseList(_ text: String) -> [SnapshotEntry] {
        var entries: [SnapshotEntry] = []
        var seenHeader = false
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line == "OK" || line == "KO" || line.hasPrefix("KO:") || line.hasPrefix("KO ") {
                continue
            }
            let tokens = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            if tokens.first == "ID", tokens.contains("TAG") {
                seenHeader = true
                continue
            }
            guard seenHeader, tokens.count >= 2 else { continue }
            if let entry = parseRow(tokens) { entries.append(entry) }
        }
        return entries
    }

    private static let sizeUnits: Set<String> = ["B", "KiB", "MiB", "GiB", "TiB", "KB", "MB", "GB", "TB"]

    private static func parseRow(_ tokens: [String]) -> SnapshotEntry? {
        let id = tokens[0]
        guard let dateIndex = tokens.indices.dropFirst(2).first(where: { looksLikeDate(tokens[$0]) }) else {
            // No date column: take the second word as the name and keep nothing else.
            return SnapshotEntry(name: tokens[1], consoleID: id)
        }
        var date = tokens[dateIndex]
        if dateIndex + 1 < tokens.count, tokens[dateIndex + 1].contains(":") {
            date += " " + tokens[dateIndex + 1]
        }
        // The size is the word before the date, or two words when the unit is separate ("741 MiB").
        var sizeStart = dateIndex - 1
        guard sizeStart >= 2 else {
            return SnapshotEntry(name: tokens[1], consoleID: id, size: nil, date: date)
        }
        if sizeUnits.contains(tokens[sizeStart]), sizeStart - 1 >= 2 {
            sizeStart -= 1
        }
        let size = tokens[sizeStart..<dateIndex].joined(separator: " ")
        return SnapshotEntry(
            name: tokens[1..<sizeStart].joined(separator: " "), consoleID: id, size: size, date: date)
    }

    /// `YYYY-MM-DD`.
    private static func looksLikeDate(_ token: String) -> Bool {
        let parts = token.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2 else { return false }
        return parts.allSatisfy { $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }
    }

    /// `adb emu` can exit with 0 even when the console refused the command and printed `KO: ...`.
    /// Returns the console's reason when it did, or nil when the command went through.
    public static func consoleFailure(stdout: String, stderr: String) -> String? {
        for line in (stdout + "\n" + stderr).split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == "KO" || trimmed.hasPrefix("KO:") || trimmed.hasPrefix("KO ") {
                let reason = trimmed.dropFirst(2).drop(while: { $0 == ":" || $0 == " " })
                return reason.isEmpty ? "the emulator refused the command" : String(reason)
            }
        }
        return nil
    }

    /// True when a console refusal looks like a sign-in (token) problem. An unsigned-in console
    /// answers most commands with "unknown command", so that counts too.
    public static func isAuthProblem(_ reason: String) -> Bool {
        let lower = reason.lowercased()
        return lower.contains("auth") || lower.contains("token") || lower.contains("unknown command")
    }
}

extension AndroidEmulatorController {
    /// Builds `adb -s <serial> emu avd snapshot <arguments>`.
    public func snapshotCommand(_ serial: String, _ arguments: [String]) -> Command {
        emu(serial, ["avd", "snapshot"] + arguments)
    }

    /// Runs a snapshot console command and throws a plain-words error when the console
    /// prints `KO` (even with exit code 0) or adb fails.
    @discardableResult
    func runSnapshotConsole(_ serial: String, _ arguments: [String], doing what: String) async throws -> CommandResult {
        let command = snapshotCommand(serial, arguments)
        let result = try await runner.run(command)
        if let reason = SnapshotsSupport.consoleFailure(stdout: result.stdoutText, stderr: result.stderrText) {
            var message = "The emulator couldn't \(what): \(reason)."
            if SnapshotsSupport.isAuthProblem(reason) {
                message += " " + SnapshotsSupport.consoleTokenHint
            }
            throw CommandError.failed(command: command.description, exitCode: result.exitCode, message: message)
        }
        guard result.succeeded else {
            let detail = CommandError.bestMessage(stderr: result.stderrText, stdout: result.stdoutText)
            throw CommandError.failed(
                command: command.description,
                exitCode: result.exitCode,
                message: detail.isEmpty
                    ? "Couldn't \(what) (exit code \(result.exitCode))."
                    : "Couldn't \(what): \(detail)")
        }
        return result
    }
}

extension AndroidEmulatorController: SnapshotsCapable {
    public func listSnapshots(on device: Device) async throws -> [SnapshotEntry] {
        try Self.requireAndroid(device)
        let result = try await runSnapshotConsole(device.id, ["list"], doing: "list its snapshots")
        return SnapshotsSupport.parseList(result.stdoutText)
    }

    public func saveSnapshot(named name: String, on device: Device) async throws {
        try Self.requireAndroid(device)
        let name = try SnapshotsSupport.validatedName(name)
        guard name != SnapshotsSupport.quickBootName else {
            throw CommandError.invalidInput(
                "\"\(SnapshotsSupport.quickBootName)\" is the emulator's Quick Boot snapshot. Pick another name.")
        }
        try await runSnapshotConsole(device.id, ["save", name], doing: "save the snapshot \"\(name)\"")
    }

    public func loadSnapshot(named name: String, on device: Device) async throws {
        try Self.requireAndroid(device)
        let name = try SnapshotsSupport.validatedName(name)
        try await runSnapshotConsole(device.id, ["load", name], doing: "load the snapshot \"\(name)\"")
    }

    public func deleteSnapshot(named name: String, on device: Device, allowQuickBoot: Bool) async throws {
        try Self.requireAndroid(device)
        let name = try SnapshotsSupport.validatedName(name)
        if name == SnapshotsSupport.quickBootName, !allowQuickBoot {
            throw CommandError.invalidInput(
                "\"\(name)\" is the emulator's Quick Boot snapshot. Deleting it makes the next start a slower cold boot. "
                + "Confirm first to delete it.")
        }
        try await runSnapshotConsole(device.id, ["delete", name], doing: "delete the snapshot \"\(name)\"")
    }

    private static func requireAndroid(_ device: Device) throws {
        guard device.platform == .android else {
            throw CommandError.unsupported(SnapshotsSupport.iosUnavailableReason)
        }
    }
}

extension IOSSimulatorController: SnapshotsCapable {
    public func listSnapshots(on device: Device) async throws -> [SnapshotEntry] {
        throw CommandError.unsupported(SnapshotsSupport.iosUnavailableReason)
    }

    public func saveSnapshot(named name: String, on device: Device) async throws {
        throw CommandError.unsupported(SnapshotsSupport.iosUnavailableReason)
    }

    public func loadSnapshot(named name: String, on device: Device) async throws {
        throw CommandError.unsupported(SnapshotsSupport.iosUnavailableReason)
    }

    public func deleteSnapshot(named name: String, on device: Device, allowQuickBoot: Bool) async throws {
        throw CommandError.unsupported(SnapshotsSupport.iosUnavailableReason)
    }
}
