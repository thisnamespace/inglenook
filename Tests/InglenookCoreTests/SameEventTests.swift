import Foundation
import Testing
@testable import InglenookCore

/// The same event in several calendars, shown once, over invented calendars and names.
@Suite("Same event in several calendars")
struct SameEventTests {
    static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    static func at(_ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        utc.date(from: DateComponents(year: 2027, month: month, day: day, hour: hour, minute: minute))!
    }

    /// An all-day event, ending at midnight after its day as EventKit's do, or a second before it.
    static func holiday(_ title: String, _ month: Int, _ day: Int, in calendar: String, endsJustBefore: Bool = false) -> FamilyEvent {
        let start = at(month, day)
        let end = start.addingTimeInterval(endsJustBefore ? 86_399 : 86_400)
        return FamilyEvent(id: "\(calendar)-\(title)-\(day)", title: title, start: start, end: end, isAllDay: true,
                           calendarID: calendar, calendarTitle: calendar.capitalized, fromOthers: true,
                           calendarMayChange: false)
    }

    static func timed(_ id: String, _ title: String, _ start: Date, minutes: Double = 60, in calendar: String,
                      person: String? = nil, mayChange: Bool = true) -> FamilyEvent {
        FamilyEvent(id: id, title: title, start: start, end: start.addingTimeInterval(minutes * 60), calendarID: calendar,
                    calendarTitle: calendar.capitalized, person: person, calendarMayChange: mayChange)
    }

    static let holidayCalendars = ["ukholidays", "bankholidays", "holidaysuk", "publicholidays"].map {
        TidyCalendar(id: $0, title: $0.capitalized, accountID: "subscribed", allowsChanges: false, isSubscribed: true)
    }

    /// The same three holidays in four subscribed calendars, written a little differently in each.
    static var fourCalendars: [FamilyEvent] {
        let titles = ["Christmas Day", "christmas day.", "  Christmas  Day ", "Christmas Day!"]
        return holidayCalendars.enumerated().flatMap { index, calendar in
            [holiday(titles[index], 12, 25, in: calendar.id, endsJustBefore: index == 1),
             holiday("Boxing Day", 12, 26, in: calendar.id),
             holiday("New Year's Day", 1, 1, in: calendar.id)]
        }
    }

    @Test func fourHolidayCalendarsShowEachHolidayOnce() {
        let shown = SameEvent.merge(Self.fourCalendars, calendar: Self.utc)
        #expect(shown.count == 3)
        let christmas = try! #require(shown.first { SameEvent.tidied($0.title) == "christmas day" })
        #expect(christmas.inCalendars.count == 4)
        #expect(christmas.calendarTitles.count == 4)
        #expect(christmas.hasCopies)
        // None of the copies may be changed, so a change or delete has nothing to offer.
        #expect(christmas.changeableCopies.isEmpty)
    }

    @Test func aHolidayOnlyOneCalendarHasStillShows() {
        let events = Self.fourCalendars + [Self.holiday("St Andrew's Day", 11, 30, in: "publicholidays")]
        let shown = SameEvent.merge(events, calendar: Self.utc)
        #expect(shown.count == 4)
        let andrew = try! #require(shown.first { $0.title == "St Andrew's Day" })
        #expect(!andrew.hasCopies)
        #expect(andrew.calendarID == "publicholidays")
    }

    @Test func theSameTitleAtDifferentTimesStaysTwoEvents() {
        let events = [
            Self.timed("a", "Swimming", Self.at(3, 13, 9), in: "family", person: "Ella"),
            Self.timed("b", "Swimming", Self.at(3, 13, 16), in: "work", person: "Ella"),
            // Same start, a different end: not the same event either.
            Self.timed("c", "Swimming", Self.at(3, 13, 9), minutes: 90, in: "club", person: "Ella")
        ]
        let shown = SameEvent.merge(events, calendar: Self.utc)
        #expect(shown.count == 3)
        #expect(shown.allSatisfy { !$0.hasCopies })
    }

    @Test func copiesForTwoPeopleBecomeOneEventForBoth() {
        let events = [
            Self.timed("sam-1", "Dentist", Self.at(3, 15, 10), in: "sam", person: "Sam"),
            Self.timed("ella-1", "dentist ", Self.at(3, 15, 10), in: "ella", person: "Ella")
        ]
        let shown = SameEvent.merge(events, calendar: Self.utc)
        #expect(shown.count == 1)
        let one = shown[0]
        #expect(Set(one.people) == ["Sam", "Ella"])
        #expect(one.isFor("Sam") && one.isFor("Ella"))
        #expect(Set(one.changeableCopies.map(\.id)) == ["sam-1", "ella-1"])
        #expect(EventRowStyle.names(for: one) == "Ella and Sam" || EventRowStyle.names(for: one) == "Sam and Ella")
        #expect(one.contextItem(calendar: Self.utc).detail?.contains("for ") == true)
        // The Board's strip for each of them has it.
        #expect(WidgetPeople.events(shown, for: "Sam").count == 1)
        #expect(WidgetPeople.events(shown, for: "Ella").count == 1)
    }

