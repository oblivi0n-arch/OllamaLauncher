import Foundation

/// Remembers which `ollama serve` the app started, so a later launch can stop it
/// if the app quit without stopping it itself.
struct LaunchRecord {
    let url: URL

    func save(_ identity: ProcessIdentity) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try JSONEncoder().encode(identity).write(to: url, options: .atomic)
    }

    func read() -> ProcessIdentity? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(ProcessIdentity.self, from: data)
    }

    func clear() {
        try? FileManager.default.removeItem(at: url)
    }

    /// The recorded process, if it's still running and is still the same process:
    /// same PID, same name and same start time.
    func runningProcess() -> ProcessIdentity? {
        guard let saved = read(),
              ProcessInspector.identity(of: saved.pid) == saved
        else { return nil }
        return saved
    }
}
