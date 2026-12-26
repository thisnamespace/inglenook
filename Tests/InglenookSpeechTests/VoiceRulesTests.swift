import Foundation
import InglenookCore
import Testing

/// The voice is made on the device from files in the app, and nothing it says leaves it (rules 1, 2 and 5).
@Suite struct VoiceRulesTests {
    static let repo = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    static func source(_ folder: String) throws -> [(path: String, text: String)] {
        let root = repo.appendingPathComponent(folder)
        guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { return [] }
        var found: [(String, String)] = []
        while let next = walker.nextObject() {
            guard let file = next as? URL, file.pathExtension == "swift" else { continue }
            found.append((file.path, try String(contentsOf: file, encoding: .utf8)))
        }
        return found
    }

    /// The model is compiled before it is bundled, and only files in the app are loaded: no model is
    /// fetched or compiled while the app runs.
    @Test func theVoiceLoadsOnlyWhatIsInTheApp() throws {
        let files = try Self.source("Shared/Voice") + Self.source("Sources/InglenookSpeech")
        #expect(!files.isEmpty)
        let reaches = ["compileModel", "URLSession", "http:", "https:", "BackgroundAssets", "NSBundleResourceRequest", "GuardedHTTP"]
        for file in files {
            for word in reaches {
                #expect(!file.text.contains(word), "\(file.path) mentions \(word): the voice has no channel")
            }
        }
    }

    /// Every file the script fetches is pinned by a commit and checked by SHA-256.
    @Test func theModelFilesArePinned() throws {
        let script = try String(contentsOf: Self.repo.appendingPathComponent("scripts/fetch-voice-model.sh"), encoding: .utf8)
        #expect(!script.contains("/resolve/main"))
        #expect(!script.contains("/main/"))
        let pinned = script.split(separator: "\n").filter { line in
            let parts = line.split(separator: " ")
            return parts.count == 2 && parts[0].count == 64 && parts[0].allSatisfy(\.isHexDigit)
        }
        // The model in two sizes, the guesser, the vocabularies, twelve voices and two dictionaries.
        #expect(pinned.count >= 4 + 4 + 24 + 3)
        // The four voices graded D are left out (answer 61).
        for dropped in ["bf_alice", "bf_lily", "bm_daniel", "am_echo"] {
            #expect(!script.contains(dropped))
        }
        // The lists made with espeak-ng are never fetched (answer 56).
        #expect(!script.contains("silver.json "))
        // Every voice a starter uses, and so every voice a look suggests, is fetched with a pinned checksum.
        let used = Set(MadeVoice.offered(found: [.family, .familyMale]).flatMap { $0.parts.map(\.voice) })
        #expect(used.isSuperset(of: [.sarah, .michael, .george, .fable, .emma, .isabella, .heart]))
        for voice in used {
            #expect(script.split(separator: "\n").contains { $0.hasSuffix(" voices/\(voice.rawValue).json") && $0.split(separator: " ")[0].count == 64 },
                    "\(voice.rawValue) isn't fetched")
        }
    }
}

/// A private voice is for one family's devices only, and never goes in a TestFlight or App Store build.
@Suite struct PrivateVoiceTests {
    static let script = VoiceRulesTests.repo.appendingPathComponent("scripts/private-voices.sh").path

    /// Runs the script, and answers its exit status.
    static func run(_ arguments: [String]) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [script] + arguments
        process.standardError = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }

    @Test func theCheckRefusesWhileAPrivateVoiceIsThere() throws {
        let place = FileManager.default.temporaryDirectory.appendingPathComponent("private-voices-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: place) }
        let folder = place.appendingPathComponent("VoiceModel/private")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // An empty folder, and the model's own voices beside it, pass.
        try FileManager.default.createDirectory(at: place.appendingPathComponent("VoiceModel/voices"), withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: place.appendingPathComponent("VoiceModel/voices/bf_emma.json"))
        #expect(try Self.run(["check", place.path]) == 0)
        // Any file at all in it, with an invented row, fails.
        try Data(#"{"embedding": [0.1, 0.2]}"#.utf8).write(to: folder.appendingPathComponent("someone.json"))
        #expect(try Self.run(["check", place.path]) == 1)
        // Inside a built app too.
        let app = place.appendingPathComponent("Build.xcarchive/Products/Inglenook.app/VoiceModel/private")
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        try Data().write(to: app.appendingPathComponent("x.json"))
        #expect(try Self.run(["check", place.appendingPathComponent("Build.xcarchive").path]) == 1)
        #expect(try Self.run(["check", place.appendingPathComponent("nowhere").path]) == 0)
        #expect(try Self.run(["what"]) == 2)
    }

    @Test func theReleaseScriptChecksBeforeAndAfterItArchives() throws {
        let release = try String(contentsOf: VoiceRulesTests.repo.appendingPathComponent("scripts/testflight.sh"), encoding: .utf8)
        let lines = release.split(separator: "\n").map(String.init)
        let archive = try #require(lines.firstIndex { $0.contains("xcodebuild archive") })
        let before = try #require(lines.firstIndex { $0.hasPrefix("scripts/private-voices.sh check") })
        let after = try #require(lines.firstIndex { $0.contains("private-voices.sh check \"$OUT/Inglenook.xcarchive\"") })
        let export = try #require(lines.firstIndex { $0.contains("xcodebuild -exportArchive") })
        #expect(before < archive && archive < after && after < export)
    }

    /// Both private voices' files stop a release build, as any file there does.
    @Test func bothFamilyVoicesStopARelease() throws {
        for name in ["family.json", "family-male.json"] {
            let place = FileManager.default.temporaryDirectory.appendingPathComponent("private-voices-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: place) }
            let folder = place.appendingPathComponent("VoiceModel/private")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            // An invented row, never a real one.
            try Data(#"{"embedding": [0.5, -0.25]}"#.utf8).write(to: folder.appendingPathComponent(name))
            #expect(try Self.run(["check", place.path]) == 1, "\(name)")
        }
    }

    /// The Robot is out for now (26 Dec 2026, 19:35 UTC): nothing that speaks uses its effect.
    @Test func theRobotEffectIsNotInTheSpeakingPath() throws {
        for file in try VoiceRulesTests.source("Shared") {
            #expect(!file.text.contains("RobotEffect"), "\(file.path) uses the Robot's effect")
        }
    }

    @Test func privateVoicesAreIgnoredByGit() throws {
        let ignore = try String(contentsOf: VoiceRulesTests.repo.appendingPathComponent(".gitignore"), encoding: .utf8)
        #expect(ignore.split(separator: "\n").contains("/VoiceModel/*"))
        #expect(!ignore.contains("!/VoiceModel/private"))
    }
}
