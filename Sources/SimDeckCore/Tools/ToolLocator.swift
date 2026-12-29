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

    /// Like `locateXcrun`, but only when an Xcode with `simctl` is installed.
    ///
    /// On a Mac without Xcode, `/usr/bin/xcrun` is a stub that opens macOS's
    /// "install command line developer tools" dialog every time it runs, so the
    /// app must not poll it. A path set in Settings is always trusted.
    public func locateXcrunIfXcodeInstalled(
        override: String? = nil,
        developerDirectory: String? = ToolLocator.activeDeveloperDirectory()
    ) -> URL? {
        if cleaned(override) != nil { return locateXcrun(override: override) }
        let directory = environment["DEVELOPER_DIR"].flatMap { $0.isEmpty ? nil : $0 } ?? developerDirectory
        guard let directory, isExecutable(join(directory, "usr/bin/simctl")) else { return nil }
        return locateXcrun()
    }

    /// The folder `xcode-select -p` reports, or nil when no developer tools are set up.
    /// `xcode-select -p` only reads the setting; unlike `xcrun` it never opens the install dialog.
    public static func activeDeveloperDirectory() -> String? {
        let tool = "/usr/bin/xcode-select"
        guard FileManager.default.isExecutableFile(atPath: tool) else { return nil }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = ["-p"]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        let path = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return path.isEmpty ? nil : path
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
