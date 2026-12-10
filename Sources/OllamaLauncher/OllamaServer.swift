import Foundation
import Observation

/// Checks, starts and stops a local Ollama server.
@MainActor
@Observable
public final class OllamaServer {
    public private(set) var state: OllamaState = .unknown
    public private(set) var isChecking = false

    /// The address the app talks to, as typed in its settings.
    /// After changing it, call `check()`.
    public var host: String

    @ObservationIgnored let executableCandidates: [URL]
    @ObservationIgnored private let fetchModels: @Sendable (URL) async throws -> [OllamaModel]

    public convenience init(
        host: String,
        executableCandidates: [URL] = OllamaExecutable.defaultCandidates
    ) {
        self.init(
            host: host,
            executableCandidates: executableCandidates,
            fetchModels: { try await OllamaServer.fetchModels(at: $0) }
        )
    }

    init(
        host: String,
        executableCandidates: [URL],
        fetchModels: @escaping @Sendable (URL) async throws -> [OllamaModel]
    ) {
        self.host = host
        self.executableCandidates = executableCandidates
        self.fetchModels = fetchModels
    }

    /// Asks the server whether it's running and which models it has.
    public func check() async {
        guard let baseURL = OllamaHost.baseURL(from: host) else {
            state = .invalidHost
            return
        }

        isChecking = true
        defer { isChecking = false }

        if let models = try? await fetchModels(baseURL) {
            state = .running(models: models)
        } else if OllamaHost.isLocal(host), OllamaExecutable.find(in: executableCandidates) == nil {
            state = .notInstalled
        } else if state != .starting {
            state = .unreachable
        }
    }

    // MARK: - Talking to the server

    private struct TagsResponse: Decodable {
        let models: [OllamaModel]
    }

    nonisolated static func fetchModels(at baseURL: URL) async throws -> [OllamaModel] {
        var request = URLRequest(url: baseURL.appending(path: "api/tags"))
        request.timeoutInterval = 3

        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(TagsResponse.self, from: data)
            .models
            .sorted { $0.name < $1.name }
    }
}
