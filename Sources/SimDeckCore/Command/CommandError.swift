import Foundation

/// Errors shown to the user in plain words.
public enum CommandError: Error, Equatable, LocalizedError {
    case toolNotFound(String)
    case launchFailed(command: String, reason: String)
    case failed(command: String, exitCode: Int32, message: String)
    case invalidOutput(String)
    case invalidInput(String)
    case unsupported(String)

    public var errorDescription: String? {
        switch self {
        case .toolNotFound(let message):
            return message
        case .launchFailed(let command, let reason):
            return "Couldn't start \(command): \(reason)"
        case .failed(_, let exitCode, let message):
            return message.isEmpty ? "The command failed (exit code \(exitCode))." : message
        case .invalidOutput(let message), .invalidInput(let message), .unsupported(let message):
            return message
        }
    }

    /// Picks the most useful line to show: stderr first, then stdout.
    public static func bestMessage(stderr: String, stdout: String) -> String {
        let candidates = [stderr, stdout].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        return candidates.first { !$0.isEmpty } ?? ""
    }
}
