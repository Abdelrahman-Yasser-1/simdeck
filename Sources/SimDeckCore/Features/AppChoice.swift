import Foundation

public struct AppChoice: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    public func matches(_ query: String) -> Bool {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return term.isEmpty || name.localizedStandardContains(term) || id.localizedStandardContains(term)
    }

    public static func manual(_ text: String, name: String, platform: DevicePlatform) throws -> Self {
        let id = try TargetApp(iosBundleID: text, androidPackage: text).requireIdentifier(for: platform)
        return Self(id: id, name: name.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    public static func savedOnly(_ saved: [Self], installed: [Self]) -> [Self] {
        let ids = Set(installed.map(\.id))
        return saved.filter { !ids.contains($0.id) }
    }

    static func ordered(_ apps: [Self]) -> [Self] {
        apps.sorted {
            let a = $0.name.isEmpty ? $0.id : $0.name
            let b = $1.name.isEmpty ? $1.id : $1.name
            let order = a.localizedStandardCompare(b)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }
}

extension IOSSimulatorController {
    public func installedApps(on device: Device) async throws -> [AppChoice] {
        let result = try await runner.runChecked(simctl(["listapps", device.id]))
        let plist = try AppInfoOpenStepParser.parseDictionary(result.stdoutText)
        return AppChoice.ordered(plist.compactMap { key, value in
            guard let info = value.dictionary else { return nil }
            let name = ["CFBundleDisplayName", "CFBundleName", "CFBundleExecutable"]
                .compactMap { info[$0]?.string?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty } ?? ""
            return AppChoice(id: key, name: name)
        })
    }
}

extension AndroidEmulatorController {
    public func installedApps(on device: Device, helper: URL?) async throws -> [AppChoice] {
        let result = try await runner.runChecked(shell(device.id, "pm list packages --user current"))
        let ids = Set(result.stdoutText.split(whereSeparator: \.isNewline)
            .filter { $0.hasPrefix("package:") }.map { String($0.dropFirst(8)) }.filter { !$0.isEmpty })
        var labels = [String: String]()
        if !ids.isEmpty, let helper, !Task.isCancelled {
            labels = await appLabels(on: device.id, helper: helper)
        }
        return AppChoice.ordered(ids.map { AppChoice(id: $0, name: labels[$0] ?? "") })
    }

    // PackageManager resolves localized labels without copying hundreds of APKs to the Mac.
    // Keep package selection available on images that disallow app_process.
    private func appLabels(on serial: String, helper: URL) async -> [String: String] {
        let path = "/data/local/tmp/simdeck-\(UUID().uuidString).dex"
        let push = adb(serial, ["push", helper.path, path])
        let run = shell(serial, "chmod 444 \(path) && CLASSPATH=\(path) app_process / SimDeckLabels")
        var labels = [String: String]()
        if (try? await runner.runChecked(push)) != nil,
           let result = try? await runner.runChecked(run) {
            for row in result.stdoutText.split(whereSeparator: \.isNewline) {
                let parts = row.split(separator: "\t", maxSplits: 1)
                if parts.count == 2 { labels[String(parts[0])] = String(parts[1]) }
            }
        }
        _ = try? await runner.run(shell(serial, "rm -f \(path)"))
        return labels
    }
}
