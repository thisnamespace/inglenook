import Foundation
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
    }
}
