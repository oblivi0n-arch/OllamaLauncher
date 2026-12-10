# Changelog

All notable changes to this project are documented in this file.
The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.1.0] - 2026-12-10

_First release: starts ollama serve and cleans up after crashes_

### Added

- **orphans**
  - Identify processes by their start time
  - Remember the launched process in a record file
  - Stop an ollama serve left over from an earlier run
- **server**
  - Add OllamaServer that checks the server state
  - Start and stop ollama serve
  - Tie the server to the app's lifetime
- **host**
  - Add OllamaHost for reading Ollama addresses
- **state**
  - Add types describing the Ollama server state
- **executable**
  - Add OllamaExecutable for finding the ollama binary

### Other

- Initial Commit
