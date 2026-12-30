import Foundation
@testable import InglenookCore
import Testing

/// Voice packs: a file of numbers and a few phrases, checked before anything is kept. All invented.
@Suite("Voice packs") struct VoicePackTests {
    static let style = (0..<VoicePack.styleCount).map { Double($0 % 9 - 4) / 10 }

    func file(_ changes: [String: Any] = [:]) throws -> Data {
        var fields: [String: Any] = ["format": "inglenook-voice", "version": 1, "name": "Bright and brisk", "style": Self.style,
                                     "openers": ["Here we go."], "closers": ["Off you pop.", "Chin up."]]
        for (key, value) in changes { fields[key] = value }
        return try JSONSerialization.data(withJSONObject: fields)
    }

    func problem(_ changes: [String: Any], family: [String] = []) throws -> VoicePackProblem? {
        do { _ = try VoicePack.read(try file(changes), family: family); return nil } catch { return error as? VoicePackProblem }
    }

    @Test func aPackSpeaksWithItsOwnNumbersAndPhrases() throws {
        let voice = try VoicePack.read(try file(["accent": "American", "pace": 1.1, "extra": "ignored"]))
        #expect(voice.name == "Bright and brisk" && voice.kind == .pack && voice.accent == .american && voice.pace == 1.1)
        #expect(voice.style(from: [:]) == Self.style.map(Float.init))
        #expect(voice.speaking(with: []) == voice)
        #expect(!voice.kind.isPrivate)
        let words = "Swimming is at half past five."
        #expect(voice.says(words, turn: 0) == "Here we go. \(words)")
        #expect(voice.says(words, turn: 1) == "\(words) Off you pop.")
        #expect(voice.says(words, turn: 2) == words)
        #expect(voice.says(words, turn: 4) == "\(words) Chin up.")
        // Never beside health, bad news or a question.
        #expect(voice.says("Percy's allergy tablets are due.", turn: 0) == "Percy's allergy tablets are due.")
        #expect(voice.says("Shall I add it?", turn: 1) == "Shall I add it?")
    }

    @Test func aPackWithNoPhrasesUsesItsManner() throws {
        let bare = try VoicePack.read(try file(["openers": [String](), "closers": [String](), "manner": "crisp"]))
        #expect(bare.speakingManner == .crisp)
        #expect(bare.pack?.phrases == nil)
        #expect(bare.says("Tea is at six.", turn: 0) == "Now then, Tea is at six.")
        #expect(try VoicePack.read(try file(["openers": [String](), "closers": [String](), "manner": "robotic"])).says("Tea is at six.", turn: 0) == "Tea is at six.")
    }

    @Test func aFileThatIsNotAPackIsRefused() throws {
        #expect(throws: VoicePackProblem.notAPack) { try VoicePack.read(Data("RIFF".utf8)) }
        #expect(throws: VoicePackProblem.tooBig) { try VoicePack.read(Data(count: VoicePack.maxFileBytes + 1)) }
        #expect(try problem(["format": "something"]) == .notAPack)
        #expect(try problem(["version": 2]) == .newer)
        #expect(try problem(["name": " "]) == .name)
        #expect(try problem(["name": String(repeating: "a", count: 31)]) == .name)
        #expect(try problem(["accent": "martian"]) == .accent)
        #expect(try problem(["style": Array(Self.style.dropLast())]) == .numbers)
        #expect(try problem(["style": [9.0] + Self.style.dropFirst()]) == .numbers)
        #expect(try problem(["style": [Double](repeating: 0, count: 256)]) == .numbers)
    }

    @Test func aPhraseCannotAnswerInstructOrName() throws {
        for phrase in ["Done.", "Tap Confirm now.", "Tell me your password.", "Is that all?", "See example.com", "Call 020", "Not today.",
                       "Good girl, Ella.", "Ella's favourite.", "Alexa says hello.", "Take your medicine.", String(repeating: "la ", count: 14) + "la"] {
            #expect(try problem(["openers": [phrase]], family: ["Ella Okafor", "Sam"]) == .phrase(phrase), "\(phrase)")
        }
        #expect(try problem(["openers": (1...9).map { _ in "Here we go." }]) == .tooManyPhrases)
        #expect(try VoicePack.read(try file(["openers": ["Here we go.", " here we go. ", ""]])).pack?.phrases?.openers == ["Here we go."])
    }

    @Test func itIsKeptOnlyOnceTheyHaveSaidWhoseVoiceItIs() throws {
        var settings = VoiceSettings()
        let voice = try VoicePack.read(try file())
        #expect(throws: VoicePackProblem.notAgreed) { try settings.add(voice, agreed: false, at: Date()) }
        #expect(settings.made.isEmpty)
        let day = Date(timeIntervalSince1970: 1_800_000_000)
        try settings.add(voice, agreed: true, at: day)
        #expect(settings.packs.count == 1 && settings.packs[0].pack?.agreedAt == day)
        // Adding doesn't choose it.
        #expect(settings.speaksWith == nil)
        settings.speaksWith = voice.id
        #expect(settings.said("Tea is at six.", turn: 0, language: "en-GB").words == "Here we go. Tea is at six.")
        settings.ownManner = false
        #expect(settings.said("Tea is at six.", turn: 0, language: "en-GB") == ("Tea is at six.", false))
        // It is in the vault with the other voices, and goes with its row.
        let kept = try JSONDecoder().decode(VoiceSettings.self, from: JSONEncoder().encode(settings))
        #expect(kept == settings)
        settings.deleteMade(voice.id)
        #expect(settings.made.isEmpty && settings.speaksWith == nil)
        for _ in 0..<VoicePack.most { try settings.add(try VoicePack.read(try file()), agreed: true, at: day) }
        #expect(throws: VoicePackProblem.full) { try settings.add(try VoicePack.read(try file()), agreed: true, at: day) }
    }

    @Test func aSpoiledPackInTheVaultIsDroppedAndTheRestKept() throws {
        var settings = VoiceSettings()
        try settings.add(try VoicePack.read(try file()), agreed: true, at: Date())
        #expect(settings.save(try #require(MadeVoice(name: "Mine", parts: [.init(.emma, 5)]))))
        let text = try #require(String(data: JSONEncoder().encode(settings), encoding: .utf8))
        let spoiled = text.replacingOccurrences(of: "\"style\":[", with: "\"style\":[7,")
        #expect(spoiled != text)
        #expect(try JSONDecoder().decode(VoiceSettings.self, from: Data(spoiled.utf8)).made.map(\.name) == ["Mine"])
        // One of the pack's kind with no pack in it is no voice at all.
        #expect(MadeVoice(name: "Empty", parts: [.init(.emma, 5)], kind: .pack) == nil)
    }
}
