import Foundation

/// A model installed on the Ollama server, as listed by `/api/tags`.
public struct OllamaModel: Identifiable, Hashable, Decodable, Sendable {
    /// The model's name, e.g. `qwen3.5:9b`.
    public let name: String

    /// The model's size on disk, in bytes.
    public let size: Int64

    public var id: String { name }
}

/// What the launcher currently knows about the Ollama server.
public enum OllamaState: Equatable, Sendable {
    /// Not checked yet.
    case unknown

    /// The host address isn't a valid HTTP address.
    case invalidHost

    /// The host is local, but no `ollama` executable was found.
    case notInstalled

    /// No server answers at the host.
    case unreachable

    /// `ollama serve` was launched and the launcher is waiting for it to answer.
    case starting

    /// The server answers. `models` are the models installed on it, sorted by name.
    case running(models: [OllamaModel])

    /// Starting the server failed.
    case failed(OllamaFailure)
}

/// Why starting the Ollama server failed.
public enum OllamaFailure: Error, Equatable, Sendable {
    /// The system refused to run the `ollama` executable.
    /// `reason` is the system's own description of why.
    case launchFailed(reason: String)

    /// `ollama serve` exited before the server started answering.
    case exitedEarly

    /// The server didn't answer within the start timeout.
    case startTimedOut
}
