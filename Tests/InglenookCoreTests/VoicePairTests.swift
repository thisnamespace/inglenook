import Foundation
import Testing
@testable import InglenookCore

// Each look suggests a woman's voice and a man's, and the user picks (26 Dec 2026, 19:35 UTC).

@Suite("A look's two voices")
struct VoicePairTests {
    @Test func standardSuggestsTheVoiceChosenNowOrEmmaAndGeorge() {
        #expect(VoicePair.suggested(for: .standard) == VoicePair(woman: "Emma", man: "George"))
        #expect(VoicePair.suggested(for: .standard, chosen: "Bright and brisk") == VoicePair(woman: "Bright and brisk", man: "George"))
        #expect(VoicePair.suggested(for: .standard, chosen: "  ") == VoicePair(woman: "Emma", man: "George"))
    }

    @Test func warmUsesThePrivateVoicesOnlyWhenBothAreThere() {
        let both = VoicePair.suggested(for: .warm, found: [.family, .familyMale])
        #expect(both == VoicePair(woman: "Family voice 1", man: "Family voice 2"))
        for found: Set<MadeVoice.Kind> in [[], [.family], [.familyMale]] {
            #expect(VoicePair.suggested(for: .warm, found: found) == VoicePair(woman: "Crisp and cheerful", man: "Calm and deep"))
        }
    }

    @Test func futureSuggestsClearAndBrightAndSteadyAndLow() {
        #expect(VoicePair.suggested(for: .future) == VoicePair(woman: "Clear and bright", man: "Steady and low"))
        // The chosen voice is Standard's alone.
        #expect(VoicePair.suggested(for: .future, chosen: "Mine") == VoicePair(woman: "Clear and bright", man: "Steady and low"))
    }

    /// Every name the table gives is a voice this build offers, so a look never suggests one that isn't there.
    @Test func everyNameIsAVoiceThatIsThere() {
        for found: Set<MadeVoice.Kind> in [[], [.family, .familyMale]] {
            let offered = Set(MadeVoice.offered(found: found).map(\.name))
            for look in Look.allCases {
                let pair = VoicePair.suggested(for: look, found: found)
                #expect(offered.contains(pair.woman), "\(look) \(pair.woman)")
                #expect(offered.contains(pair.man), "\(look) \(pair.man)")
            }
        }
    }

    @Test func theNamesBecomeVoices() throws {
        let pair = VoicePair.suggested(for: .future)
        let voices = pair.voices()
        #expect(voices.woman.parts == [.init(.sarah, 5), .init(.emma, 5)])
        #expect(voices.man.parts == [.init(.george, 5), .init(.michael, 5)])
        // One already made with the name comes first.
        let mine = try #require(MadeVoice(name: "Clear and bright", parts: [.init(.bella, 5)]))
        #expect(pair.voices(made: [mine]).woman == mine)
        // The private voices, when their files are there.
        let warm = VoicePair.suggested(for: .warm, found: [.family, .familyMale]).voices(found: [.family, .familyMale])
        #expect(warm.woman.kind == .family && warm.man.kind == .familyMale)
        // A name with no voice speaks as Crisp and cheerful.
        #expect(VoicePair(woman: "Gone", man: "Family voice 2").voices().man.name == "Crisp and cheerful")
    }
}
