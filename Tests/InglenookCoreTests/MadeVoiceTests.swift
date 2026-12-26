import Foundation
import Testing
@testable import InglenookCore

// Voices people make by mixing the ones that come with Inglenook (Michael, 26 Dec 2026).

@Suite("Voices people make")
struct MadeVoiceTests {
    static func voice(_ parts: [MadeVoice.Part], pace: Double = 1, pitch: Double = 1) -> MadeVoice? {
        MadeVoice(name: "Test", parts: parts, pace: pace, pitch: pitch)
    }

    @Test func theSharesAddUpAndTheNumbersAreMixed() throws {
        let made = try #require(Self.voice([.init(.emma, 6), .init(.heart, 2)]))
        #expect(made.shares.map(\.share) == [0.75, 0.25])
        #expect(made.style(from: [.emma: [1, 0], .heart: [0, 1]]) == [0.75, 0.25])
        #expect(made.style(from: [.emma: [1, 0]]) == nil, "a voice is missing")
        #expect(made.style(from: [.emma: [1, 0], .heart: [1]]) == nil, "the sizes differ")
    }

    @Test func aMixKeepsWithinWhatSoundsRight() throws {
        #expect(Self.voice([]) == nil)
        let many = try #require(Self.voice([.init(.emma, 50), .init(.emma, 1), .init(.heart, 0), .init(.sarah, 3), .init(.puck, 3)], pace: 9, pitch: .nan))
        #expect(many.parts.map(\.voice) == [.emma, .heart, .sarah])
        #expect(many.parts.map(\.amount) == [10, 1, 3])
        #expect(many.pace == 1.25 && many.pitch == 1)
        #expect(many.accent == .british, "the first voice's, unless chosen")
        #expect(MadeVoice(name: "  ", parts: [.init(.heart, 5)])?.name == "My voice")
    }

