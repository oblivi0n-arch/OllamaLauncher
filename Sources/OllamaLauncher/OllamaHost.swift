import Foundation

public enum OllamaHost {
    public static let defaultPort = 11434

    /// Reads the address the way `OLLAMA_HOST` does: without a scheme it's `http`
    /// on 11434, with `http://` or `https://` the scheme's own port.
    public static func baseURL(from host: String) -> URL? {
        let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasScheme = trimmed.contains("://")

        guard
            var components = URLComponents(string: hasScheme ? trimmed : "http://\(trimmed)"),
            let scheme = components.scheme, ["http", "https"].contains(scheme),
            components.host?.isEmpty == false
        else { return nil }

        if !hasScheme, components.port == nil {
            components.port = defaultPort
        }
        return components.url
    }

    public static func isLocal(_ host: String) -> Bool {
        guard let name = baseURL(from: host)?.host() else { return false }
        return ["127.0.0.1", "localhost", "::1"].contains(name)
    }

    /// `host:port` in the form `ollama serve` reads from OLLAMA_HOST.
    public static func bindAddress(from host: String) -> String? {
        guard let url = baseURL(from: host), let name = url.host() else { return nil }
        let port = url.port ?? (url.scheme == "https" ? 443 : 80)
        return "\(name):\(port)"
    }
}
