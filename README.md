# OllamaLauncher

Starts a local Ollama server when your macOS app needs one, and makes sure it doesn't outlive the app, even after a crash or a force quit.

This is my first Swift package. Three of my apps (DevNotch, Sariel and Ashira) start `ollama serve` for the user, and each handled the process differently: two shared a copied launcher, the third rewrote it. This package collects what worked in all three and fixes what didn't, so the next app doesn't copy the same code again. It was built with Claude, step by step, from the code of those apps.

> **Status:** 0.1, and likely to stay there. I consider the topic covered, so no further development is planned, unless someone finds a gap or a change in Ollama calls for one.

## Installation

In Xcode: **File → Add Package Dependencies…**, paste the repository URL and pick the `OllamaLauncher` library for your app's target:

```
https://github.com/oblivi0n-arch/OllamaLauncher
```

In a `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/oblivi0n-arch/OllamaLauncher.git", from: "0.1.0")
],
targets: [
    .target(
        name: "MyApp",
        dependencies: ["OllamaLauncher"]
    )
]
```

## Usage

```swift
import OllamaLauncher

let ollama = OllamaServer(
    host: "localhost:11434",
    launchRecord: .applicationSupportDirectory.appending(path: "MyApp/ollama.json")
)

// Early in the app's launch: stops an `ollama serve` left over from a crash,
// and stops the one this app starts when the app quits.
await ollama.attachToAppLifecycle()

// When the app needs a model:
await ollama.startIfNeeded()

if case .running(let models) = ollama.state {
    print(models.map(\.name))
}
```

### In an app

```swift
final class AppDelegate: NSObject, NSApplicationDelegate {
    let ollama = OllamaServer(
        host: "localhost:11434",
        launchRecord: .applicationSupportDirectory.appending(path: "MyApp/ollama.json")
    )
    private var ollamaReady: Task<Void, Never>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        ollamaReady = Task { await ollama.attachToAppLifecycle() }
    }

    /// Call wherever the app first needs a model.
    func prepareOllama() {
        Task {
            await ollamaReady?.value
            await ollama.startIfNeeded()
        }
    }
}
```

- **Wait for `attachToAppLifecycle()` before `startIfNeeded()`.** A leftover server that's still shutting down answers for a moment, and a start in that moment would take it for a running one.
- **Nothing to do on quit:** the server this app started is stopped for you. Call `stopIfStartedHere()` to stop it earlier, for example after a while without use.
- **Keep the launch record file the same** from one launch to the next. It's how the next launch finds what a crash left behind.

## Main types

- **`OllamaServer`** checks, starts and stops the server. It's `@Observable`, so SwiftUI views can follow its `state`. It starts `ollama serve` only for an address on this Mac and only when nothing answers there yet, and it only ever stops a server it started itself.
- **`OllamaState`** and **`OllamaFailure`** describe what the server knows. Failures are typed, so the wording shown to the user is up to the app.
- **`OllamaHost`** reads an address the way `OLLAMA_HOST` does, and **`OllamaExecutable`** finds `ollama` installed with Homebrew or the Ollama app. Pass your own candidates for any other location.

macOS can't stop a child process when its parent dies, so after a crash `ollama serve` keeps running. `OllamaServer` records the process it started, with its PID and start time, and the next launch stops it, but only if both still match. A process that has since been given the same PID is left alone.

## Tested

Unit tests cover reading addresses, finding the executable, the launch record, and starting, stopping and cleaning up after a stand-in for `ollama serve`.

It was also checked by hand with a real Ollama, wired into DevNotch:

- **Starting:** opening the app's panel starts `ollama serve` and records its PID, name and start time.
- **Quitting:** quitting the app stops the server and removes the record.
- **Force quit (`kill -9`, Stop in Xcode):** the server outlives the app, since no app can run code at that point, and the next launch stops it within two seconds.
- **A server started elsewhere:** with the Ollama app already running, nothing else is started, and quitting leaves the Ollama app's server running.

## Requirements

<!-- quieta:requirements -->
- macOS 14 or later
<!-- /quieta:requirements -->

- **An app without the App Sandbox.** Starting `ollama` and stopping it with a signal isn't allowed inside the sandbox.
- **Ollama**, to start a server. Checking a server works with any address, local or remote.


## License

MIT. In short: use the code however you like, in any project, open or closed. The one condition is to keep the copyright notice and the license text with it. See [LICENSE](LICENSE).