    @Test func aVoiceFromANewerBuildIsLeftOutOfTheMix() throws {
        let id = UUID().uuidString
        let mixed = Data(#"{"id":"\#(id)","name":"Mine","parts":[{"voice":"zz_new","amount":5},{"voice":"bf_emma","amount":5}]}"#.utf8)
        #expect(try JSONDecoder().decode(MadeVoice.self, from: mixed).parts.map(\.voice) == [.emma])
        let gone = Data(#"{"made":[{"id":"\#(id)","name":"Mine","parts":[{"voice":"zz_new","amount":5}]}]}"#.utf8)
        #expect(try JSONDecoder().decode(VoiceSettings.self, from: gone).made.isEmpty)
    }

    @Test func madeVoicesAreKeptAndDeletingTheOneInUseGoesBack() throws {
        var settings = VoiceSettings(identifier: "system")
        let made = try #require(Self.voice([.init(.isabella, 6), .init(.emma, 4)], pace: 1.08))
        let saved = settings.save(made)
        #expect(saved)
        settings.speaksWith = made.id
        let kept = try JSONDecoder().decode(VoiceSettings.self, from: JSONEncoder().encode(settings))
        #expect(kept == settings && kept.madeVoice == made)
        settings.deleteMade(made.id)
        #expect(settings.madeVoice == nil && settings.speaksWith == nil && settings.identifier == "system")
        #expect(try JSONDecoder().decode(VoiceSettings.self, from: Data("{}".utf8)) == .automatic)
    }

    @Test func thereIsALimitAndChangingOneIsAlwaysAllowed() throws {
        var settings = VoiceSettings()
        for _ in 0..<VoiceSettings.mostMade { settings.save(try #require(Self.voice([.init(.sarah, 5)]))) }
        #expect(settings.made.count == VoiceSettings.mostMade)
        let oneMore = settings.save(try #require(Self.voice([.init(.sarah, 5)])))
        #expect(!oneMore)
        let changed = settings.save(settings.made[0])
        #expect(changed)
    }

    @Test func theStartersAreAllUsableAndHoldNoCharacterOrPersonsName() {
        #expect(MadeVoice.starters.map(\.name) == ["Emma", "Heart", "Crisp and cheerful", "Warm and soft", "Calm and deep",
                                                   "Clear and bright", "Steady and low", "George"])
        #expect(MadeVoice.starters.allSatisfy { !$0.name.localizedCaseInsensitiveContains("poppins") })
        // The private voices are never starters: each is offered only when its file is in a debug build.
        #expect(MadeVoice.starters.allSatisfy { $0.kind == .mix })
        // The Robot is out for now (26 Dec 2026, 19:35 UTC).
        #expect(!MadeVoice.starters.contains { $0.name == "Robot" })
    }

    @Test func theNamedStartersAreTheMixesAskedFor() throws {
        func starter(_ name: String) throws -> MadeVoice { try #require(MadeVoice.starters.first { $0.name == name }) }
        let crisp = try starter("Crisp and cheerful")
        #expect(crisp.parts == [.init(.isabella, 6), .init(.emma, 5)] && crisp.accent == .british && crisp.pace == 1)
        let calm = try starter("Calm and deep")
        #expect(calm.parts == [.init(.george, 6), .init(.fable, 4)] && calm.accent == .british && calm.pace == 0.95)
        #expect(calm.parts.allSatisfy { $0.voice.accent == .british }, "a British man's mix")
        let clear = try starter("Clear and bright")
        #expect(clear.parts == [.init(.sarah, 5), .init(.emma, 5)] && clear.accent == .british && clear.pace == 1)
        let steady = try starter("Steady and low")
        #expect(steady.parts == [.init(.george, 5), .init(.michael, 5)] && steady.accent == .british && steady.pace == 1)
        #expect(try starter("Emma").parts == [.init(.emma, 10)] && starter("Emma").accent == .british)
        #expect(try starter("George").parts == [.init(.george, 10)] && starter("George").accent == .british)
    }

    // Invented rows of four numbers stand in for the model's 256.
    static let styles: [BuiltInVoice: [Float]] = [.emma: [1, 0, 3, 0], .george: [3, 2, 0, 0], .nicole: [0, 0, 0, 3],
                                                  .isabella: [0, 6, 0, 0]]

    @Test func aPrivateRowIsUsedWhenItIsThere() throws {
        // A plain mix never takes a private row.
        let emma = try #require(MadeVoice.starters.first { $0.name == "Emma" })
        #expect(emma.style(from: Self.styles, privateRows: [.familyMale: [9, 8, 7, 6], .family: [5, 5, 5, 5]]) == [1, 0, 3, 0])
        #expect(MadeVoice.family.style(from: Self.styles, privateRows: [.family: [5, 4, 3, 2]]) == [5, 4, 3, 2])
        // Each private voice takes its own row, never the other's.
        #expect(MadeVoice.familyMale.style(from: Self.styles, privateRows: [.familyMale: [9, 8, 7, 6], .family: [5, 4, 3, 2]]) == [9, 8, 7, 6])
        #expect(MadeVoice.familyMale.style(from: Self.styles, privateRows: [.family: [5, 4, 3, 2]]) == nil)
    }

    @Test func theTwoPrivateVoicesHaveTheirNamesAndFiles() {
        #expect(MadeVoice.family.name == "Family voice 1" && MadeVoice.family.kind == .family)
        #expect(MadeVoice.familyMale.name == "Family voice 2" && MadeVoice.familyMale.kind == .familyMale)
        #expect(MadeVoice.Kind.family.privateFile == "family")
        #expect(MadeVoice.Kind.familyMale.privateFile == "family-male")
        // The Robot has no file any more.
        #expect(MadeVoice.Kind.robot.privateFile == nil && MadeVoice.Kind.mix.privateFile == nil)
        #expect(MadeVoice.Kind.allCases.filter(\.isPrivate) == [.family, .familyMale])
    }

    @Test func eachPrivateVoiceIsOfferedOnlyWhenItsFileIsThere() {
        #expect(MadeVoice.offered(found: []) == MadeVoice.starters)
        #expect(MadeVoice.offered(found: [.family]).map(\.name).suffix(1) == ["Family voice 1"])
        #expect(MadeVoice.offered(found: [.familyMale]).map(\.name).suffix(1) == ["Family voice 2"])
        #expect(MadeVoice.offered(found: [.family, .familyMale]).map(\.name).suffix(2) == ["Family voice 1", "Family voice 2"])
    }

    @Test func aPrivateVoiceWhoseFileIsGoneSpeaksAsCrispAndCheerful() throws {
        for voice in [MadeVoice.family, MadeVoice.familyMale] {
            #expect(voice.style(from: Self.styles) == nil)
            let gone = voice.speaking(with: [])
            #expect(gone.name == "Crisp and cheerful")
            #expect(gone.parts == [.init(.isabella, 6), .init(.emma, 5)] && gone.pace == 1)
            #expect(voice.speaking(with: [voice.kind]) == voice)
        }
        // Only its own file counts.
        #expect(MadeVoice.familyMale.speaking(with: [.family]).name == "Crisp and cheerful")
    }

    @Test func aSavedRobotLoadsAndSpeaksAsCrispAndCheerful() throws {
        let id = UUID().uuidString
        let saved = Data(#"{"id":"\#(id)","name":"Robot","parts":[{"voice":"bf_emma","amount":5},{"voice":"bm_george","amount":5}],"kind":"robot"}"#.utf8)
        let robot = try JSONDecoder().decode(MadeVoice.self, from: saved)
        #expect(robot.kind == .robot)
        #expect(robot.style(from: Self.styles) == nil)
        #expect(robot.speaking(with: []) == MadeVoice.crispAndCheerful)
        #expect(robot.speaking(with: [.family, .familyMale]) == MadeVoice.crispAndCheerful)
    }

    @Test func nothingChosenStartsWithEmmaOrHeart() {
        #expect(MadeVoice.startingVoice(forLanguage: "en-GB").name == "Emma")
        #expect(MadeVoice.startingVoice(forLanguage: "en-US").name == "Heart")
        #expect(MadeVoice.startingVoice(forLanguage: "en_US").name == "Heart")
        #expect(MadeVoice.startingVoice(forLanguage: "en-AU").name == "Emma")
        #expect(MadeVoice.startingVoice(forLanguage: "fr-FR").name == "Emma")
        #expect(MadeVoice.startingVoice(forLanguage: "es-US").name == "Emma")
        #expect(MadeVoice.startingVoice(forLanguage: "").name == "Emma")
    }

    @Test func aVoiceSomeoneChoseStays() throws {
        // Nothing chosen: the starting voice.
        #expect(VoiceSettings().readingVoice(language: "en-GB")?.name == "Emma")
        #expect(VoiceSettings().readingVoice(language: "en-US")?.name == "Heart")
        // One of Apple's voices chosen: no made voice reads.
        #expect(VoiceSettings(identifier: "system").readingVoice(language: "en-GB") == nil)
        // A made voice chosen: that one.
        var settings = VoiceSettings(identifier: "system")
        let made = try #require(Self.voice([.init(.heart, 5)]))
        settings.save(made)
        settings.speaksWith = made.id
        #expect(settings.readingVoice(language: "en-GB") == made)
    }

    @Test func theKindIsKeptAndAnOlderOrNewerOneIsAMix() throws {
        let robot = try #require(MadeVoice(name: "Beep", parts: [.init(.george, 5)], kind: .robot))
        #expect(try JSONDecoder().decode(MadeVoice.self, from: JSONEncoder().encode(robot)).kind == .robot)
        let male = MadeVoice.familyMale
        #expect(try JSONDecoder().decode(MadeVoice.self, from: JSONEncoder().encode(male)).kind == .familyMale)
        let id = UUID().uuidString
        let older = Data(#"{"id":"\#(id)","name":"Mine","parts":[{"voice":"bf_emma","amount":5}]}"#.utf8)
        #expect(try JSONDecoder().decode(MadeVoice.self, from: older).kind == .mix)
        let newer = Data(#"{"id":"\#(id)","name":"Mine","parts":[{"voice":"bf_emma","amount":5}],"kind":"zz_new"}"#.utf8)
        #expect(try JSONDecoder().decode(MadeVoice.self, from: newer).kind == .mix)
    }
}
