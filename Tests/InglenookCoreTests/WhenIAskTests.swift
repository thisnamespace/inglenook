import Foundation
@testable import InglenookCore
import Testing

/// What is done as soon as it is asked for, and what is asked about first (agreed 2 Jan 2027). Names and dates are
/// invented. Now is Wednesday 30 December 2026, 10:00.
@Suite("When I ask") struct WhenIAskTests {
    static func clear(_ tool: String, _ arguments: [String: String], _ said: String, title: String? = nil, start: String? = nil, others: [String] = []) -> Bool {
        var change = SpokenYes.Change(action: ProposedAction(tool: tool, arguments: arguments), proposer: .cloudBrain, place: "Family", title: title)
        change.start = start.flatMap { ProposedDate.parse($0, timeZone: SpokenYesTests.calendar.timeZone) }
        return SpokenYes.isClear(change, in: said, others: others, now: SpokenYesTests.now, calendar: SpokenYesTests.calendar)
    }

    static let dentist = ["title": "Dentist", "start": "2027-01-01T09:00", "end": "2027-01-01T10:00"]

    @Test(arguments: ["Add dentist Friday at 9", "Can you put the dentist in on Friday at 9am?", "dentist fri 9:00", "Add dentist on 1 January at nine"])
    func anEventWithItsNameDayAndTimeIsClear(_ said: String) { #expect(Self.clear("calendar.create", Self.dentist, said), "\(said)") }

    @Test(arguments: ["Add dentist on Friday", "Add dentist at 9", "Add something on Friday at 9", "Add dentist Thursday at 9", "Add dentist Friday at 3", "Add dentist next Friday at 9", "Add it"])
    func oneWithAnyOfThemGuessedIsNot(_ said: String) { #expect(!Self.clear("calendar.create", Self.dentist, said), "\(said)") }

    @Test func aRepeatHasToBeAskedFor() {
        let weekly = Self.dentist.merging(["repeats": "weekly"]) { $1 }
        #expect(!Self.clear("calendar.create", weekly, "Add dentist Friday at 9"))
        #expect(Self.clear("calendar.create", weekly, "Add dentist every Friday at 9"))
    }

    @Test func aReminderNeedsNoDayButNotAGuessedOne() {
        #expect(Self.clear("reminders.create", ["title": "Ring Gran"], "Remind me to ring Gran"))
        #expect(!Self.clear("reminders.create", ["title": "Ring Gran", "due": "2026-12-31T09:00"], "Remind me to ring Gran"))
        #expect(Self.clear("reminders.create", ["title": "Ring Gran", "due": "2026-12-30T10:30"], "Remind me to ring Gran in half an hour"))
    }

    @Test func aMoveKeepsWhatWasNotMentioned() {
        func move(_ start: String, _ said: String, others: [String] = []) -> Bool {
            Self.clear("calendar.update", ["eventID": "e", "start": start], said, title: "Swimming lesson", start: "2027-01-01T16:00", others: others)
        }
        #expect(move("2027-01-02T16:00", "Move swimming to Saturday"))
        #expect(move("2027-01-01T17:00", "Move swimming to 5"))
        #expect(!move("2027-01-02T09:00", "Move swimming to Saturday"))
        #expect(!move("2027-01-02T17:00", "Move swimming to 5"))
        #expect(!move("2027-01-02T16:00", "Move it to Saturday"))
        // Two it could be.
        #expect(!move("2027-01-02T16:00", "Move swimming to Saturday", others: ["Swimming gala"]))
        #expect(move("2027-01-02T16:00", "Move the swimming lesson to Saturday", others: ["Swimming gala"]))
    }

    @Test func aTickIsForTheOneNamed() {
        #expect(Self.clear("reminders.complete", ["reminderID": "r"], "I've done the library books", title: "Library books back", others: ["Ring Gran"]))
        #expect(!Self.clear("reminders.complete", ["reminderID": "r"], "Tick that off", title: "Library books back"))
        #expect(!Self.clear("reminders.complete", ["reminderID": "r"], "Tick off the library one", title: "Library books back", others: ["Library card"]))
        var repeating = SpokenYesTests.change(ProposedAction(tool: "reminders.complete", arguments: ["reminderID": "r"]), title: "Bins out")
        repeating.repeats = true
        #expect(SpokenYesTests.needsTap(SpokenYesTests.standing([repeating]), because: "couldn't untick it"))
    }

    @Test func mealsAndChores() {
        #expect(Self.clear(MealProposal.planTool, ["day": "2027-01-01", "slot": "dinner", "title": "Fish pie"], "Plan fish pie for Friday"))
        // The dish was the AI's idea.
        #expect(!Self.clear(MealProposal.planTool, ["day": "2027-01-01", "slot": "dinner", "title": "Fish pie"], "Plan dinner for Friday"))
        #expect(Self.clear(MealProposal.recipeTool, ["title": "Banana bread", "text": "3 bananas"], "Save a recipe for banana bread"))
        #expect(!Self.clear(MealProposal.recipeTool, ["title": "Banana bread", "text": "3 bananas"], "Save that one"))
        #expect(!Self.clear(MealProposal.shopTool, ["text": "mince, pasta"], "Add what lasagne needs to the list"))
        #expect(Self.clear(BuildTools.chore, ["title": "Empty the dishwasher", "repeats": "daily"], "Ella empties the dishwasher every day"))
        #expect(!Self.clear(BuildTools.chore, ["title": "Empty the dishwasher", "repeats": "daily"], "Add a chore to empty the dishwasher"))
    }

    @Test func aFactIsKeptWhenAskedForInSoManyWords() {
        func keeps(_ fact: String, _ said: String) -> Bool { Self.clear(MemoryItem.saveTool, ["text": fact], said) }
        #expect(keeps("The boiler is serviced in March", "Remember the boiler is serviced in March"))
        #expect(keeps("Gran's bus is the 73", "Don't forget Gran's bus is the 73"))
        #expect(!keeps("Ella hates peas", "Ella hates peas"))
        #expect(!keeps("Gran's bus is the 37", "Remember Gran's bus is the 73"))
        #expect(!keeps("The family prefers early dinners", "Remember the boiler is serviced in March"))
        #expect(!keeps("Ella is allergic to nuts", "Remember Ella is allergic to nuts"))
        #expect(!keeps("Gran lives in Leeds", "Do you remember where Gran lives in Leeds?"))
    }

    @Test func aLikeIsKeptAndHowSomeoneEatsIsAskedAbout() {
        func adds(_ field: String, _ text: String, _ said: String) -> Bool { Self.clear(ProfileBook.addTool, ["person": "Ella", "field": field, "text": text], said) }
        #expect(adds("likes", "climbing", "Remember Ella likes climbing"))
        #expect(adds("likes", "climbing", "Add climbing to Ella's likes"))
        #expect(!adds("likes", "climbing", "Ella went climbing"))
        #expect(!adds("allergies", "nuts", "Remember Ella is allergic to nuts"))
        #expect(!adds("food", "vegetarian", "Remember Ella is vegetarian"))
    }

    /// Not by a yes either: it is read on its card.
    @Test func anAllergyNeedsTheTap() {
        var policy = SpokenYesTests.policy()
        for source in [ConnectorID.memory, .profiles] { policy.set(Grant(access: .readWrite), for: source) }
        let fact = ProposedAction(tool: MemoryItem.saveTool, arguments: ["text": "Ella is allergic to nuts"])
        #expect(SpokenYesTests.needsTap(SpokenYesTests.standing([SpokenYesTests.change(fact)], policy: policy), because: "allergy"))
        let boiler = ProposedAction(tool: MemoryItem.saveTool, arguments: ["text": "The boiler is serviced in March."])
        #expect(SpokenYesTests.standing([SpokenYesTests.change(boiler)], policy: policy) == .word(.addAsked, question: "I'll remember: The boiler is serviced in March. Shall I?"))
    }

    @Test func aDeleteIsNeverClear() { #expect(!Self.clear("calendar.delete", ["eventID": "e"], "Delete the dentist on Friday at 9", title: "Dentist")) }

    @Test func atHomeTheWordsHaveToTellItAndNameSomething() {
        #expect(SpokenYes.asksAtHome("Dim Lounge lamp to 30%", in: "Make it cosy in the lounge"))
        #expect(!SpokenYes.asksAtHome("Turn on Kitchen light", in: "It's dark in the kitchen"))
        #expect(!SpokenYes.asksAtHome("Turn on Kitchen light", in: "Make it cosy in the lounge"))
        #expect(!SpokenYes.asksAtHome("Turn on Kitchen light", in: "Don't turn on the kitchen light"))
        #expect(!SpokenYes.asksAtHome("Turn on Kitchen light", in: "Is the kitchen light on?"))
    }

    // MARK: The choice

    @Test func itStartsAtDoingItButNotForSomeoneWhoHadAskedForMoreQuestions() throws {
        func read(_ json: String) throws -> AppSettings { try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8)) }
        #expect(AppSettings.standard.whenIAsk == .doIt)
        #expect(try read("{}").whenIAsk == .doIt)
        #expect(try read(#"{"spokenYes":"deleteAndSend"}"#).whenIAsk == .doIt)
        let before = try read(#"{"spokenYes":"addAndPlan"}"#)
        #expect(before.whenIAsk == .askFirst && before.spokenYes == .addAndPlan)
        #expect(try read(#"{"whenIAsk":"whatever"}"#).whenIAsk == .askFirst)
        var chosen = before
        chosen.choose(.doIt)
        let kept = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(chosen))
        #expect(kept.whenIAsk == .doIt && kept.spokenYes == .deleteAndSend)
    }
}
