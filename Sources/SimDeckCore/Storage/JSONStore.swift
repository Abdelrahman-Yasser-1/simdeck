import Foundation

/// Saves one Codable value as a JSON file, such as saved deep links or places.
public struct JSONStore<Value: Codable & Sendable>: Sendable {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// `~/Library/Application Support/SimDeck/<name>.json` on macOS.
    public init(named name: String) {
        self.init(fileURL: JSONStore.defaultDirectory().appendingPathComponent("\(name).json"))
    }

    public static func defaultDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("SimDeck", isDirectory: true)
    }

    /// The saved value, or `defaultValue` when nothing is saved yet or the file can't be read.
    public func load(default defaultValue: Value) -> Value {
        guard let data = try? Data(contentsOf: fileURL) else { return defaultValue }
        return (try? JSONDecoder().decode(Value.self, from: data)) ?? defaultValue
    }

    public func save(_ value: Value) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(value)
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
    }
}
