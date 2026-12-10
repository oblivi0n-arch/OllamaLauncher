import Testing
import Foundation
import AppKit
@testable import OllamaLauncher

private struct NoAnswer: Error {}

/// Stands in for the Ollama server: answers `/api/tags` from a given call on, or never.
private actor FakeServer {
    private let answersFrom: Int?
    private var calls = 0

    init(answersFrom: Int?) {
        self.answersFrom = answersFrom
    }

    func fetch() throws -> [OllamaModel] {
        defer { calls += 1 }
        guard let answersFrom, calls >= answersFrom else { throw NoAnswer() }
        return [OllamaModel(name: "qwen3.5:9b", size: 1)]
    }
}

@MainActor
@Suite("OllamaServer — starting and stopping ollama serve")
final class OllamaServerStartTests {
    private let folder: URL
    private let recordURL: URL
    private let models = [OllamaModel(name: "qwen3.5:9b", size: 1)]

    init() throws {
        folder = FileManager.default.temporaryDirectory
            .appending(path: "OllamaServerStartTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        recordURL = folder.appending(path: "ollama.json")
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: - Helpers

    private func executable(_ contents: String) throws -> URL {
        let url = folder.appending(path: "ollama")
        try contents.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755],
            ofItemAtPath: url.path(percentEncoded: false)
        )
        return url
    }

    /// Runs until it's told to stop, like `ollama serve`.
    private func longRunning() throws -> URL {
        try executable("""
        #!/bin/sh
        trap 'kill $child; exit 0' TERM
        sleep 30 &
        child=$!
        wait $child
        """)
    }

    private func server(
        executable: URL?,
        answersFrom: Int?,
        host: String = "localhost",
        startTimeout: Duration = .seconds(2)
    ) -> OllamaServer {
        let fake = FakeServer(answersFrom: answersFrom)
        return OllamaServer(
            host: host,
            launchRecord: recordURL,
            executableCandidates: executable.map { [$0] } ?? [],
            startTimeout: startTimeout,
            pollInterval: .milliseconds(20)
        ) { _ in try await fake.fetch() }
    }

