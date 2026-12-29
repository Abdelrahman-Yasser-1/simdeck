import Foundation

/// Saves a PNG picture of what a device's screen shows right now.
public protocol ScreenshotCapable: Sendable {
    /// Writes a PNG of `device`'s screen to `url`, replacing any file already there.
    func takeScreenshot(on device: Device, to url: URL) async throws
}

extension IOSSimulatorController: ScreenshotCapable {
    public func takeScreenshot(on device: Device, to url: URL) async throws {
        // simctl writes the file itself: xcrun simctl io <udid> screenshot --type=png <path>
        try await runner.runChecked(simctl(["io", device.id, "screenshot", "--type=png", url.path]))
    }
}

extension AndroidEmulatorController: ScreenshotCapable {
    public func takeScreenshot(on device: Device, to url: URL) async throws {
        // `exec-out` passes the bytes through untouched (`shell` can turn \n into \r\n and break the PNG).
        let result = try await runner.runChecked(adb(device.id, ["exec-out", "screencap", "-p"]))
        try ScreenshotPNG.validate(result.stdout)
        do {
            try result.stdout.write(to: url, options: .atomic)
        } catch {
            throw CommandError.invalidOutput(
                "Couldn't save the screenshot to \(url.path): \(error.localizedDescription)")
        }
    }
}

/// Checks that bytes from a device really are a PNG picture.
public enum ScreenshotPNG {
    /// Every PNG file starts with these 8 bytes.
    public static let signature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]

    public static func isPNG(_ data: Data) -> Bool {
        data.count > signature.count && Array(data.prefix(signature.count)) == signature
    }

    /// Throws a plain-words error when `data` is empty or isn't a PNG.
    public static func validate(_ data: Data) throws {
        guard !data.isEmpty else {
            throw CommandError.invalidOutput(
                "The emulator sent back an empty screenshot. Make sure it has finished starting up, then try again.")
        }
        guard isPNG(data) else {
            throw CommandError.invalidOutput(
                "The emulator didn't send back a PNG picture, so the screenshot wasn't saved. Try again.")
        }
    }
}

/// File names for saved screenshots, such as "SimDeck iPhone 16 Pro 2026-12-29 at 10.41.05.png".
public enum ScreenshotNaming {
    /// A file name made from the device name and the time, safe to use on macOS.
    public static func fileName(deviceName: String, date: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let name = cleaned(deviceName)
        let parts = ["SimDeck", name, formatter.string(from: date)].filter { !$0.isEmpty }
        return parts.joined(separator: " ") + ".png"
    }

    /// `folder/fileName`, or `folder/<name> 2.png`, `<name> 3.png`… when that file already exists,
    /// so two screenshots taken in the same second don't overwrite each other.
    public static func uniqueURL(in folder: URL, fileName: String, fileManager: FileManager = .default) -> URL {
        let first = folder.appendingPathComponent(fileName)
        guard fileManager.fileExists(atPath: first.path) else { return first }
        let base = (fileName as NSString).deletingPathExtension
        let ext = (fileName as NSString).pathExtension
        var number = 2
        while true {
            let candidate = folder.appendingPathComponent(ext.isEmpty ? "\(base) \(number)" : "\(base) \(number).\(ext)")
            if !fileManager.fileExists(atPath: candidate.path) { return candidate }
            number += 1
        }
    }

    /// Replaces characters that are bad in file names (/ : \ and control characters)
    /// with spaces, squeezes repeated spaces and drops leading dots.
    static func cleaned(_ deviceName: String) -> String {
        let bad = CharacterSet(charactersIn: "/:\\*?\"<>|").union(.controlCharacters).union(.newlines)
        let replaced = String(String.UnicodeScalarView(deviceName.unicodeScalars.map { bad.contains($0) ? " " : $0 }))
        var words = replaced.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        while words.hasPrefix(".") { words.removeFirst() }
        return words.trimmingCharacters(in: .whitespaces)
    }
}