    @Test func allDayEventsMatchByDate() {
        let events = [
            Self.holiday("Inset day", 4, 6, in: "school"),
            Self.holiday("INSET DAY", 4, 6, in: "family", endsJustBefore: true),
            Self.holiday("Inset day", 4, 7, in: "work")
        ]
        let shown = SameEvent.merge(events, calendar: Self.utc)
        #expect(shown.count == 2)
        #expect(shown.contains { $0.inCalendars.count == 2 })
    }

    @Test func theLeadCopyIsOneInglenookCanChange() {
        var subscribed = Self.timed("sub", "Parents' evening", Self.at(3, 18, 18), in: "school", mayChange: false)
        subscribed.fromOthers = true
        let own = Self.timed("own", "Parents evening", Self.at(3, 18, 18), in: "family")
        let shown = SameEvent.merge([subscribed, own], calendar: Self.utc)
        #expect(shown.count == 1)
        #expect(shown[0].id == "own")
        #expect(shown[0].calendarMayChange)
        #expect(shown[0].changeableCopies.map(\.id) == ["own"])
        #expect(shown[0].fixedCopies.map(\.id) == ["sub"])
        // Someone else's words on one copy count for the event (rule 4).
        #expect(shown[0].fromOthers)
    }

    @Test func mergingTwiceChangesNothing() {
        let once = SameEvent.merge(Self.fourCalendars, calendar: Self.utc)
        let twice = SameEvent.merge(once, calendar: Self.utc)
        #expect(once == twice)
    }

    // MARK: Clashes

    @Test func anEventNeverClashesWithItsOwnCopy() {
        let events = [
            Self.timed("a", "Piano", Self.at(3, 16, 17), in: "ella", person: "Ella"),
            Self.timed("b", "Piano.", Self.at(3, 16, 17), in: "family", person: "Ella")
        ]
        // Even before they are shown as one.
        #expect(ClashDetector.clashes(in: events).isEmpty)
        #expect(ClashDetector.clashes(in: SameEvent.merge(events, calendar: Self.utc)).isEmpty)
    }

    @Test func anEventForTwoPeopleClashesForEach() {
        let events = SameEvent.merge([
            Self.timed("sam-1", "Dentist", Self.at(3, 15, 10), in: "sam", person: "Sam"),
            Self.timed("ella-1", "Dentist", Self.at(3, 15, 10), in: "ella", person: "Ella"),
            Self.timed("ella-2", "Ballet", Self.at(3, 15, 10, 30), in: "ella", person: "Ella")
        ], calendar: Self.utc)
        let clashes = ClashDetector.clashes(in: events)
        #expect(clashes.map(\.person) == ["Ella"])
    }

    // MARK: Holiday calendars

    @Test func overlappingHolidayCalendarsKeepOne() {
        var events = Self.fourCalendars
        // The most events, so it is the one kept.
        events.append(Self.holiday("Easter Monday", 3, 29, in: "publicholidays"))
        let choice = HolidayCalendars.choose(Self.holidayCalendars, events: events, calendar: Self.utc)
        #expect(Set(choice.keys) == ["ukholidays", "bankholidays", "holidaysuk"])
        #expect(Set(choice.values) == ["publicholidays"])
    }

    @Test func calendarsThatDontOverlapAreLeftAlone() {
        let calendars = [
            TidyCalendar(id: "holidays", title: "Holidays", allowsChanges: false, isSubscribed: true),
            TidyCalendar(id: "terms", title: "School terms", allowsChanges: false, isSubscribed: true),
            TidyCalendar(id: "family", title: "Family")
        ]
        let events = [
            Self.holiday("Christmas Day", 12, 25, in: "holidays"),
            Self.holiday("Boxing Day", 12, 26, in: "holidays"),
            Self.holiday("Term starts", 1, 5, in: "terms"),
            Self.holiday("Half term", 2, 15, in: "terms"),
            Self.holiday("Christmas Day", 12, 25, in: "family"),
            Self.holiday("Boxing Day", 12, 26, in: "family")
        ]
        #expect(HolidayCalendars.choose(calendars, events: events, calendar: Self.utc).isEmpty)
    }

