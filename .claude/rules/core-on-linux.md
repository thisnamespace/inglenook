---
paths:
  - "Sources/**/*.swift"
  - "Tests/**/*.swift"
---

# Core code also builds on Linux

CI builds and tests `Sources/` and `Tests/` on Linux as well as on a Mac.

- A file that names `URLRequest`, `URLResponse` or `HTTPURLResponse` needs these three lines under
  `import Foundation`. Linux keeps those types in a module of their own, and the Linux job fails
  to build without them. It has needed a fix commit twice (9 and 22 Dec 2026).

  ```swift
  #if canImport(FoundationNetworking)
  import FoundationNetworking
  #endif
  ```

- No Apple-only framework here. For hashing and encryption, import `CryptoKit` where it exists and
  `Crypto` where it doesn't, as `Tests/InglenookCoreTests/CaptureInboxTests.swift` does.
- A cold `swift test` takes longer than two minutes. Give it time before deciding it has hung.
