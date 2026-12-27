import Foundation
import Testing
@testable import InglenookCore

/// The stage beside the conversation (docs/plans/conversation-first.md): plain code picks what it
/// shows from the answer, a made-up id or name shows nothing, and your own tap wins over the next
/// answer. Invented people, events and dates (rule 7).
@Suite("Conversation stage")
struct ConversationStageTests {
    static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    /// Wednesday 6 January 2027, mid-morning.
    static let now = utc.date(from: DateComponents(year: 2027, month: 1, day: 6, hour: 10))!

    static let sam = UUID()
    static let ella = UUID()
    static let lego = UUID()

    static let directory = StageDirectory(
        people: [.init(id: sam, names: ["Sam", "Sammy"]), .init(id: ella, names: ["Ella"])],
        collections: [.init(id: lego, name: "Lego Botanical", owner: "Ella")],
        eventDays: ["E1": "2027-01-07", "E2": "2027-01-07", "E3": "2027-01-09"])

    static func pick(_ answer: StageAnswer) -> StageView? {
        StagePicker.view(for: answer, in: directory, now: now, calendar: utc)
    }

    static func ask(_ question: String) -> StageView? {
        pick(StageAnswer(question: question))
    }

    static func event(_ id: String) -> ContextItem {
        ContextItem(id: id, source: .calendar, title: "Swimming")
    }

    // MARK: The words of the question

    @Test func aDayNamedInTheQuestionShowsThatDay() {
        #expect(Self.ask("What's on Thursday?") == .day("2027-01-07"))
        #expect(Self.ask("Anything tomorrow?") == .day("2027-01-07"))
        #expect(Self.ask("What's on today") == .day("2027-01-06"))
        #expect(Self.ask("And yesterday?") == .day("2027-01-05"))
        // Today is a Wednesday: "Wednesday" is today, and "next Wednesday" a week on.
        #expect(Self.ask("What about Wednesday?") == .day("2027-01-06"))
        #expect(Self.ask("What about next Wednesday?") == .day("2027-01-13"))
        #expect(Self.ask("What's on Monday") == .day("2027-01-11"))
    }

    @Test func theFixedViewsFollowTheirWords() {
        #expect(Self.ask("What's for dinner tonight?") == .meals)
        #expect(Self.ask("What's on the shopping list?") == .shoppingList)
        #expect(Self.ask("When is the car insurance due?") == .bills)
        #expect(Self.ask("What's on my to-do list?") == .toDos)
        #expect(Self.ask("Any chores left") == .toDos)
        #expect(Self.ask("How busy is the week?") == .week)
        #expect(Self.ask("What's Sammy up to?") == .person(Self.sam))
        #expect(Self.ask("Has she got the whole Lego Botanical set?") == .collection(Self.lego))
    }

    @Test func aQuestionAboutNothingOnTheListLeavesTheStage() {
        #expect(Self.ask("Tell me a joke") == nil)
        #expect(Self.ask("") == nil)
        // A name that isn't in the family is not a person.
        #expect(Self.ask("What's Zebedee doing") == nil)
    }

    @Test func wordsMatchWholeNotInsideOtherWords() {
        // "Samosas" is not Sam, and "weekly" is not the week.
        #expect(Self.ask("Do we like samosas") == nil)
        #expect(Self.ask("Is it weekly") == nil)
    }

    // MARK: What the answer names

    @Test func eventsAllOnOneDayShowThatDaysTimeline() {
        let answer = StageAnswer(question: "Is anything clashing?", mentions: [Self.event("E1"), Self.event("E2")])
        #expect(Self.pick(answer) == .day("2027-01-07"))
    }

    @Test func itemsOnSeveralDaysShowAsTheyWereNamed() {
        let reminder = ContextItem(id: "R1", source: .reminders, title: "Pack kit")
        let answer = StageAnswer(question: "What's coming up?", mentions: [Self.event("E1"), Self.event("E3"), reminder])
        #expect(Self.pick(answer) == .mentioned([Self.event("E1"), Self.event("E3"), reminder]))
    }

    @Test func aChangeProposedWinsSoConfirmIsNextToIt() {
        let move = ProposedAction(tool: "calendar.update", arguments: ["eventID": "E3"])
        let answer = StageAnswer(question: "What's for dinner?", mentions: [Self.event("E1")], proposed: [move])
        #expect(Self.pick(answer) == .day("2027-01-09"))
    }