    private func waitUntil(_ condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(2)
        while !condition() {
            guard ContinuousClock.now < deadline else { return false }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return true
    }

    // MARK: - Tests

    @Test("Starts ollama serve, waits for it to answer, then stops it")
    func startsAndStops() async throws {
        let server = server(executable: try longRunning(), answersFrom: 3)

        await server.startIfNeeded()

        #expect(server.state == .running(models: models))
        #expect(server.isStartedHere)
        let launched = try #require(LaunchRecord(url: recordURL).runningProcess())

        server.stopIfStartedHere()

        #expect(await waitUntil { !server.isStartedHere })
        #expect(ProcessInspector.identity(of: launched.pid) != launched)
        #expect(LaunchRecord(url: recordURL).read() == nil)
    }

    @Test("Leaves a server that already answers alone")
    func alreadyRunning() async throws {
        let server = server(executable: try longRunning(), answersFrom: 0)

        await server.startIfNeeded()

        #expect(server.state == .running(models: models))
        #expect(!server.isStartedHere)
        #expect(LaunchRecord(url: recordURL).read() == nil)
    }

    @Test("Never starts a server for an address on another machine")
    func remoteHost() async throws {
        let server = server(executable: try longRunning(), answersFrom: nil, host: "http://192.168.1.20:11434")

        await server.startIfNeeded()

        #expect(!server.isStartedHere)
    }

    @Test("Reports ollama as not installed instead of starting anything")
    func notInstalled() async {
        let server = server(executable: nil, answersFrom: nil)

        await server.startIfNeeded()

        #expect(server.state == .notInstalled)
        #expect(!server.isStartedHere)
    }

    @Test("Reports an executable the system refuses to run")
    func launchFails() async throws {
        let server = server(executable: try executable("not a program"), answersFrom: nil)

        await server.startIfNeeded()

        guard case .failed(.launchFailed) = server.state else {
            Issue.record("Expected a launch failure, got \(server.state)")
            return
        }
        #expect(!server.isStartedHere)
    }

    @Test("Reports a process that exits right after starting")
    func exitsEarly() async throws {
        let server = server(executable: try executable("#!/bin/sh\nexit 1"), answersFrom: nil)

        await server.startIfNeeded()

        #expect(server.state == .failed(.exitedEarly))
        #expect(await waitUntil { !server.isStartedHere })
    }

    @Test("Gives up and stops the process when the server never answers")
    func timesOut() async throws {
        let server = server(executable: try longRunning(), answersFrom: nil, startTimeout: .milliseconds(200))

        await server.startIfNeeded()

        #expect(server.state == .failed(.startTimedOut))
        #expect(await waitUntil { !server.isStartedHere })
    }

    @Test("Notices when ollama serve stops on its own")
    func noticesExit() async throws {
        let server = server(executable: try longRunning(), answersFrom: 1)
        await server.startIfNeeded()
        let launched = try #require(LaunchRecord(url: recordURL).runningProcess())

        kill(launched.pid, SIGTERM)

        #expect(await waitUntil { server.state == .unreachable })
        #expect(!server.isStartedHere)
        #expect(LaunchRecord(url: recordURL).read() == nil)
    }

    @Test("Keeps reporting starting when a check runs in the middle of a start")
    func checkDuringStart() async throws {
        let server = server(executable: try longRunning(), answersFrom: nil)
        let start = Task { await server.startIfNeeded() }
        #expect(await waitUntil { server.state == .starting })

        await server.check()
        #expect(server.state == .starting)

        server.stopIfStartedHere()
        await start.value
        #expect(server.state == .unreachable)
    }
    
    // MARK: - Orphans

    private func launchOrphan() throws -> Process {
        let orphan = Process()
        orphan.executableURL = try longRunning()
        orphan.arguments = ["serve"]
        try orphan.run()
        return orphan
    }

    @Test("Stops an ollama serve left over from an earlier run")
    func reapsOrphan() async throws {
        let orphan = try launchOrphan()
        let identity = try #require(ProcessInspector.identity(of: orphan.processIdentifier))
        try LaunchRecord(url: recordURL).save(identity)
        let server = server(executable: nil, answersFrom: nil)

        await server.reapOrphan()

        #expect(await waitUntil { !orphan.isRunning })
        #expect(LaunchRecord(url: recordURL).read() == nil)
    }

    @Test("Leaves alone a process that only shares the recorded PID")
    func sparesReusedPID() async throws {
        let other = try launchOrphan()
        defer { other.terminate() }
        let current = try #require(ProcessInspector.identity(of: other.processIdentifier))
        try LaunchRecord(url: recordURL).save(
            ProcessIdentity(pid: current.pid, name: current.name, startTime: current.startTime - 1)
        )
        let server = server(executable: nil, answersFrom: nil)

        await server.reapOrphan()

        #expect(other.isRunning)
        #expect(LaunchRecord(url: recordURL).read() == nil)
    }

    @Test("Doesn't stop the ollama serve this server started")
    func sparesOwnProcess() async throws {
        let server = server(executable: try longRunning(), answersFrom: 1)
        await server.startIfNeeded()
        let launched = try #require(LaunchRecord(url: recordURL).runningProcess())

        await server.reapOrphan()

        #expect(server.isStartedHere)
        #expect(LaunchRecord(url: recordURL).runningProcess() == launched)
        server.stopIfStartedHere()
    }
    
    // MARK: - App lifecycle

    @Test("Stops an orphan from an earlier run when attached")
    func reapsOnAttach() async throws {
        let orphan = try launchOrphan()
        let identity = try #require(ProcessInspector.identity(of: orphan.processIdentifier))
        try LaunchRecord(url: recordURL).save(identity)
        let server = server(executable: nil, answersFrom: nil)

        await server.attachToAppLifecycle()

        #expect(await waitUntil { !orphan.isRunning })
    }

    @Test("Stops the server it started when the app quits")
    func stopsOnQuit() async throws {
        let server = server(executable: try longRunning(), answersFrom: 1)
        await server.attachToAppLifecycle()
        await server.startIfNeeded()
        #expect(server.isStartedHere)

        NotificationCenter.default.post(name: NSApplication.willTerminateNotification, object: nil)

        #expect(await waitUntil { !server.isStartedHere })
    }
}
