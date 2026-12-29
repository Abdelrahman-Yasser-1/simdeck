import Foundation

/// Finds `xcrun` and `adb`. Apps opened from Finder don't inherit the shell's PATH,
/// so this checks the usual install places and lets the user override each path.
public struct ToolLocator: Sendable {
    public var environment: [String: String]
    public var homeDirectory: URL
    public var isExecutable: @Sendable (String) -> Bool

    public init(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        isExecutable: @escaping @Sendable (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }
    ) {
        self.environment = environment
        self.homeDirectory = homeDirectory
        self.isExecutable = isExecutable
    }

    /// Places checked for `xcrun`, in order.
    public func xcrunCandidates(override: String?) -> [String] {
        var paths: [String] = []
        if let override = cleaned(override) { return [override] }
        paths.append("/usr/bin/xcrun")
        return paths
    }

    /// Places checked for `adb`, in order.
    public func adbCandidates(override: String?) -> [String] {
        if let override = cleaned(override) { return [override] }
        var paths: [String] = []
        for key in ["ANDROID_HOME", "ANDROID_SDK_ROOT"] {
            if let root = environment[key], !root.isEmpty {
                paths.append(join(root, "platform-tools/adb"))
            }
        }
        paths.append(join(homeDirectory.path, "Library/Android/sdk/platform-tools/adb"))
        paths.append("/opt/homebrew/bin/adb")
        paths.append("/usr/local/bin/adb")
        var seen = Set<String>()
        return paths.filter { seen.insert($0).inserted }
    }

    public func locateXcrun(override: String? = nil) -> URL? {
        xcrunCandidates(override: override).first(where: isExecutable).map { URL(fileURLWithPath: $0) }
    }

    public func locateAdb(override: String? = nil) -> URL? {
        adbCandidates(override: override).first(where: isExecutable).map { URL(fileURLWithPath: $0) }
    }

    private func cleaned(_ override: String?) -> String? {
        guard let raw = override?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        if raw == "~" { return homeDirectory.path }
        if raw.hasPrefix("~/") { return join(homeDirectory.path, String(raw.dropFirst(2))) }
        return raw
    }

    private func join(_ base: String, _ rest: String) -> String {
        base.hasSuffix("/") ? base + rest : base + "/" + rest
    }
}
