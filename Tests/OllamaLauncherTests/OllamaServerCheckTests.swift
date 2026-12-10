import Testing
import Foundation
@testable import OllamaLauncher

@MainActor
@Suite("OllamaServer.check — reading the server's state")
struct OllamaServerCheckTests {
    private struct NoAnswer: Error {}

    nonisolated private static let models = [OllamaModel(name: "qwen3.5:9b", size: 1)]
    private static let runnable = [URL(filePath: "/bin/sleep")]

    private static let unusedRecord = FileManager.default.temporaryDirectory
        .appending(path: "unused-ollama.json")

    private func server(
        host: String = "localhost",
        executables: [URL] = runnable,
        answers: Bool
    ) -> OllamaServer {
        OllamaServer(host: host, launchRecord: Self.unusedRecord, executableCandidates: executables) { _ in
            guard answers else { throw NoAnswer() }
            return Self.models
        }
    }

    @Test("Reports the models when the server answers")
    func running() async {
        let server = server(answers: true)

        await server.check()

        #expect(server.state == .running(models: Self.models))
        #expect(!server.isChecking)
    }

    @Test("Reports an address that isn't HTTP as invalid")
    func invalidHost() async {
        let server = server(host: "ftp://localhost", answers: true)

        await server.check()

        #expect(server.state == .invalidHost)
    }

    @Test("Reports a local server with no ollama on this Mac as not installed")
    func notInstalled() async {
        let server = server(executables: [], answers: false)

        await server.check()

        #expect(server.state == .notInstalled)
    }

    @Test("Reports a silent local server as unreachable when ollama is installed")
    func unreachableLocal() async {
        let server = server(answers: false)

        await server.check()

        #expect(server.state == .unreachable)
    }

    @Test("Reports a silent remote server as unreachable, whatever is installed here")
    func unreachableRemote() async {
        let server = server(host: "http://192.168.1.20:11434", executables: [], answers: false)

        await server.check()

        #expect(server.state == .unreachable)
    }
}
