import Testing
import Foundation
import OllamaLauncher

@Suite("OllamaHost — the address typed in Settings, read like OLLAMA_HOST")
struct OllamaHostTests {

    @Test("Builds the chat URL the way Ollama reads its own address", arguments: [
        ("http://127.0.0.1:11434",      "http://127.0.0.1:11434/api/chat"),
        ("  http://127.0.0.1:11434  ",  "http://127.0.0.1:11434/api/chat"),
        ("http://127.0.0.1:11434/",     "http://127.0.0.1:11434/api/chat"),
        ("127.0.0.1:11434",             "http://127.0.0.1:11434/api/chat"),
        ("localhost",                   "http://localhost:11434/api/chat"),
        ("http://localhost",            "http://localhost/api/chat"),
        ("https://ollama.example.com",  "https://ollama.example.com/api/chat"),
        ("http://192.168.1.20:11500",   "http://192.168.1.20:11500/api/chat"),
    ])
    func chatURL(host: String, expected: String) {
        let url = OllamaHost.baseURL(from: host)?.appending(path: "api/chat")

        #expect(url?.absoluteString == expected)
    }

    @Test("Refuses what isn't an HTTP address", arguments: ["", "   ", "http://", "ftp://127.0.0.1:11434", "not a host"])
    func refusesInvalid(host: String) {
        #expect(OllamaHost.baseURL(from: host) == nil)
    }

    @Test("Starts Ollama on the address the app will talk to", arguments: [
        ("localhost",              "localhost:11434"),
        ("127.0.0.1:11500",        "127.0.0.1:11500"),
        ("http://127.0.0.1:11434", "127.0.0.1:11434"),
        ("http://localhost",       "localhost:80"),
    ])
    func bindAddress(host: String, expected: String) {
        #expect(OllamaHost.bindAddress(from: host) == expected)
    }

    @Test("Tells this Mac from another machine", arguments: [
        ("localhost:11434",           true),
        ("http://127.0.0.1:11434",    true),
        ("http://192.168.1.20:11434", false),
        ("https://ollama.example.com", false),
    ])
    func isLocal(host: String, expected: Bool) {
        #expect(OllamaHost.isLocal(host) == expected)
    }
}
