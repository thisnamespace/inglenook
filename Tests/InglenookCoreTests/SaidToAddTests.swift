import Foundation
@testable import InglenookCore
import Testing

/// "Add dentist Friday at 9", read by plain code. Names and dates are invented.
@Suite("Asked for in so many words") struct SaidToAddTests {
    static let calendar = SpokenYesTests.calendar
    /// Wednesday 30 December 2026, 10:00.
    static let now = SpokenYesTests.now

    static func read(_ said: String, now: Date = now) -> ProposedAction? {
        SaidToAdd.read(said, people: ["Ella", "Sam"], now: now, calendar: calendar)
    }

    static func event(_ said: String) -> [String]? {
        guard let action = read(said), action.tool == "calendar.create" else { return nil }
        return [action.arguments["title"] ?? "", action.arguments["start"] ?? "", action.arguments["end"] ?? "", action.arguments["person"] ?? ""]
    }

    static func reminder(_ said: String) -> [String]? {
        guard let action = read(said), action.tool == "reminders.create" else { return nil }
        return [action.arguments["title"] ?? "", action.arguments["due"] ?? ""]
    }

    @Test(arguments: ["Add dentist Friday at 9", "add dentist on Friday at 9.", "Can you add dentist Friday at nine please?", "Add the dentist for Friday at 9 o'clock",
                      "Add dentist Friday 9am", "Please add dentist on Friday morning at 9", "Schedule dentist for Friday at 9", "Put dentist in the calendar for Friday at 9",
                      "Add dentist on 1 January at 9"])
    func anEvent(said: String) {
        #expect(Self.event(said) == ["Dentist", "2027-01-01T09:00", "2027-01-01T10:00", ""], "\(said)")
    }

    @Test func whoAndHowLong() {
        #expect(Self.event("Add swimming Tuesday 5pm for Ella") == ["Swimming", "2027-01-05T17:00", "2027-01-05T18:00", "Ella"])
        #expect(Self.event("Add piano to Ella's calendar on Thursday from 4 to 5") == ["Piano", "2026-12-31T16:00", "2026-12-31T17:00", "Ella"])
        #expect(Self.event("Add dinner with Gran on Friday evening at 7") == ["Dinner with Gran", "2027-01-01T19:00", "2027-01-01T20:00", ""])
        #expect(Self.event("Add afternoon tea Saturday at half past three") == ["Afternoon tea", "2027-01-02T15:30", "2027-01-02T16:30", ""])
        #expect(Self.event("Add bin day on Friday to the calendar") == ["Bin day", "2027-01-01", "", ""])
    }

    /// A time that has gone today is next week's, for a day of the week.
    @Test func neverInThePast() {
        #expect(Self.event("Add dentist Wednesday at 9") == ["Dentist", "2027-01-06T09:00", "2027-01-06T10:00", ""])
        #expect(Self.event("Add dentist Wednesday at 11") == ["Dentist", "2026-12-30T11:00", "2026-12-30T12:00", ""])
        #expect(Self.event("Add dentist today at 9") == nil)
    }

    @Test func aReminder() {
        #expect(Self.reminder("Remind me to ring Gran tomorrow at 6") == ["Ring Gran", "2026-12-31T18:00"])
        #expect(Self.reminder("Remind me to ring Gran at 6") == ["Ring Gran", "2026-12-30T18:00"])
        #expect(Self.reminder("Remind me to ring Gran at 10 tonight") == ["Ring Gran", "2026-12-30T22:00"])
        #expect(Self.reminder("Set a reminder to put the bins out on Friday") == ["Put the bins out", "2027-01-01"])
    }

    /// Anything not wholly understood goes on to the brain, and is never half read.
    @Test(arguments: ["Add dentist at 9", "Add dentist at 9 Elm Road on Friday", "Add dentist Friday at 9 and invite Gran", "Add dentist next Friday at 9",
                      "Add football every Friday at 5", "Add dentist on Saturday 1 January at 9", "Add it Friday at 9", "What did I add for Friday at 9?",
                      "Add fish pie on Friday", "Add milk to the shopping list", "Remind me to ring Gran when I get home", "Remind me to ring Gran", "Dentist Friday at 9",
                      "Put the bins out Friday at 7", "Cancel dentist Friday at 9", "Book dentist Friday at 9", "Add swimming to Ella's story Friday at 9",
                      "Add dentist Friday at 9 for an hour", "Add dentist Friday at 9 or 10", "Add dentist Friday evening", "", "yes"])
    func theseAreLeftToTheBrain(said: String) {
        #expect(Self.read(said) == nil, "\(said)")
    }

    /// Only what each action declares, so it is checked and said back like any other.
    @Test func itAsksForNothingAnActionDoesNotTake() throws {
        for said in ["Add swimming Tuesday 5pm for Ella", "Remind me to ring Gran tomorrow at 6"] {
            let action = try #require(Self.read(said))
            #expect(action.keepingDeclaredArguments.arguments == action.arguments)
            #expect(!action.fromOthers && !action.fromMail)
        }
    }

    // MARK: Putting it right

    static func corrected(_ said: String, _ action: ProposedAction = SpokenYesTests.dentist) -> [String]? {
        SaidToAdd.corrected(said, action, now: now, calendar: calendar).map { [$0.arguments["title"] ?? "", $0.arguments["start"] ?? $0.arguments["due"] ?? "", $0.arguments["end"] ?? ""] }
    }

    @Test func makeItTen() {
        for said in ["make it ten", "No, make it ten", "ten", "at 10", "make it 10am", "Actually, ten o'clock please"] {
            #expect(Self.corrected(said) == ["Dentist", "2027-01-01T10:00", "2027-01-01T11:00"], "\(said)")
        }
        #expect(Self.corrected("no, Thursday") == ["Dentist", "2026-12-31T09:00", "2026-12-31T10:00"])
        #expect(Self.corrected("move it to Saturday at half past two") == ["Dentist", "2027-01-02T14:30", "2027-01-02T15:30"])
        #expect(Self.corrected("make it 6 in the evening", SpokenYesTests.gran) == ["Ring Gran", "2026-12-31T18:00", ""])
        let day = ProposedAction(tool: "calendar.create", arguments: ["title": "Bin day", "start": "2027-01-01"])
        #expect(Self.corrected("Saturday", day) == ["Bin day", "2027-01-02", ""])
    }

    /// The new one is a change of its own, checked and asked about again.
    @Test func whatIsPutRightIsAnotherChange() {
        let changed = SaidToAdd.corrected("make it ten", SpokenYesTests.dentist, now: Self.now, calendar: Self.calendar)
        #expect(changed != nil && changed?.id != SpokenYesTests.dentist.id)
    }

    @Test(arguments: ["no", "yes", "make it ten minutes earlier", "make it two hours", "make it for Ella", "call it the hygienist", "ten people are coming", "is ten better?", ""])
    func anythingMoreIsLeftToTheBrain(said: String) {
        #expect(Self.corrected(said) == nil, "\(said)")
        #expect(SaidToAdd.corrected("make it ten", SpokenYesTests.later, now: Self.now, calendar: Self.calendar) == nil)
    }
}
