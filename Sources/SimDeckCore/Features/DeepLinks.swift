import Foundation

/// Opens a link (custom scheme or universal/app link) on a device, as if the user tapped it.
public protocol DeepLinkCapable: Sendable {
    /// Opens `url` on `device`. On Android, `package` limits the link to that app
    /// (ignored when nil or empty). iOS can't aim a link at one app, so it's ignored there.
    func openDeepLink(_ url: String, on device: Device, package: String?) async throws
}

// MARK: - URL checks

public enum DeepLinkURL {
    /// The link with surrounding spaces removed, or a plain-words error when it can't be opened.
    /// A link needs a scheme such as `myapp:` or `https:` and must fit on one line.
    public static func validate(_ raw: String) throws -> String {
        let url = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !url.isEmpty else {
            throw CommandError.invalidInput("Type a link first, such as myapp://home.")
        }
        guard !url.unicodeScalars.contains(where: { CharacterSet.newlines.contains($0) || $0 == "\0" }) else {
            throw CommandError.invalidInput("A link must fit on one line.")
        }
        guard hasScheme(url) else {
            throw CommandError.invalidInput("The link needs a scheme at the start, such as myapp:// or https://.")
        }
        return url
    }

    /// True when the text starts with a scheme: a letter, then letters, digits, `+`, `.` or `-`, then `:`.
    public static func hasScheme(_ url: String) -> Bool {
        guard let colon = url.firstIndex(of: ":") else { return false }
        let scheme = url[..<colon].unicodeScalars
        guard let first = scheme.first, DeepLinkTemplate.isASCIILetter(first) else { return false }
        return scheme.allSatisfy { DeepLinkTemplate.isASCIIAlphanumeric($0) || $0 == "+" || $0 == "." || $0 == "-" }
    }
}

// MARK: - Templates

/// Links with `{name}` placeholders, such as `myapp://product/{id}?ref={source}`.
public enum DeepLinkTemplate {
    private enum Piece: Equatable {
        case text(String)
        case placeholder(String)
    }

    /// The placeholder names in the order they first appear, each listed once.
    /// Names are letters, digits, `_` and `-`. Other braces are left as plain text.
    public static func placeholders(in template: String) -> [String] {
        var seen = Set<String>()
        var names: [String] = []
        for case .placeholder(let name) in pieces(of: template) where seen.insert(name).inserted {
            names.append(name)
        }
        return names
    }

    /// Placeholders that have no value (missing or empty) in `values`.
    public static func missingValues(in template: String, values: [String: String]) -> [String] {
        placeholders(in: template).filter { (values[$0] ?? "").isEmpty }
    }

    /// Puts each value in its placeholder, percent-encoded so it's safe anywhere in a URL
    /// (everything except letters, digits, `-`, `.`, `_` and `~` is encoded).
    /// Throws when a placeholder has no value or an empty one.
    public static func fill(_ template: String, values: [String: String]) throws -> String {
        let missing = missingValues(in: template, values: values)
        guard missing.isEmpty else {
            let list = missing.map { "{\($0)}" }.joined(separator: ", ")
            throw CommandError.invalidInput("Enter a value for \(list).")
        }
        return pieces(of: template).map { piece in
            switch piece {
            case .text(let text): return text
            case .placeholder(let name): return percentEncode(values[name] ?? "")
            }
        }.joined()
    }

    /// Checks that a template can become a link once filled: it needs a scheme and one line.
    public static func validate(_ template: String) throws -> String {
        let trimmed = template.trimmingCharacters(in: .whitespacesAndNewlines)
        var sample: [String: String] = [:]
        for name in placeholders(in: trimmed) { sample[name] = "x" }
        _ = try DeepLinkURL.validate(try fill(trimmed, values: sample))
        return trimmed
    }

    /// Encodes every byte except unreserved URL characters (RFC 3986): `A-Z a-z 0-9 - . _ ~`.
    public static func percentEncode(_ value: String) -> String {
        var out = ""
        for byte in value.utf8 {
            let scalar = Unicode.Scalar(byte)
            if byte < 0x80, isASCIIAlphanumeric(scalar) || scalar == "-" || scalar == "." || scalar == "_" || scalar == "~" {
                out.unicodeScalars.append(scalar)
            } else {
                out += "%" + String(byte, radix: 16, uppercase: true).leftPadded(to: 2)
            }
        }
        return out
    }

    private static func pieces(of template: String) -> [Piece] {
        var result: [Piece] = []
        var text = ""
        let scalars = Array(template.unicodeScalars)
        var index = 0
        while index < scalars.count {
            let scalar = scalars[index]
            if scalar == "{", let close = closingBrace(in: scalars, after: index) {
                if !text.isEmpty { result.append(.text(text)); text = "" }
                var name = ""
                name.unicodeScalars.append(contentsOf: scalars[(index + 1)..<close])
                result.append(.placeholder(name))
                index = close + 1
            } else {
                text.unicodeScalars.append(scalar)
                index += 1
            }
        }
        if !text.isEmpty { result.append(.text(text)) }
        return result
    }