    @Test func eachKindOfChangeHasItsPlace() {
        func place(_ tool: String, _ arguments: [String: String] = [:]) -> StageView? {
            StagePicker.view(for: ProposedAction(tool: tool, arguments: arguments), in: Self.directory, calendar: Self.utc)
        }
        #expect(place("calendar.create", ["title": "Vet", "start": "2027-01-09T10:00:00"]) == .day("2027-01-09"))
        #expect(place("calendar.create", ["title": "Vet"]) == nil)
        #expect(place("calendar.update", ["eventID": "E1", "start": "2027-01-12T09:00:00"]) == .day("2027-01-12"))
        #expect(place("calendar.delete", ["eventID": "E1"]) == .day("2027-01-07"))
        #expect(place("calendar.deleteMany", ["eventIDs": "E3, E1"]) == .day("2027-01-09"))
        #expect(place("reminders.create", ["title": "Pack kit"]) == .toDos)
        #expect(place("chores.add", ["title": "Empty the dishwasher"]) == .toDos)
        #expect(place("bills.add", ["title": "Car insurance"]) == .bills)
        #expect(place("meals.plan", ["day": "2027-01-08"]) == .meals)
        #expect(place("meals.shop", ["text": "milk"]) == .shoppingList)
        #expect(place("collections.build", ["name": "Lego botanical", "person": "Ella"]) == .collection(Self.lego))
        #expect(place("collections.build", ["name": "Stickers", "person": "Sam"]) == .person(Self.sam))
        #expect(place("profiles.add", ["person": "sammy", "field": "likes", "text": "climbing"]) == .person(Self.sam))
        #expect(place("memory.save", ["text": "Sam swims on Tuesdays"]) == nil)
        #expect(place("messages.draft", ["to": "Ella"]) == nil)
    }

    // MARK: A made-up id or name shows nothing

    @Test func aMadeUpEventIdHasNoDay() {
        let delete = ProposedAction(tool: "calendar.delete", arguments: ["eventID": "NOT-SHOWN"])
        // No day for it, and the question names none, so the stage stays where it is.
        #expect(Self.pick(StageAnswer(question: "Delete it", proposed: [delete])) == nil)
    }

    @Test func aViewIsNamedOnlyFromTheFixedList() {
        func named(_ name: String) -> StageView? {
            StagePicker.view(named: name, in: Self.directory, now: Self.now, calendar: Self.utc)
        }
        #expect(named("meals") == .meals)
        #expect(named("Shopping list") == .shoppingList)
        #expect(named("to-dos") == .toDos)
        #expect(named("day:2027-01-09") == .day("2027-01-09"))
        #expect(named("day:tomorrow") == .day("2027-01-07"))
        #expect(named("person:Ella") == .person(Self.ella))
        #expect(named("collection:lego botanical") == .collection(Self.lego))
        // Anything else is nothing: not a view, not a day, not someone in the family.
        #expect(named("a lovely chart") == nil)
        #expect(named("day:2027-02-30") == nil)
        #expect(named("person:Zebedee") == nil)
        #expect(named("collection:Stamps") == nil)
    }

    @Test func aNamedViewComesAfterAChangeAndBeforeTheWords() {
        let answer = StageAnswer(question: "What's for dinner?", named: "bills")
        #expect(Self.pick(answer) == .bills)
        let madeUp = StageAnswer(question: "What's for dinner?", named: "person:Zebedee")
        #expect(Self.pick(madeUp) == .meals)
    }

    // MARK: Your tap wins

    @Test func theStageFollowsEachAnswer() {
        var follower = StageFollower()
        #expect(follower.showing == .today)
        let moved = follower.answered(.meals)
        #expect(moved)
        #expect(follower.showing == .meals)
        // Nothing to show leaves it where it is.
        let stayed = !follower.answered(nil)
        #expect(stayed)
        #expect(follower.showing == .meals)
    }

    @Test func yourTapWinsOverTheNextAnswerOnly() {
        var follower = StageFollower()
        follower.tapped(.shoppingList)
        #expect(follower.heldByTap)
        let held = !follower.answered(.meals)
        #expect(held)
        #expect(follower.showing == .shoppingList)
        #expect(!follower.heldByTap)
        // The answer after that is followed again.
        let followed = follower.answered(.bills)
        #expect(followed)
        #expect(follower.showing == .bills)
    }

    @Test func aNewConversationGoesBackToToday() {
        var follower = StageFollower()
        follower.tapped(.week)
        follower.startAgain()
        #expect(follower.showing == .today)
        #expect(!follower.heldByTap)
    }

    // MARK: Confirm next to what it changes

    @Test func aChangeSitsUnderItsRowWhenTheRowIsOnShow() {
        let move = (id: UUID(), action: ProposedAction(tool: "calendar.update", arguments: ["eventID": "E1"]))
        let tick = (id: UUID(), action: ProposedAction(tool: "reminders.complete", arguments: ["reminderID": "R1"]))
        let new = (id: UUID(), action: ProposedAction(tool: "calendar.create", arguments: ["title": "Vet"]))
        let elsewhere = (id: UUID(), action: ProposedAction(tool: "calendar.delete", arguments: ["eventID": "E3"]))
        let placed = StagePlacement.place([move, tick, new, elsewhere], rows: [.event("E1"), .reminder("R1")])
        #expect(placed.underRow[.event("E1")] == [move.id])
        #expect(placed.underRow[.reminder("R1")] == [tick.id])
        // A new event has no row yet, and one whose row isn't on show waits at the top.
        #expect(placed.onTop == [new.id, elsewhere.id])
    }

    @Test func anIdOnTheWrongKindOfChangeIsNotAnAnchor() {
        let odd = ProposedAction(tool: "memory.save", arguments: ["eventID": "E1"])
        #expect(StagePlacement.anchor(for: odd) == nil)
    }
}
