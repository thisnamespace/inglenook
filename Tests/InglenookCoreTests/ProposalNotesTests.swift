import Foundation
import Testing
@testable import InglenookCore

/// A change a brain proposes is never dropped without a word, and one written with numbers in it
/// is still read.
@Suite("Proposal notes")
struct ProposalNotesTests {
    @Test func readsNumbersTrueAndListsInArguments() {
        let text = #"""
        {"reply": "Saved.", "actions": [
          {"tool": "meals.saveRecipe", "arguments": {"title": "Leek soup", "text": "2 leeks", "serves": 4}},
          {"tool": "calendar.deleteMany", "arguments": {"eventIDs": ["E1", "E2"]}},
          {"tool": "checkins.change", "arguments": {"checkInID": "C1", "gap": 30.0, "firstAsk": null}},
          {"tool": "reminders.create", "arguments": {"title": "Ring Gran", "flag": true}}
        ]}
        """#
        let reply = BrainReply.parse(text)
        #expect(reply.actions.count == 4)
        #expect(reply.unreadActions == 0)
        #expect(reply.actions[0].arguments["serves"] == "4")
        #expect(reply.actions[1].arguments["eventIDs"] == "E1, E2")
        #expect(reply.actions[2].arguments["gap"] == "30")
        #expect(reply.actions[2].arguments["firstAsk"] == nil)
        #expect(reply.actions[3].arguments["flag"] == "true")
    }

    @Test func keepsAFractionAsWritten() {
        #expect(ArgumentValue.number(2.5) == "2.5")
        #expect(ArgumentValue.number(18) == "18")
    }

    @Test func countsChangesThatCouldNotBeRead() {
        let reply = BrainReply.parse(#"{"reply": "Done.", "actions": [{"arguments": {"title": "Swim"}}, {"tool": "reminders.create", "arguments": {"title": "Swim"}}, 7]}"#)
        #expect(reply.actions.count == 1)
        #expect(reply.unreadActions == 2)
        #expect(ProposalNotes.unread(reply.unreadActions)?.contains("2 changes") == true)
        #expect(ProposalNotes.unread(0) == nil)
    }

    @Test func readsOneActionWrittenOnItsOwn() {
        let one = BrainReply.parse(#"{"reply": "Added.", "actions": {"tool": "reminders.create", "arguments": {"title": "Swim"}}}"#)
        #expect(one.actions.map(\.tool) == ["reminders.create"])
        #expect(one.unreadActions == 0)
        let broken = BrainReply.parse(#"{"reply": "Added.", "actions": "add swimming"}"#)
        #expect(broken.actions.isEmpty)
        #expect(broken.unreadActions == 1)
    }

    @Test func readsASkillHourWrittenAsText() throws {
        let json = #"{"name": "Sunday look", "instruction": "Check next week", "tools": [], "schedule": {"kind": "weekly", "weekday": "1", "hour": "18", "minute": 30.0}}"#
        let draft = try JSONDecoder().decode(SkillDraft.self, from: Data(json.utf8))
        #expect(draft.schedule.weekday == 1)
        #expect(draft.schedule.hour == 18)
        #expect(draft.schedule.minute == 30)
    }

    @Test func saysWhyARepeatedProposalWasDropped() throws {
        var london = Calendar(identifier: .gregorian)
        london.timeZone = try #require(TimeZone(identifier: "Europe/London"))
        let start = try #require(london.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 9)))
        let swim = FamilyEvent(id: "E1", title: "Swimming", start: start, end: start.addingTimeInterval(3600),
                               calendarID: "C", calendarTitle: "Family")
        let actions = [
            ProposedAction(tool: "calendar.create", arguments: ["title": "Swimming", "start": "2026-12-13T09:00:00"]),
            ProposedAction(tool: "reminders.create", arguments: ["title": "Buy a present"]),
            ProposedAction(tool: "reminders.create", arguments: ["title": "Ring Gran"]),
        ]
        let sorted = RepeatedProposals.sorting(actions, events: [swim], reminderTitles: ["Buy a present"], calendar: london)
        #expect(sorted.kept.map { $0.arguments["title"] } == ["Ring Gran"])
        #expect(sorted.already == ["Swimming is already on the calendar that day, so it wasn't added again",
                                   "Buy a present is already a reminder, so it wasn't added again"])
    }

    @Test func namesTheSkillThatWasNotApprovedForAnAction() {
        let note = ProposalNotes.notInSkill(ProposedAction(tool: "calendar.delete", arguments: [:]), skill: "Sunday look")
        #expect(note == "Delete an event: the skill Sunday look wasn't approved to do that")
        #expect(ProposalNotes.skillsNotKept(0) == nil)
        #expect(ProposalNotes.skillsNotKept(1) != nil)
    }
}

/// A brain that runs out of room says so, rather than showing half an answer as a whole one.
@Suite("Cut-off answers")
struct CutOffReplyTests {
    @Test func claudeHasRoomForALongAnswer() throws {
        let request = try BrainRequest.make(settings: BrainSettings(kind: .claude), apiKey: "k", system: "s", user: "u")
        let body = try #require(request.httpBody)
        let json = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(json["max_tokens"] as? Int == 16_000)
    }

    @Test func spotsEachProvidersCutOff() {
        func data(_ text: String) -> Data { Data(text.utf8) }
        #expect(BrainRequest.wasCutOff(data(#"{"stop_reason":"max_tokens","content":[]}"#), kind: .claude))
        #expect(!BrainRequest.wasCutOff(data(#"{"stop_reason":"end_turn","content":[]}"#), kind: .claude))
        #expect(BrainRequest.wasCutOff(data(#"{"choices":[{"finish_reason":"length"}]}"#), kind: .openAI))
        #expect(!BrainRequest.wasCutOff(data(#"{"choices":[{"finish_reason":"stop"}]}"#), kind: .openAI))
        #expect(BrainRequest.wasCutOff(data(#"{"candidates":[{"finishReason":"MAX_TOKENS"}]}"#), kind: .gemini))
        #expect(BrainRequest.wasCutOff(data(#"{"done_reason":"length"}"#), kind: .ollama))
        #expect(!BrainRequest.wasCutOff(data("not json"), kind: .claude))
    }

    @Test func aCutOffAnswerSaysSo() {
        let cut = #"{"reply": "Saturday has Swimming at nine and the party at"#
        let reply = BrainReply.parse(cut)
        let words = CutOffReply.words(reply.readable(shown: []))
        #expect(words.hasPrefix("Saturday has Swimming at nine and the party at\u{2026}"))
        #expect(words.hasSuffix(CutOffReply.note))
        #expect(CutOffReply.words("") == CutOffReply.note)
        #expect(CutOffReply.words(BrainReply.unreadable) == CutOffReply.note)
        #expect(CutOffReply.words("All done.") == "All done.\n\n" + CutOffReply.note)
    }
}

/// Hands-free says when a change waits for a tap.
@Suite("Spoken answers")
struct SpokenAnswerTests {
    @Test func saysWhenAChangeIsWaiting() {
        #expect(SpokenAnswer.words("Swimming is at six.", waiting: 0) == "Swimming is at six.")
        #expect(SpokenAnswer.words("I can add that.", waiting: 1) == "I can add that. One change is waiting for your tap on the screen.")
        #expect(SpokenAnswer.words("Both added.", waiting: 2) == "Both added. 2 changes are waiting for your tap on the screen.")
        #expect(SpokenAnswer.words(" ", waiting: 0) == "No answer.")
    }
}