    /// The index of the `}` that ends a valid placeholder name starting after `open`, if any.
    private static func closingBrace(in scalars: [Unicode.Scalar], after open: Int) -> Int? {
        var index = open + 1
        while index < scalars.count {
            let scalar = scalars[index]
            if scalar == "}" { return index > open + 1 ? index : nil }
            guard isNameCharacter(scalar) else { return nil }
            index += 1
        }
        return nil
    }

    static func isNameCharacter(_ s: Unicode.Scalar) -> Bool {
        isASCIIAlphanumeric(s) || s == "_" || s == "-"
    }

    static func isASCIILetter(_ s: Unicode.Scalar) -> Bool {
        (s >= "a" && s <= "z") || (s >= "A" && s <= "Z")
    }

    static func isASCIIAlphanumeric(_ s: Unicode.Scalar) -> Bool {
        isASCIILetter(s) || (s >= "0" && s <= "9")
    }
}

private extension String {
    func leftPadded(to length: Int) -> String {
        count >= length ? self : String(repeating: "0", count: length - count) + self
    }
}

// MARK: - Saved links

/// A link the user saved, possibly with `{name}` placeholders.
public struct SavedDeepLink: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var template: String

    public init(id: UUID = UUID(), name: String, template: String) {
        self.id = id
        self.name = name
        self.template = template
    }

    public var placeholders: [String] { DeepLinkTemplate.placeholders(in: template) }
}

/// Keeps saved links in `deep-links.json`.
public struct DeepLinkStore: Sendable {
    public let store: JSONStore<[SavedDeepLink]>

    public init(store: JSONStore<[SavedDeepLink]> = JSONStore(named: "deep-links")) {
        self.store = store
    }

    public init(fileURL: URL) {
        self.init(store: JSONStore(fileURL: fileURL))
    }

    public func load() -> [SavedDeepLink] {
        store.load(default: [])
    }

    public func save(_ links: [SavedDeepLink]) throws {
        try store.save(links)
    }
}

// MARK: - Android output

public enum DeepLinkAndroidOutput {
    /// `am start` can exit 0 and still print `Error: ...`. Returns a plain-words error when it did.
    public static func error(stdout: String, stderr: String, package: String?) -> CommandError? {
        let lines = (stdout + "\n" + stderr)
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        let errorLines = lines.filter { $0.hasPrefix("Error") }
        guard !errorLines.isEmpty else { return nil }
        if errorLines.contains(where: { $0.contains("unable to resolve Intent") }) {
            if let package {
                return .invalidInput("The app \(package) isn't installed or doesn't handle this link.")
            }
            return .invalidInput("No app on the emulator handles this link.")
        }
        // Prefer the line with a reason ("Error: ...") over a bare "Error type 3".
        let best = errorLines.last(where: { $0.hasPrefix("Error:") }) ?? errorLines[errorLines.count - 1]
        var reason = best
        if reason.hasPrefix("Error:") {
            reason = String(reason.dropFirst("Error:".count)).trimmingCharacters(in: .whitespaces)
        }
        return .invalidInput("The emulator couldn't open the link: \(reason)")
    }
}

// MARK: - Controllers

extension IOSSimulatorController: DeepLinkCapable {
    /// The `simctl openurl` command for a link.
    public func openDeepLinkCommand(_ url: String, udid: String) -> Command {
        simctl(["openurl", udid, url])
    }

    public func openDeepLink(_ url: String, on device: Device, package: String?) async throws {
        let link = try DeepLinkURL.validate(url)
        let command = openDeepLinkCommand(link, udid: device.id)
        let result = try await runner.run(command)
        guard result.succeeded else {
            let message = CommandError.bestMessage(stderr: result.stderrText, stdout: result.stdoutText)
            // -10814 is "no app found" from Launch Services.
            if message.contains("-10814") {
                throw CommandError.invalidInput("No app on the simulator handles this link.")
            }
            throw CommandError.failed(command: command.description, exitCode: result.exitCode, message: message)
        }
    }
}

extension AndroidEmulatorController: DeepLinkCapable {
    /// The line run by the emulator's shell, with the link quoted as one word.
    public static func deepLinkShellLine(_ url: String, package: String?) throws -> String {
        var line = "am start -W -a android.intent.action.VIEW -d \(AndroidShell.quote(url))"
        if let package = normalizedPackage(package) {
            guard AppIdentifier.isValidPackageName(package) else {
                throw CommandError.invalidInput(
                    "\"\(package)\" doesn't look like a valid Android package name. Fix it under Target app, or clear it.")
            }
            line += " \(package)"
        }
        return line
    }

    public func openDeepLink(_ url: String, on device: Device, package: String?) async throws {
        let link = try DeepLinkURL.validate(url)
        let package = Self.normalizedPackage(package)
        let command = shell(device.id, try Self.deepLinkShellLine(link, package: package))
        let result = try await runner.run(command)
        if let error = DeepLinkAndroidOutput.error(stdout: result.stdoutText, stderr: result.stderrText, package: package) {
            throw error
        }
        guard result.succeeded else {
            throw CommandError.failed(
                command: command.description, exitCode: result.exitCode,
                message: CommandError.bestMessage(stderr: result.stderrText, stdout: result.stdoutText))
        }
    }

    private static func normalizedPackage(_ package: String?) -> String? {
        guard let trimmed = package?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}
