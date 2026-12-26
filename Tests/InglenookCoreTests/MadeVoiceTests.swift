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
        #expect(MadeVoice.starters.count == 5)
        #expect(MadeVoice.starters.allSatisfy { !$0.name.localizedCaseInsensitiveContains("poppins") })
    }
}
