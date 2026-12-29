import Foundation

/// Helpers for text that passes through the emulator's shell (`adb shell ...`).
public enum AndroidShell {
    /// Wraps a value in single quotes so the device shell treats it as one literal word.
    /// `it's` becomes `'it'\''s'`.
    public static func quote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
