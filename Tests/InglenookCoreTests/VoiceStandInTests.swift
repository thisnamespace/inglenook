import Foundation
import Testing
@testable import InglenookCore

/// A woman's voice that can't speak was stood in for by Daniel (Michael, 27 Dec 2026).
@Suite("Voice stand-in")
struct VoiceStandInTests {
    static let voices = [
        VoiceOption(id: "gb.daniel", name: "Daniel", language: "en-GB", quality: .enhanced, sex: .man),
        VoiceOption(id: "gb.kate", name: "Kate", language: "en-GB", quality: .standard, sex: .woman),
        VoiceOption(id: "us.zoe", name: "Zoe", language: "en-US", quality: .standard, sex: .woman),
        VoiceOption(id: "me", name: "Sam's voice", language: "en-GB", quality: .premium, isPersonal: true, sex: .woman)
    ]

    @Test func everyStarterSaysWhoseItSoundsLike() {
        let men: Set<String> = [MadeVoice.Starter.calmAndDeep, MadeVoice.Starter.steadyAndLow, MadeVoice.Starter.george]
        for voice in MadeVoice.starters { #expect(voice.sex == (men.contains(voice.name) ? .man : .woman), "\(voice.name)") }
        #expect(MadeVoice.family.sex == .woman && MadeVoice.familyMale.sex == .man)
    }

    @Test func aWomansVoiceIsStoodInForByAWomans() {
        func standIn(_ sex: VoiceSex?, saved: String? = nil) -> String? {
            VoiceRanking.standIn(for: sex, saved: saved, from: Self.voices, language: "en-GB")?.id
        }
        #expect(standIn(.woman) == "gb.kate")
        #expect(standIn(.man) == "gb.daniel")
        // The one saved, unless it is a different sex.
        #expect(standIn(.woman, saved: "us.zoe") == "us.zoe")
        #expect(standIn(.woman, saved: "gb.daniel") == "gb.kate")
        // A real person's voice only if they chose it.
        #expect(standIn(.woman, saved: "me") == "me")
        // None of the kind on the device: any voice rather than silence.
        #expect(VoiceRanking.standIn(for: .woman, saved: nil, from: [Self.voices[0]], language: "en-GB")?.id == "gb.daniel")
    }

    @Test func aStepNamesNoOneAndNothingAsked() {
        #expect(AskStep.searching("Claude").words == "Claude is searching the web\u{2026}")
        #expect(AskStep.weather.spoken == "Checking the weather.")
    }
}