    @Test func aHiddenCalendarNeverHidesAnEventTheKeptOneLacks() {
        let hidden = ["ukholidays": "publicholidays", "bankholidays": "publicholidays"]
        let events = Self.fourCalendars + [
            Self.holiday("St Andrew's Day", 11, 30, in: "ukholidays"),
            // Much the same title on the same day: covered by the kept calendar's.
            Self.holiday("Christmas", 12, 25, in: "bankholidays"),
            // The same title on another day: not covered.
            Self.holiday("Christmas", 12, 24, in: "bankholidays")
        ]
        let shown = SameEvent.merge(events, hidden: hidden, calendar: Self.utc)
        #expect(shown.contains { $0.title == "St Andrew's Day" })
        #expect(shown.contains { $0.title == "Christmas" && $0.start == Self.at(12, 24) })
        #expect(!shown.contains { $0.title == "Christmas" && $0.start == Self.at(12, 25) })
        let christmas = try! #require(shown.first { SameEvent.tidied($0.title) == "christmas day" })
        // The hidden calendars' copies are gone; the other two not hidden remain.
        #expect(Set(christmas.inCalendars.map(\.calendarID)) == ["holidaysuk", "publicholidays"])
        #expect(shown.count == 5)
    }

    @Test func aHiddenCalendarWhoseKeptOneIsMissingShowsEverything() {
        let hidden = ["ukholidays": "gone"]
        let events = [Self.holiday("Boxing Day", 12, 26, in: "ukholidays")]
        #expect(SameEvent.merge(events, hidden: hidden, calendar: Self.utc).count == 1)
    }

    @Test func theChoiceIsToldOnceAndCanBeUndone() {
        var choice = HiddenCalendars.none
        let first = choice.adopt(["b": "a", "c": "a"])
        #expect(first)
        #expect(choice.toTell == ["b", "c"])
        // The same choice again adds nothing and tells nothing new.
        let again = choice.adopt(["b": "a", "c": "a"])
        #expect(!again)
        choice.undoNote()
        #expect(choice.hidden.isEmpty)
        #expect(choice.toTell.isEmpty)
        // Shown again stays shown.
        let afterUndo = choice.adopt(["b": "a"])
        #expect(!afterUndo)
        // A kept calendar is never hidden in its turn.
        var other = HiddenCalendars.none
        other.adopt(["b": "a"])
        other.adopt(["a": "c"])
        #expect(other.hidden == ["b": "a"])
        other.told()
        #expect(other.toTell.isEmpty)
        other.keepOnly(["a"])
        #expect(other.hidden.isEmpty)
    }

    @Test func theVaultKeepsTheChoice() throws {
        var vault = Vault.fresh
        vault.hiddenCalendars.adopt(["b": "a"])
        let data = try JSONEncoder().encode(vault)
        let back = try JSONDecoder().decode(Vault.self, from: data)
        #expect(back.hiddenCalendars.hidden == ["b": "a"])
    }

    // MARK: The line on the event's own screen

    @Test func copiesInOneCalendarSayTwiceAndPointToTidy() throws {
        let start = Self.at(3, 4, 16)
        let merged = SameEvent.merge([Self.timed("a", "Piano lesson", start, in: "family"),
                                      Self.timed("b", "Piano lesson", start, in: "family")])
        let event = try #require(merged.first)
        #expect(merged.count == 1)
        let line = try #require(event.copiesLine)
        #expect(line.hasPrefix("The same event is in Family twice, so Inglenook shows it once."))
        #expect(line.contains("use Tidy"))
        #expect(!line.contains("2 calendars"))
    }

    @Test func copiesInTwoCalendarsCountTheCalendars() throws {
        let start = Self.at(3, 4, 16)
        let merged = SameEvent.merge([Self.timed("a", "Piano lesson", start, in: "family"),
                                      Self.timed("b", "Piano lesson", start, in: "ella"),
                                      Self.timed("c", "Piano lesson", start, in: "ella")])
        let line = try #require(merged.first?.copiesLine)
        #expect(line.hasPrefix("The same event is in 2 calendars, so Inglenook shows it once."))
        #expect(line.contains("Ella has it more than once."))
        #expect(line.contains("use Tidy"))
    }

    @Test func oneCopyHasNoLine() {
        #expect(Self.timed("a", "Piano lesson", Self.at(3, 4, 16), in: "family").copiesLine == nil)
    }
}
