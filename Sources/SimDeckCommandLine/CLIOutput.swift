import Foundation

/// A JSON value. Objects are printed with sorted keys, so output stays the same run to run.
public enum CLIJSON: Sendable, Equatable, Encodable {
    case string(String)
    case int(Int64)
    case double(Double)
    case bool(Bool)
    case null
    case array([CLIJSON])
    case object([String: CLIJSON])

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .int(let value): try container.encode(value)
        case .double(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        case .null: try container.encodeNil()
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }

    /// `.string(value)`, or `.null` when there's no value.
    public static func optional(_ value: String?) -> CLIJSON {
        value.map(CLIJSON.string) ?? .null
    }

    /// Pretty-printed with sorted keys and a final newline.
    public func rendered() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(self) else { return "null\n" }
        return String(decoding: data, as: UTF8.self) + "\n"
    }
}

/// What a command produced.
public struct CLIOutput: Sendable, Equatable {
    /// Printed to standard output without `--json`. One fact per line.
    public var text: String
    /// Printed with `--json`. When nil, `{"message": text}` (plus the device) is printed.
    public var json: CLIJSON?
    /// Side notes for people, printed to standard error so they never mix with the result.
    public var notes: [String]
    /// The device the command acted on, if any. Added to the default JSON.
    public var deviceID: String?

    public init(text: String, json: CLIJSON? = nil, notes: [String] = [], deviceID: String? = nil) {
        self.text = text
        self.json = json
        self.notes = notes
        self.deviceID = deviceID
    }

    func stdout(json useJSON: Bool) -> String {
        guard useJSON else {
            return text.isEmpty || text.hasSuffix("\n") ? text : text + "\n"
        }
        if let json { return json.rendered() }
        var object: [String: CLIJSON] = ["message": .string(text)]
        if let deviceID { object["device"] = .string(deviceID) }
        return CLIJSON.object(object).rendered()
    }
}

/// The finished run: what to print where, and how to exit.
public struct CLIResult: Sendable, Equatable {
    public var exitCode: Int32
    public var stdout: String
    public var stderr: String

    public init(exitCode: Int32, stdout: String = "", stderr: String = "") {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }
}
