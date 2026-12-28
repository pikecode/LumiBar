# Contributing to LumiBar

Thank you for considering contributing to LumiBar!

## Development Workflow

1. Fork the repository and create a feature branch from `main`.
2. Keep `LumiBarCore` free of `AppKit` dependencies so core state-machine and matching logic remains 100% deterministic and fast to test.
3. Add or update tests in `Tests/LumiBarTests/LumiBarCoreTests.swift` or `Tests/LumiBarAppTests/`.
4. Run all checks before opening a pull request:
   ```bash
   swift run LumiBarSelfTest
   swift test
   swift build -c release
   ```
