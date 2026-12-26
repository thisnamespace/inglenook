import Foundation
import Testing
@testable import InglenookCore

/// "No, make it 6pm" replaces the card it is about, and a question sent but not answered is kept
/// across a lock.
@Suite("Waiting replacement")
struct WaitingReplacementTests {
    let five = ProposedAction(tool: "calendar.create", arguments: ["title": "Swimming", "start": "2027-01-04T17:00"])
    let gran = ProposedAction(tool: "reminders.create", arguments: ["title": "Ring Gran"])

    @Test func aCorrectedTimeReplacesTheCardItIsAbout() {
        let six = ProposedAction(tool: "calendar.create", arguments: ["title": "Swimming", "start": "2027-01-04T18:00"])
        let pairs = WaitingReplacement.pairs([six], waiting: [(id: "A", action: five), (id: "B", action: gran)])
        #expect(pairs == [six.id: "A"])
    }

    @Test func aRenamedChangeReplacesTheOnlyOneOfItsKind() {
        let renamed = ProposedAction(tool: "calendar.create", arguments: ["title": "Swim club", "start": "2027-01-04T18:00"])
        #expect(WaitingReplacement.pairs([renamed], waiting: [(id: "A", action: five)]) == [renamed.id: "A"])
        // Two new events: each is new unless its title matches.
        let other = ProposedAction(tool: "calendar.create", arguments: ["title": "Football", "start": "2027-01-05T18:00"])
        #expect(WaitingReplacement.pairs([renamed, other], waiting: [(id: "A", action: five)]).isEmpty)
    }

    @Test func aChangeToAnEventReplacesOnlyOneAboutTheSameEvent() {
        let move = ProposedAction(tool: "calendar.update", arguments: ["eventID": "E1", "start": "2027-01-04T17:00"])
        let again = ProposedAction(tool: "calendar.update", arguments: ["eventID": "E1", "start": "2027-01-04T18:00"])
        let elsewhere = ProposedAction(tool: "calendar.update", arguments: ["eventID": "E2", "start": "2027-01-04T18:00"])
        #expect(WaitingReplacement.pairs([again], waiting: [(id: 1, action: move)]) == [again.id: 1])
        #expect(WaitingReplacement.pairs([elsewhere], waiting: [(id: 1, action: move)]).isEmpty)
    }

    @Test func neverReplacesAnotherKindOfChange() {
        let fact = ProposedAction(tool: "memory.save", arguments: ["text": "Swimming"])
        #expect(WaitingReplacement.pairs([fact], waiting: [(id: "A", action: five)]).isEmpty)
        #expect(WaitingReplacement.pairs([five], waiting: [(id: "A", action: gran)]).isEmpty)
    }

    @Test func keepsAQuestionSentButNotAnswered() {
        #expect(KeptPlace.askDraft(typed: "", unanswered: "What's on Tuesday?") == "What's on Tuesday?")
        #expect(KeptPlace.askDraft(typed: "And Wednesday?", unanswered: "What's on Tuesday?") == "And Wednesday?")
        #expect(KeptPlace.askDraft(typed: "  ", unanswered: nil) == nil)
    }
}
