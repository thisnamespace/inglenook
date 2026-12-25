// swift-tools-version: 6.2
import PackageDescription

// Measures step 2 of web search's shield, Apple's on-device model, over the invented requests in
// scripts/shield/cases.txt. Mac only, with Apple Intelligence on; not part of CI. Run it from the
// repository's root, never at the same time as `swift test`:
//
//     swift run --package-path scripts/shield/eval --jobs 2 shield-eval
//
// ShieldOnDevice.swift is a link to the app's own file, so this measures exactly what the app runs.
let package = Package(
    name: "shield-eval",
    platforms: [.macOS(.v26)],
    dependencies: [.package(name: "InglenookCore", path: "../../..")],
    targets: [
        .executableTarget(name: "shield-eval", dependencies: [.product(name: "InglenookCore", package: "InglenookCore")])
    ]
)
