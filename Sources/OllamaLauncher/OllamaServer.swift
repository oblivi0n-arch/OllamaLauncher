import Foundation
import Observation
import os
import AppKit

/// Checks, starts and stops a local Ollama server.
@MainActor
@Observable
public final class OllamaServer {
    public private(set) var state: OllamaState = .unknown
    public private(set) var isChecking = false

    /// Whether `ollama serve` is running because this server started it.
    public private(set) var isStartedHere = false

    /// The address the app talks to, as typed in its settings.
    /// After changing it, call `check()`.
    public var host: String

    @ObservationIgnored let executableCandidates: [URL]
    @ObservationIgnored private let launchRecord: LaunchRecord
    @ObservationIgnored private let startTimeout: Duration
    @ObservationIgnored private let pollInterval: Duration
    @ObservationIgnored private let fetchModels: @Sendable (URL) async throws -> [OllamaModel]
    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var terminationObserver: NSObjectProtocol?

    private static let log = Logger(subsystem: "OllamaLauncher", category: "server")

    /// - Parameters:
    ///   - host: The address the app talks to, as typed in its settings.
    ///   - launchRecord: A file where the server remembers the `ollama serve` it started,
    ///     such as `ollama.json` in the app's Application Support folder.
    ///     Pass the same file on every launch.
    ///   - executableCandidates: Where to look for `ollama`, in order.
    ///   - startTimeout: How long to wait for a started server to answer.
    public convenience init(
        host: String,
        launchRecord: URL,
        executableCandidates: [URL] = OllamaExecutable.defaultCandidates,
        startTimeout: Duration = .seconds(10)
    ) {
        self.init(
            host: host,
            launchRecord: launchRecord,
            executableCandidates: executableCandidates,
            startTimeout: startTimeout,
            fetchModels: { try await OllamaServer.fetchModels(at: $0) }
        )
    }

    init(
        host: String,
        launchRecord: URL,
        executableCandidates: [URL],
        startTimeout: Duration = .seconds(10),
        pollInterval: Duration = .milliseconds(500),
        fetchModels: @escaping @Sendable (URL) async throws -> [OllamaModel]
    ) {
        self.host = host
        self.launchRecord = LaunchRecord(url: launchRecord)
        self.executableCandidates = executableCandidates
        self.startTimeout = startTimeout
        self.pollInterval = pollInterval
        self.fetchModels = fetchModels
    }

    // MARK: - Checking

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

    // MARK: - Starting and stopping

    /// Starts `ollama serve` if the host is on this Mac and nothing answers there yet,
    /// then waits for it to answer.
    public func startIfNeeded() async {
        guard !isStartedHere, OllamaHost.isLocal(host) else { return }

        await check()
        guard state == .unreachable,
              let executable = OllamaExecutable.find(in: executableCandidates),
              let baseURL = OllamaHost.baseURL(from: host),
              let bindAddress = OllamaHost.bindAddress(from: host)
        else { return }

        do {
            try launch(executable, bindAddress: bindAddress)
        } catch {
            state = .failed(.launchFailed(reason: error.localizedDescription))
            return
        }

        state = .starting
        let deadline = ContinuousClock.now + startTimeout

        while ContinuousClock.now < deadline {
            try? await Task.sleep(for: pollInterval)

            // Stopped while waiting: nothing to report.
            guard state == .starting else { return }

            guard let process, process.isRunning else {
                state = .failed(.exitedEarly)
                return
            }
            if let models = try? await fetchModels(baseURL) {
                state = .running(models: models)
                return
            }
        }

        stopIfStartedHere()
        state = .failed(.startTimedOut)
    }

    /// Stops `ollama serve` if this server started it.
    /// A server started any other way is left alone.
    public func stopIfStartedHere() {
        guard isStartedHere, let process, process.isRunning else { return }

        process.terminate()
        launchRecord.clear()

        if state == .starting {
            state = .unreachable
        }
    }

    private func launch(_ executable: URL, bindAddress: String) throws {
        let process = Process()
        process.executableURL = executable
        process.arguments = ["serve"]
        process.environment = ProcessInfo.processInfo.environment
            .merging(["OLLAMA_HOST": bindAddress]) { _, new in new }
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { [weak self] exited in
            let pid = exited.processIdentifier
            Task { @MainActor [weak self] in self?.processDidExit(pid: pid) }
        }

        try process.run()

        self.process = process
        isStartedHere = true

        if let identity = ProcessInspector.identity(of: process.processIdentifier) {
            do {
                try launchRecord.save(identity)
            } catch {
                Self.log.error("Couldn't save the launch record: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func processDidExit(pid: Int32) {
        // A late notice about a process that a newer one has already replaced.
        guard process?.processIdentifier == pid else { return }

        process = nil
        isStartedHere = false
        launchRecord.clear()

        if case .running = state {
            state = .unreachable
        }
    }
    
    // MARK: - Orphans

    /// Stops an `ollama serve` that this app started in an earlier run but never stopped,
    /// because the app crashed or was force-quit. Call once, early in the app's launch.
    ///
    /// Only the exact process that was recorded is stopped: if its PID now belongs to
    /// another process, that process is left alone.
    public func reapOrphan() async {
        guard !isStartedHere else { return }

        // Read and clear first: a server started while this waits saves a fresh record.
        let orphan = launchRecord.runningProcess()
        launchRecord.clear()

        guard let orphan else { return }
        kill(orphan.pid, SIGTERM)

        let deadline = ContinuousClock.now + .seconds(2)
        while ContinuousClock.now < deadline, ProcessInspector.identity(of: orphan.pid) == orphan {
            try? await Task.sleep(for: .milliseconds(100))
        }
    }
    
    // MARK: - App lifecycle

    /// Ties the server to the app's lifetime: stops an orphan from an earlier run now,
    /// and stops the server this app started when the app quits.
    ///
    /// Call once, early in the app's launch, and wait for it before `startIfNeeded()`.
    /// Whether to start the server is still up to the app.
    public func attachToAppLifecycle() async {
        guard terminationObserver == nil else { return }

        terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.stopIfStartedHere()
            }
        }

        await reapOrphan()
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
