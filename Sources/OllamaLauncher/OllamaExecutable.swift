import Foundation

/// Finds the `ollama` executable on this Mac.
public enum OllamaExecutable {
    /// Where Homebrew (Apple silicon, then Intel) and the Ollama app put the executable,
    /// in the order they're checked.
    public static let defaultCandidates: [URL] = [
        URL(filePath: "/opt/homebrew/bin/ollama"),
        URL(filePath: "/usr/local/bin/ollama"),
        URL(filePath: "/Applications/Ollama.app/Contents/Resources/ollama")
    ]

    /// The first candidate that exists and can be run, or `nil` if none can.
    public static func find(in candidates: [URL] = defaultCandidates) -> URL? {
        candidates.first {
            FileManager.default.isExecutableFile(atPath: $0.path(percentEncoded: false))
        }
    }
}
