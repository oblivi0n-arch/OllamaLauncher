import Testing
import Foundation
@testable import OllamaLauncher

@Suite("LaunchRecord — remembering which ollama the app started")
final class LaunchRecordTests {
    private let folder: URL
    private let record: LaunchRecord

    init() {
        folder = FileManager.default.temporaryDirectory
            .appending(path: "LaunchRecordTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        // A folder that doesn't exist yet: saving has to create it.
        record = LaunchRecord(url: folder.appending(path: "nested/ollama.json"))
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    private func launchSleep() throws -> Process {
        let sleep = Process()
        sleep.executableURL = URL(filePath: "/bin/sleep")
        sleep.arguments = ["5"]
        try sleep.run()
        return sleep
    }

    @Test("Saves into a folder that doesn't exist yet, and reads it back")
    func savesAndReads() throws {
        let identity = ProcessIdentity(pid: 123, name: "ollama", startTime: 456)

        try record.save(identity)

        #expect(record.read() == identity)
    }

    @Test("Reads nothing when there's no record")
    func readsNothing() {
        #expect(record.read() == nil)
    }

    @Test("Ignores a file it can't read, such as a bare PID from an older version")
    func ignoresUnreadable() throws {
        try FileManager.default.createDirectory(
            at: record.url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try "12345".write(to: record.url, atomically: true, encoding: .utf8)

        #expect(record.read() == nil)
    }

    @Test("Forgets the record once cleared")
    func clears() throws {
        try record.save(ProcessIdentity(pid: 123, name: "ollama", startTime: 456))

        record.clear()

        #expect(record.read() == nil)
    }

    @Test("Finds the recorded process while it's still running")
    func findsRunning() throws {
        let sleep = try launchSleep()
        defer { sleep.terminate() }
        let identity = try #require(ProcessInspector.identity(of: sleep.processIdentifier))

        try record.save(identity)

        #expect(record.runningProcess() == identity)
    }

    @Test("Doesn't mistake another process with the same PID for the recorded one")
    func rejectsReusedPID() throws {
        let sleep = try launchSleep()
        defer { sleep.terminate() }
        let current = try #require(ProcessInspector.identity(of: sleep.processIdentifier))

        // Same PID and name, different start time: what a reused PID looks like.
        try record.save(ProcessIdentity(pid: current.pid, name: current.name, startTime: current.startTime - 1))

        #expect(record.runningProcess() == nil)
    }

    @Test("Finds nothing once the recorded process has exited")
    func findsNothingAfterExit() throws {
        let sleep = try launchSleep()
        let identity = try #require(ProcessInspector.identity(of: sleep.processIdentifier))
        try record.save(identity)

        sleep.terminate()
        sleep.waitUntilExit()

        #expect(record.runningProcess() == nil)
    }
}
