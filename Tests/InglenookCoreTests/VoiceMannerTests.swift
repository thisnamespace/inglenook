import Foundation
import InglenookCore
import Testing

@Suite("A voice's own way of speaking") struct VoiceMannerTests {
    static let answers = [
        "Swimming is at 17:30 on Tuesday. Ella's party is on Saturday afternoon.",
        "Council tax is £182.50, due on 28 December.",
        "Shall I add Dentist on Friday at 09:00?",
        "Sam is at 12 Mill Lane until 16:45.",
        "Rain after lunch. The recycling goes out tonight.",
    ]

    /// The promise that makes this safe: whatever is added, the answer is in there word for word.
    @Test(arguments: VoiceManner.allCases) func theAnswerIsAlwaysSaidWordForWord(manner: VoiceManner) {
        for answer in Self.answers {
            for turn in 0..<40 { #expect(manner.spoken(answer, turn: turn).contains(answer)) }
        }
    }

    @Test func asWrittenAddsNothing() {
        for answer in Self.answers { for turn in 0..<6 { #expect(VoiceManner.plain.spoken(answer, turn: turn) == answer) } }
    }

    @Test func thePhrasesTakeTurnsAndOneAnswerInThreeHasNone() {
        let answer = "Tuesday is free after four."
        #expect(VoiceManner.crisp.spoken(answer, turn: 0) == "Now then, " + answer)
        #expect(VoiceManner.crisp.spoken(answer, turn: 1) == answer + " There we are.")
        #expect(VoiceManner.crisp.spoken(answer, turn: 2) == answer)
        #expect(VoiceManner.crisp.spoken(answer, turn: 3) == "Right you are. " + answer)
        #expect(VoiceManner.courteous.spoken(answer, turn: 0) == "Certainly. " + answer)
        #expect(VoiceManner.courteous.spoken(answer, turn: 1) == answer + " Do carry on.")
    }

    @Test func aPhraseThatFitsComesFirst() {
        #expect(VoiceManner.crisp.spoken("Rain after lunch.", turn: 1) == "Rain after lunch. Umbrellas at the ready.")
        #expect(VoiceManner.courteous.spoken("The recycling goes out tonight.", turn: 1).hasSuffix("Glamorous work, but there it is."))
        #expect(VoiceManner.crisp.spoken("No rain today.", turn: 1) == "No rain today. There we are.")
    }

    @Test(arguments: [
        "Percy is allergic to nuts.", "The inhaler is in the kitchen drawer.", "Gran's funeral is on Friday at 11:00.",
        "That change wasn't made. Calendars is set to Read only.", "Call 999.", "I couldn't find it.", "Sam is stuck at the hospital.",
        "The dentist can’t see Ella on Friday.", "The rent is overdue.",
    ]) func nothingIsAddedWhereItCouldJar(answer: String) {
        for manner in VoiceManner.allCases { for turn in 0..<9 { #expect(manner.spoken(answer, turn: turn) == answer) } }
    }

    @Test func aQuestionOrAWaitingChangeIsTheLastThingHeard() {
        let asks = ["Shall I add it?", "Added to the list. One change is waiting for your tap on the screen."]
        for ask in asks {
            for manner in VoiceManner.allCases { for turn in 0..<12 { #expect(manner.spoken(ask, turn: turn).hasSuffix(ask)) } }
        }
    }

    @Test func anAnswerThatOpensItselfGetsNoOpener() {
        #expect(VoiceManner.crisp.spoken("Good morning, Sam. Three things today.", turn: 0) == "Good morning, Sam. Three things today.")
        #expect(VoiceManner.crisp.spoken("Yes, Friday is free.", turn: 0) == "Yes, Friday is free.")
        #expect(VoiceManner.crisp.spoken("  ", turn: 0) == "  ")
    }

    @Test func eachVoiceComesWithItsOwn() throws {
        func starter(_ name: String) throws -> MadeVoice { try #require(MadeVoice.starters.first { $0.name == name }) }
        #expect(try starter("Crisp and cheerful").speakingManner == .crisp)
        #expect(try starter("Calm and deep").speakingManner == .courteous)
        #expect(try starter("Clear and bright").speakingManner == .bright)
        #expect(try starter("Emma").speakingManner == .plain)
        #expect(MadeVoice.family.speakingManner == .crisp)
        #expect(MadeVoice.familyMale.speakingManner == .courteous)
        var mine = try starter("Emma")
        mine.manner = .warm
        #expect(mine.speakingManner == .warm)
    }

    @Test func itCanBeSwitchedOffAndOlderSettingsStartWithItOn() throws {
        var settings = VoiceSettings()
        settings.save(MadeVoice.crispAndCheerful)
        settings.speaksWith = MadeVoice.crispAndCheerful.id
        #expect(settings.manner(language: "en-GB") == .crisp)
        settings.ownManner = false
        #expect(settings.manner(language: "en-GB") == .plain)
        #expect(try JSONDecoder().decode(VoiceSettings.self, from: JSONEncoder().encode(settings)) == settings)
        #expect(try JSONDecoder().decode(VoiceSettings.self, from: Data(#"{"identifier":"gb.serena"}"#.utf8)).ownManner)
        // One of Apple's voices says the words as written.
        #expect(VoiceSettings(identifier: "gb.serena").manner(language: "en-GB") == .plain)
    }

    @Test func aMannerIsKeptWithTheVoiceAndOneFromANewerBuildIsItsStarters() throws {
        var voice = MadeVoice.crispAndCheerful
        voice.manner = .calm
        let data = try JSONEncoder().encode(voice)
        #expect(try JSONDecoder().decode(MadeVoice.self, from: data).speakingManner == .calm)
        let newer = try #require(String(data: data, encoding: .utf8)).replacingOccurrences(of: "\"calm\"", with: "\"piratical\"")
        #expect(try JSONDecoder().decode(MadeVoice.self, from: Data(newer.utf8)).speakingManner == .crisp)
    }
}
