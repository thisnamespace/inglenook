import Foundation
@testable import InglenookCore
import Testing

/// A change's name and day, put right from the person's own words. Names and dates are invented.
@Suite("Said in their own words") struct SaidDetailsTests {
    static let calendar = SpokenYesTests.calendar
    /// Thursday 31 December 2026, 10:00.
    static let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 10))!

    static func check(_ tool: String, _ arguments: [String: String], _ said: String) -> SaidDetails.Checked {
        SaidDetails.check([ProposedAction(tool: tool, arguments: arguments)], against: said, now: now, calendar: calendar)
    }

    @Test func aNameAndADayLeftOutAreFilledIn() {
        let empty = Self.check("reminders.create", [:], "Add a reminder to buy stamps on Saturday")
        #expect(empty.actions.first?.arguments == ["title": "Buy stamps", "due": "2027-01-02"] && empty.refused.isEmpty)
        let untitled = Self.check("reminders.create", ["title": "Untitled"], "Can you add a reminder to buy stamps on Saturday?")
        #expect(untitled.actions.first?.arguments["title"] == "Buy stamps")
        let dentist = Self.check("calendar.create", ["title": "Dentist"], "Add an appointment for the dentist on Monday at 9")
        #expect(dentist.actions.first?.arguments["start"] == "2027-01-04T09:00")
    }

    @Test func aWrongDayIsMovedToTheOneSaid() {
        let stamps = Self.check("reminders.create", ["title": "Buy stamps", "due": "2027-01-04"], "Add a reminder to buy stamps on Saturday")
        #expect(stamps.actions.first?.arguments["due"] == "2027-01-02")
        #expect(stamps.note == "That's for Saturday 2 January, the day you said.")
        // The same time of day, and as long.
        let swim = Self.check("calendar.create", ["title": "Swim", "start": "2027-01-04T17:00", "end": "2027-01-04T18:30"], "Add swim tomorrow at 5 till half six, please")
        #expect(swim.actions.first?.arguments["start"] == "2027-01-04T17:00", "\u{201C}till\u{201D} leaves it alone")
        let vet = Self.check("calendar.create", ["title": "Vet", "start": "2027-01-04T17:00", "end": "2027-01-04T18:30"], "Vet tomorrow at 5, for an hour and a half")
        #expect(vet.actions.first?.arguments["start"] == "2027-01-01T17:00" && vet.actions.first?.arguments["end"] == "2027-01-01T18:30")
        // The right day is left as it is, with nothing said.
        let right = Self.check("reminders.create", ["title": "Buy stamps", "due": "2027-01-02"], "Add a reminder to buy stamps on Saturday")
        #expect(right.actions.first?.arguments["due"] == "2027-01-02" && right.note == nil)
    }

    @Test func aTimeNobodySaidIsLeftOffAReminder() {
        let stamps = Self.check("reminders.create", ["title": "Buy stamps", "due": "2027-01-02T09:00:00"], "Add a reminder to buy stamps on Saturday")
        #expect(stamps.actions.first?.arguments["due"] == "2027-01-02")
        let gran = Self.check("reminders.create", ["title": "Ring Gran", "due": "2027-01-02T18:00:00"], "Remind me to ring Gran on Saturday at 6")
        #expect(gran.actions.first?.arguments["due"] == "2027-01-02T18:00:00")
    }

    /// Which day isn't plain, so it asks and offers nothing.
    @Test func aDayThatIsNotPlainIsAskedAbout() {
        for (due, said) in [("2027-01-05", "Remind me to ring Gran next Friday"), ("2027-01-20", "Remind me to ring Gran next week"), ("2027-01-02", "Remind me to ring Gran on Saturday 1 January")] {
            let checked = Self.check("reminders.create", ["title": "Ring Gran", "due": due], said)
            #expect(checked.actions.isEmpty && checked.refused == [SaidDetails.whichDay], "\(said)")
        }
        // Either Friday is a "next Friday".
        for due in ["2027-01-01", "2027-01-08"] {
            #expect(Self.check("reminders.create", ["title": "Ring Gran", "due": due], "Remind me to ring Gran next Friday").actions.count == 1, "\(due)")
        }
        // Said on a Thursday, "Thursday" may be today or a week today.
        for start in ["2026-12-31T19:00", "2027-01-07T09:00"] {
            #expect(Self.check("calendar.create", ["title": "Choir", "start": start], "Choir on Thursday").actions.first?.arguments["start"] == start)
        }
    }

    /// Words with more to work out than one day are the brain's, as they were.
    @Test(arguments: ["Remind me the day before Friday's trip to pack", "Remind me every Tuesday to put the bins out", "Add dentist on Friday and swimming on Saturday", "Remind me to ring Gran",
                      "Remind me in two weeks to ring Gran", "Remind me to ring Gran about Saturday's trip"])
    func anythingToWorkOutIsLeftAlone(said: String) {
        let checked = Self.check("reminders.create", ["title": "Ring Gran", "due": "2027-01-05"], said)
        #expect(checked.actions.first?.arguments["due"] == "2027-01-05" && checked.refused.isEmpty && checked.note == nil, "\(said)")
    }

    @Test func aChangeToAnEventGoesToTheDayAfterTo() {
        let move = ["eventID": "E1", "start": "2027-01-05T09:00", "end": "2027-01-05T10:00"]
        let monday = Self.check("calendar.update", move, "Move Friday's dentist to Monday").actions.first
        #expect(monday?.arguments["start"] == "2027-01-04T09:00" && monday?.arguments["end"] == "2027-01-04T10:00" && monday?.arguments["eventID"] == "E1")
        #expect(Self.check("calendar.update", move, "Move the dentist on Friday to 3pm").actions.first?.arguments == move)
        let renamed = ["eventID": "E1", "title": "Hygienist"]
        #expect(Self.check("calendar.update", renamed, "Change the dentist to Hygienist on Friday").actions.first?.arguments == renamed)
    }

    @Test func twoChangesAreLeftToSayTheirOwnDays() {
        let two = [ProposedAction(tool: "reminders.create", arguments: ["title": "Buy stamps", "due": "2027-01-04"]), ProposedAction(tool: "reminders.create", arguments: ["title": ""])]
        let checked = SaidDetails.check(two, against: "Add a reminder to buy stamps on Saturday", now: Self.now, calendar: Self.calendar)
        #expect(checked.actions.count == 2 && checked.actions[0] == two[0] && checked.actions[1].arguments["title"] == nil)
    }

    /// A mark that the words were someone else's stays on, so it still waits for the tap (rule 4).
    @Test func puttingItRightKeepsWhoseWordsTheyWere() {
        var action = ProposedAction(tool: "reminders.create", arguments: ["due": "2027-01-04"])
        action.fromOthers = true
        action.fromMail = true
        let right = SaidDetails.check([action], against: "Add a reminder to buy stamps on Saturday", now: Self.now, calendar: Self.calendar).actions.first
        #expect(right?.fromOthers == true && right?.fromMail == true && right?.id == action.id)
    }

    // MARK: Bound to fail

    @Test func aChangeThatCannotWorkSaysWhy() {
        func why(_ tool: String, _ arguments: [String: String]) -> String? { ActionValidator.unusable(ProposedAction(tool: tool, arguments: arguments)) }
        #expect(why("reminders.create", [:])?.contains("no name") == true)
        #expect(why("reminders.create", ["title": "  "])?.contains("no name") == true)
        #expect(why("reminders.create", ["title": "Buy stamps", "due": "?"])?.contains("couldn't be read") == true)
        #expect(why("calendar.create", ["title": "Dentist"])?.contains("no day") == true)
        #expect(why("calendar.create", ["title": "Dentist", "start": "Friday"])?.contains("couldn't be read") == true)
        #expect(why("calendar.update", ["eventID": "E1"]) != nil && why("calendar.update", ["title": "Vet"]) != nil && why("reminders.update", ["reminderID": "R1"]) != nil)
        #expect(why(MemoryItem.saveTool, ["text": " "]) != nil)
        #expect(why("reminders.create", ["title": "Buy stamps"]) == nil && why("reminders.create", ["title": "Buy stamps", "due": "2027-01-02"]) == nil)
        #expect(why("calendar.create", ["title": "Dentist", "start": "2027-01-04T09:00"]) == nil && why("calendar.update", ["eventID": "E1", "start": "2027-01-04T09:00"]) == nil)
    }

    /// "Add this to the calendar", as a phrase from Siri comes, is read as what follows it.
    @Test func whatSiriHandsOverIsReadAsTheEvent() {
        let read = SaidToAdd.read("Add this to the calendar: dentist Monday at 9", people: [], now: Self.now, calendar: Self.calendar)
        #expect(read?.arguments == ["title": "Dentist", "start": "2027-01-04T09:00", "end": "2027-01-04T10:00"])
    }
}
