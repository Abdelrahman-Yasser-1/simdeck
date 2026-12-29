import Foundation

/// Checks app identifiers before they go into a command line.
public enum AppIdentifier {
    /// iOS bundle IDs: letters, digits, dots and hyphens, such as `com.example.App`.
    public static func isValidBundleID(_ value: String) -> Bool {
        !value.isEmpty && value.count <= 255
            && value.unicodeScalars.allSatisfy { isASCIIAlphanumeric($0) || $0 == "." || $0 == "-" }
            && !value.hasPrefix(".") && !value.hasSuffix(".")
    }

    /// Android package names: two or more dot-separated parts of letters, digits and underscores,
    /// each starting with a letter, such as `com.example.app`.
    public static func isValidPackageName(_ value: String) -> Bool {
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 2, value.count <= 255 else { return false }
        return parts.allSatisfy { part in
            guard let first = part.unicodeScalars.first, isASCIILetter(first) else { return false }
            return part.unicodeScalars.allSatisfy { isASCIIAlphanumeric($0) || $0 == "_" }
        }
    }

    private static func isASCIILetter(_ s: Unicode.Scalar) -> Bool {
        (s >= "a" && s <= "z") || (s >= "A" && s <= "Z")
    }

    private static func isASCIIAlphanumeric(_ s: Unicode.Scalar) -> Bool {
        isASCIILetter(s) || (s >= "0" && s <= "9")
    }
}
