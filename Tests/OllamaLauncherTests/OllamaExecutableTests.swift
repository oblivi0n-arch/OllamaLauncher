import Testing
import Foundation
import OllamaLauncher

@Suite("OllamaExecutable — finding ollama on this Mac")
final class OllamaExecutableTests {
    private let folder: URL

    init() throws {
        folder = FileManager.default.temporaryDirectory
            .appending(path: "OllamaExecutableTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    private func file(_ name: String, executable: Bool) throws -> URL {
        let url = folder.appending(path: name)
        try Data().write(to: url)
        try FileManager.default.setAttributes(
            [.posixPermissions: executable ? 0o755 : 0o644],
            ofItemAtPath: url.path(percentEncoded: false)
        )
        return url
    }

    @Test("Picks the first candidate that can be run, in the given order")
    func picksFirstRunnable() throws {
        let first = try file("first", executable: true)
        let second = try file("second", executable: true)

        #expect(OllamaExecutable.find(in: [first, second]) == first)
    }

    @Test("Skips a file that exists but can't be run")
    func skipsNonExecutable() throws {
        let plain = try file("plain", executable: false)
        let runnable = try file("ollama", executable: true)

        #expect(OllamaExecutable.find(in: [plain, runnable]) == runnable)
    }

    @Test("Skips a path where nothing exists")
    func skipsMissing() throws {
        let missing = folder.appending(path: "missing")
        let runnable = try file("ollama", executable: true)

        #expect(OllamaExecutable.find(in: [missing, runnable]) == runnable)
    }

    @Test("Finds nothing when no candidate can be run")
    func findsNothing() throws {
        let plain = try file("plain", executable: false)
        let missing = folder.appending(path: "missing")

        #expect(OllamaExecutable.find(in: [plain, missing]) == nil)
    }
}
