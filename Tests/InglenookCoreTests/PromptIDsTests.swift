import Foundation
import Testing
@testable import InglenookCore

@Suite("Short ids for the on-device model")
struct PromptIDsTests {
    private static let series = "6F1C2A90-1111-2222-3333-444455556666:ABCDEF01-1111-2222-3333-444455556666"
    private let swimming = ContextItem(id: series + "#2027-01-14T16:00:00Z", source: .calendar, title: "Swimming", when: "Thu 14 Jan 16:00 to 17:00")
    private let nextSwimming = ContextItem(id: series + "#2027-01-21T16:00:00Z", source: .calendar, title: "Swimming", when: "Thu 21 Jan 16:00 to 17:00")
    private let tea = ContextItem(id: "E1", source: .calendar, title: "Tea with Gran")
    private var items: [ContextItem] { [swimming, tea, nextSwimming] }

    private func prompt(_ question: String) -> String { PromptBuilder.user(question: question, context: items) }

    @Test func theSameItemsAreShownWithShortIds() {
        let whole = prompt("When is \(nextSwimming.id)?")
        let ids = PromptIDs(items, in: whole, wordsOnly: true)
        let short = ids.shortening(whole)
        #expect(short == """
        Context:
        [calendar ref1] Swimming | Thu 14 Jan 16:00 to 17:00
        [calendar E1] Tea with Gran
        [calendar ref2] Swimming | Thu 21 Jan 16:00 to 17:00

        Question: When is ref2?
        """)
        // Nothing is lost on the way: the real ids give the same prompt again.
        #expect(ids.restoring(short) == whole)
    }

    @Test func whereAChangeMayBeProposedNothingIsShortened() {
        let whole = prompt("Move swimming to Friday")
        let ids = PromptIDs(items, in: whole, wordsOnly: false)
        #expect(ids.shortening(whole) == whole)
        #expect(ids.restoring("Moving ref1 and ref9.") == "Moving ref1 and ref9.")
        let reply = BrainReply(reply: "Moving ref1.", actions: [ProposedAction(tool: "calendar.delete", arguments: ["eventID": "ref1"])],
                               skills: [SkillDraft(name: "ref1", instruction: "ref2")], memories: ["ref1"], mentions: ["ref1", swimming.id])
        #expect(ids.restoring(reply) == reply)
        #expect(ids.restoring(reply).mentioned(in: items).map(\.id) == [swimming.id])
    }

    @Test func theItemsAnAnswerNamesComeBackByTheirRealIds() {
        let ids = PromptIDs(items, in: prompt("What's on?"), wordsOnly: true)
        let back = ids.restoring(BrainReply(reply: "Swimming is at four [calendar ref1]. Then ref2.", mentions: ["[calendar ref1]", "E1", "REF2"]))
        #expect(back.mentions == ["[calendar \(swimming.id)]", "E1", nextSwimming.id])
        #expect(back.mentioned(in: items).map(\.id) == [swimming.id, tea.id, nextSwimming.id])
        // Neither kind of id reaches the person.
        let said = back.readable(shown: items)
        #expect(said.hasPrefix("Swimming is at four") && !said.contains("ref") && !said.contains("6F1C2A90"))
    }

    @Test func everyOtherPartOfAnAnswerHasTheRealIdsToo() {
        let ids = PromptIDs(items, in: prompt("What's on?"), wordsOnly: true)
        let back = ids.restoring(BrainReply(
            reply: "", actions: [ProposedAction(tool: "calendar.deleteMany", arguments: ["eventIDs": "ref1, E1,ref2"])],
            skills: [SkillDraft(name: "Look at ref1", instruction: "Check ref2")], memories: ["About ref2"]))
        #expect(TidyRules.ids(back.actions.first?.arguments["eventIDs"]) == [swimming.id, tea.id, nextSwimming.id])
        #expect(back.skills.first?.name == "Look at \(swimming.id)")
        #expect(back.skills.first?.instruction == "Check \(nextSwimming.id)")
        #expect(back.memories == ["About \(nextSwimming.id)"])
    }

    @Test func aShortIdThatWasNeverGivenIsLeftOut() {
        let ids = PromptIDs(items, in: prompt("What's on?"), wordsOnly: true)
        let back = ids.restoring(BrainReply(reply: "Swimming is at four [calendar ref3].", mentions: ["ref3", "[calendar ref12]", "ref1"]))
        #expect(back.mentions == [swimming.id])
        #expect(back.readable(shown: items) == "Swimming is at four.")
        // Other words that start the same way are words.
        #expect(ids.restoring("The referee has a ref and a refund.") == "The referee has a ref and a refund.")
    }

    @Test func aNameAlreadyInTheWordsIsNotUsed() {
        let whole = prompt("Is Ref1 the code for Thimble Row?")
        let ids = PromptIDs(items, in: whole, wordsOnly: true)
        let short = ids.shortening(whole)
        #expect(short.contains("[calendar ref2] Swimming | Thu 14 Jan") && short.contains("[calendar ref3] Swimming | Thu 21 Jan"))
        #expect(short.hasSuffix("Question: Is Ref1 the code for Thimble Row?"))
        #expect(ids.restoring("Ref1 is the code.") == "Ref1 is the code.")
        #expect(ids.restoring(short) == whole)
    }

    @Test func shortIdsStayAsTheyAre() {
        let ids = PromptIDs([tea], in: "[calendar E1] Tea with Gran", wordsOnly: true)
        #expect(ids.shortening("[calendar E1] Tea with Gran") == "[calendar E1] Tea with Gran")
        #expect(ids.restoring("Tea is at three.") == "Tea is at three.")
    }

    /// Read from the source: short ids go only with a question that asks the on-device model for words alone, and what
    /// it writes is put right in the answer shown as it is written, the whole answer and the one asked for again.
    @Test func theAppUsesThemOnlyForAnAnswerInWords() throws {
        let model = try OutsideClearingSourceTests.source("Shared/Model/AppModel.swift")
        let ask = try #require(OutsideClearingSourceTests.body(of: "    func ask(_ question: String", in: model))
        func count(_ words: String) -> Int { ask.components(separatedBy: words).count - 1 }
        #expect(count("let onlyWords = isEveryday || asksInWords && !looksForPhotos\n") == 1)
        #expect(count("PromptIDs(") == 1 && ask.contains("PromptIDs(words.items, in: system + \"\\n\\n\" + user, wordsOnly: onlyWords)"))
        let calls = count("OnDeviceBrain.reply(")
        #expect(calls == 2)
        #expect(count("user: ids.shortening(") == calls && count(", wordsOnly: onlyWords") == calls + 1)
        #expect(count("reply = ids.restoring(reply)\n") == calls)
        #expect(ask.contains("PartialReply(words: ids.restoring($0), finished: false)"))
    }
}
