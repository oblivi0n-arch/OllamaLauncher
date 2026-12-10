import Testing
import Foundation
@testable import OllamaLauncher

@Suite("ProcessInspector — telling one process from another")
struct ProcessInspectorTests {

    @Test("Reads this test process")
    func readsSelf() throws {
        let pid = ProcessInfo.processInfo.processIdentifier
        let identity = try #require(ProcessInspector.identity(of: pid))
        let now = UInt64(Date().timeIntervalSince1970 * 1_000_000)

        #expect(identity.pid == pid)
        #expect(!identity.name.isEmpty)
        #expect(identity.startTime > 0 && identity.startTime <= now)
    }

    @Test("Gives the same identity every time for the same process")
    func isStable() {
        let pid = ProcessInfo.processInfo.processIdentifier

        #expect(ProcessInspector.identity(of: pid) == ProcessInspector.identity(of: pid))
    }

    @Test("Reads the name of a launched process, the way it will read ollama's")
    func readsLaunchedProcess() throws {
        let sleep = Process()
        sleep.executableURL = URL(filePath: "/bin/sleep")
        sleep.arguments = ["5"]
        try sleep.run()
        defer { sleep.terminate() }

        let identity = try #require(ProcessInspector.identity(of: sleep.processIdentifier))

        #expect(identity.name == "sleep")
    }

    @Test("Finds nothing for a PID no process has")
    func findsNothing() {
        #expect(ProcessInspector.identity(of: .max) == nil)
    }
}
