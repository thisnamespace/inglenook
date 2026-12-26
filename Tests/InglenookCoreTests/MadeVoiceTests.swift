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
        #expect(MadeVoice.starters.count == 6)
        #expect(MadeVoice.starters.allSatisfy { !$0.name.localizedCaseInsensitiveContains("poppins") })
        // The family voice is never a starter: it is offered only when its file is in a debug build.
        #expect(!MadeVoice.starters.contains { $0.kind == .family })
    }

    // Invented rows of four numbers stand in for the model's 256: the first half tone, the last prosody.
    static let styles: [BuiltInVoice: [Float]] = [.emma: [1, 0, 3, 0], .george: [3, 2, 0, 0], .nicole: [0, 0, 0, 3],
                                                  .isabella: [0, 6, 0, 0]]

    @Test func theRobotIsOurOwnMixWithAFlatProsody() throws {
        let robot = try #require(MadeVoice.starters.first { $0.name == "Robot" })
        #expect(robot.kind == .robot)
        #expect(robot.parts == [.init(.emma, 5), .init(.george, 5)])
        let row = try #require(robot.style(from: Self.styles))
        // Tone from Emma and George half and half; prosody two thirds Emma, one third Nicole.
        let expected: [Float] = [2, 1, 2, 1]
        #expect(zip(row, expected).allSatisfy { abs($0 - $1) < 1e-5 }, "\(row)")
        // Nicole is needed even though she isn't in the mix.
        #expect(robot.style(from: Self.styles.filter { $0.key != .nicole }) == nil)
    }

    @Test func aPrivateRowIsUsedWhenItIsThere() throws {
        let robot = try #require(MadeVoice.starters.first { $0.name == "Robot" })
        #expect(robot.style(from: Self.styles, privateRows: [.robot: [9, 8, 7, 6]]) == [9, 8, 7, 6])
        // A plain mix never takes a private row.
        let emma = try #require(MadeVoice.starters.first { $0.name == "Emma" })
        #expect(emma.style(from: Self.styles, privateRows: [.robot: [9, 8, 7, 6], .family: [5, 5, 5, 5]]) == [1, 0, 3, 0])
        #expect(MadeVoice.family.style(from: Self.styles, privateRows: [.family: [5, 4, 3, 2]]) == [5, 4, 3, 2])
    }

    @Test func aFamilyVoiceWhoseFileIsGoneSpeaksAsCrispAndCheerful() throws {
        #expect(MadeVoice.family.style(from: Self.styles) == nil)
        let gone = MadeVoice.family.speaking(with: [])
        #expect(gone.name == "Crisp and cheerful")
        #expect(gone.parts == [.init(.isabella, 6), .init(.emma, 5)] && gone.pace == 1)
        #expect(MadeVoice.family.speaking(with: [.family]) == MadeVoice.family)
        // A Robot without its file keeps its own mix.
        let robot = try #require(MadeVoice.starters.first { $0.kind == .robot })
        #expect(robot.speaking(with: []) == robot)
    }

    @Test func theKindIsKeptAndAnOlderOrNewerOneIsAMix() throws {
        let robot = try #require(MadeVoice(name: "Beep", parts: [.init(.george, 5)], kind: .robot))
        #expect(try JSONDecoder().decode(MadeVoice.self, from: JSONEncoder().encode(robot)).kind == .robot)
        let id = UUID().uuidString
        let older = Data(#"{"id":"\#(id)","name":"Mine","parts":[{"voice":"bf_emma","amount":5}]}"#.utf8)
        #expect(try JSONDecoder().decode(MadeVoice.self, from: older).kind == .mix)
        let newer = Data(#"{"id":"\#(id)","name":"Mine","parts":[{"voice":"bf_emma","amount":5}],"kind":"zz_new"}"#.utf8)
        #expect(try JSONDecoder().decode(MadeVoice.self, from: newer).kind == .mix)
    }
}
