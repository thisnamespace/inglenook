import Foundation
import Testing
@testable import InglenookCore

/// Ask never shows raw JSON, and the rows under an answer only ever come from what the brain was shown.
@Suite("Ask replies")
struct AskReplyTests {
    let shown = [
        ContextItem(id: "E1", source: .calendar, title: "Swimming", when: "Sat 13 Dec 09:00 to 10:00", detail: "Ella"),
        ContextItem(id: "E2", source: .calendar, title: "Party at the Hall", when: "Sat 13 Dec 09:30 to 11:30"),
        ContextItem(id: "R1", source: .reminders, title: "Buy a present"),
    ]

    // MARK: Words a person can read

    func readable(_ text: String, shown: [ContextItem]? = nil) -> String {
        BrainReply(reply: text).readable(shown: shown ?? self.shown)
    }

    @Test func dropsBracketedIds() {
        #expect(readable("Sam has Swimming at nine [calendar E1] and the party at half past [E2].")
                == "Sam has Swimming at nine and the party at half past.")
        #expect(readable("Buy a present (id: R1) before Saturday.") == "Buy a present before Saturday.")
        #expect(readable("Swimming [calendar] first.") == "Swimming first.")
    }

    @Test func dropsALongCalendarIdInTheOpen() {
        let long = "7F3A9C21-4B6D-4E88-9A11-2C3D4E5F6A7B:0B1C2D3E4F5A6B7C"
        let items = [ContextItem(id: long, source: .calendar, title: "Swimming", when: "Sat 13 Dec 09:00 to 10:00")]
        #expect(readable("Swimming, event \(long), starts at nine.", shown: items) == "Swimming, event, starts at nine.")
    }

    @Test func keepsWordsThatOnlyLookLikeShortIds() {
        #expect(readable("Gran lives near E1, so it's close.") == "Gran lives near E1, so it's close.")
        #expect(readable("The party (at the Hall) runs late.") == "The party (at the Hall) runs late.")
    }

    @Test func unwrapsAWholeAnswerWrittenAsText() {
        let nested = #"{"reply": "Saturday is busy.", "mentions": ["E1"]}"#
        #expect(readable(nested) == "Saturday is busy.")
        #expect(readable("Here you go: {\"id\": \"E1\", \"title\": \"Swimming\"} Swimming at nine.")
                == "Here you go: Swimming at nine.")
    }

    @Test func nothingLeftReadsAsUnreadable() {
        #expect(readable("[calendar E1] [E2]") == BrainReply.unreadable)
        #expect(readable("{\"id\": \"E1\"}") == BrainReply.unreadable)
        #expect(readable("") == "")
    }

    @Test func plainWordsPassThrough() {
        #expect(readable("Alex is free after four.") == "Alex is free after four.")
    }

    // MARK: Reading the reply

    @Test func readsMentions() {
        let reply = BrainReply.parse(#"{"reply": "Saturday is busy.", "mentions": ["E1", "E2"]}"#)
        #expect(reply.reply == "Saturday is busy.")
        #expect(reply.mentions == ["E1", "E2"])
    }

    @Test func forgivesATrailingComma() {
        let reply = BrainReply.parse(#"{"reply": "Saturday is busy.", "mentions": ["E1",],}"#)
        #expect(reply.reply == "Saturday is busy.")
        #expect(reply.mentions == ["E1"])
    }

    @Test func aCommaInsideTheReplyIsKept() {
        let reply = BrainReply.parse(#"{"reply": "Swimming, then the party,}", "mentions": ["E1",]}"#)
        #expect(reply.reply == "Swimming, then the party,}")
    }

    @Test func takesTheFirstObjectThatReads() {
        let text = #"{"reply": "Swimming at nine."} {"reply": "And a party."}"#
        #expect(BrainReply.parse(text).reply == "Swimming at nine.")
    }

    @Test func dropsOneBadActionAndKeepsTheRest() {
        let text = #"{"reply": "Done.", "actions": [{"tool": "calendar.create", "arguments": {"title": "Swim"}}, {"tool": 7}]}"#
        let reply = BrainReply.parse(text)
        #expect(reply.reply == "Done.")
        #expect(reply.actions.map(\.tool) == ["calendar.create"])
    }

    @Test func pullsTheReplyOutOfBrokenJSON() {
        // Cut off part way, as a small model can be.
        let text = #"{"reply": "Ella swims at 9, then \"the party\".", "actions": [{"tool": "calendar.cre"#
        #expect(BrainReply.parse(text).reply == #"Ella swims at 9, then "the party"."#)
    }

    @Test func neverShowsJSONItCannotRead() {
        #expect(BrainReply.parse(#"{"answer": 3, "#).reply == BrainReply.unreadable)
        #expect(BrainReply.parse("```json\n{oops}\n```").reply == BrainReply.unreadable)
    }

    @Test func plainWordsStayTheReply() {
        #expect(BrainReply.parse("Nothing on Saturday.").reply == "Nothing on Saturday.")
    }

    // MARK: Rows under the answer

    @Test func showsOnlyItemsTheBrainWasShown() {
        let reply = BrainReply(reply: "", mentions: ["E2", "made-up", "R1"])
        #expect(reply.mentioned(in: shown).map(\.id) == ["E2", "R1"])
    }

    @Test func readsIdsWrittenWithTheirSource() {
        let reply = BrainReply(reply: "", mentions: ["[calendar E1]", "reminders R1", " E2 "])
        #expect(reply.mentioned(in: shown).map(\.id) == ["E1", "R1", "E2"])
    }

    @Test func showsEachItemOnceAndNoMoreThanTheLimit() {
        let reply = BrainReply(reply: "", mentions: ["E1", "E1", "E2", "R1"])
        #expect(reply.mentioned(in: shown, limit: 2).map(\.id) == ["E1", "E2"])
    }

    // MARK: Apple's models

    @Test func guidedActionsHaveAFieldForEveryArgument() {
        let used = Set(ToolDescriptor.all.flatMap { $0.arguments.keys })
        #expect(used == Set(GuidedActionFields.names))
    }

    @Test func dropsProposalsToAddWhatTheFamilyAlreadyHas() throws {
        var london = Calendar(identifier: .gregorian)
        london.timeZone = try #require(TimeZone(identifier: "Europe/London"))
        let start = try #require(london.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 9)))
        let swim = FamilyEvent(id: "E1", title: "Swimming", start: start, end: start.addingTimeInterval(3600),
                               isAllDay: false, calendarID: "C", calendarTitle: "Family")
        let actions = [
            ProposedAction(tool: "calendar.create", arguments: ["title": "swimming ", "start": "2026-12-13T09:00:00"]),
            ProposedAction(tool: "calendar.create", arguments: ["title": "Swimming", "start": "2026-12-20T09:00:00"]),
            ProposedAction(tool: "reminders.create", arguments: ["title": "Buy a present"]),
            ProposedAction(tool: "reminders.create", arguments: ["title": "Wrap the present"]),
        ]
        let kept = RepeatedProposals.dropping(actions, events: [swim], reminderTitles: ["Buy a present"], calendar: london)
        #expect(kept.map { $0.arguments["title"] } == ["Swimming", "Wrap the present"])
        #expect(kept.first?.arguments["start"] == "2026-12-20T09:00:00")
    }

    // MARK: The prompt

    @Test func bothFormatsAskForMentionsAndPlainWords() {
        let utc = TimeZone(identifier: "UTC")!
        let json = PromptBuilder.system(policy: AccessPolicy(), people: [], now: Date(), timeZone: utc)
        let guided = PromptBuilder.system(policy: AccessPolicy(), people: [], now: Date(), timeZone: utc, guided: true)
        #expect(json.contains(#""mentions""#))
        #expect(json.contains("Reply with one JSON object"))
        #expect(!guided.contains("Reply with one JSON object"))
        #expect(guided.contains("no JSON"))
    }

    @Test func appleModelsSeeEarlierRepliesAsPlainWords() {
        let history = [ConversationTurn(role: .user, text: "Saturday?"), ConversationTurn(role: .assistant, text: "Swimming at nine.")]
        let prompt = PromptBuilder.user(question: "And Sunday?", context: [], history: history)
        #expect(prompt.contains("Inglenook: Swimming at nine.\n"))
        #expect(!prompt.contains(#"{"reply""#))
    }

    // MARK: Format a model leaves behind

    @Test func dropsAnObjectCutOffPartWay() {
        let cut = #"I'll add that. {"tool": "calendar.create", "arguments": {"title": "Swim", "start": "2026-12-24T10:00""#
        #expect(readable(cut) == "I'll add that.")
        #expect(BrainReply.parse(cut).readable(shown: shown) == "I'll add that.")
    }

    @Test func dropsCodeFencesAndEmptyBrackets() {
        let fenced = "Here you go:\n```json\n[{\"tool\": \"calendar.create\", \"arguments\": {\"title\": \"Swim\"}}]\n```"
        #expect(readable(fenced) == "Here you go:")
        #expect(BrainReply.parse(fenced).readable(shown: shown) == "Here you go:")
        #expect(readable("Swimming at 5.\n\nactions: [{tool: calendar.create}]") == "Swimming at 5.")
    }

    @Test func readsAnAnswerUnderAnotherName() {
        #expect(BrainReply.parse(#"{"answer": "Swimming at 5", "actions": []}"#).reply == "Swimming at 5")
        #expect(BrainReply.parse(#"{"response": "Swimming at 5"}"#).reply == "Swimming at 5")
    }

    @Test func aLoneActionIsNeverShownAsWords() {
        let lone = #"{"tool": "calendar.create", "arguments": {"title": "Swim"}}"#
        #expect(BrainReply.parse(lone).readable(shown: shown) == BrainReply.unreadable)
    }
}
