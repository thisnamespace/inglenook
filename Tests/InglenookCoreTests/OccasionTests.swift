import Foundation
import Testing
@testable import InglenookCore

/// Special days, said early enough to do something about, once, and never every day. Invented people.
@Suite("Occasions")
struct OccasionTests {
    static let calendar = DayDetailsTests.calendar
    static func date(_ m: Int, _ d: Int, _ h: Int = 0) -> Date { MailDatesTests.date(2027, m, d, h) }
    static func event(_ title: String, _ m: Int, _ d: Int, id: String? = nil, calendar: String = "Family", allDay: Bool = true) -> FamilyEvent {
        DayDetailsTests.event(id ?? title, title, date(m, d, allDay ? 0 : 14), hours: allDay ? 24 : 2, allDay: allDay, calendar: calendar)
    }

    @Test(arguments: [
        ("Gran's birthday", Occasion.Kind.birthday), ("Our anniversary", .anniversary), ("World Book Day", .dressUp), ("Non-uniform day", .dressUp),
        ("Dress-up day at ballet", .dressUp), ("Mother's Day", .giving), ("Father\u{2019}s Day", .giving), ("Robin's party", .giving)
    ])
    func whatKindOfDayItIs(title: String, kind: Occasion.Kind) {
        #expect(Occasions.kind(of: Self.event(title, 3, 4)) == kind)
    }

    @Test(arguments: ["Swimming", "Party wall survey", "Wedding venue visit", "Plan Ella's party", "Book club", "Dress fitting"])
    func anOrdinaryDayIsNotOne(title: String) {
        #expect(Occasions.kind(of: Self.event(title, 3, 4)) == nil)
    }

    @Test func aBirthdayFromContactsCountsWhateverItIsCalled() {
        #expect(Occasions.kind(of: Self.event("Gran", 3, 4, calendar: "Birthdays"), birthdayCalendarIDs: ["birthdays"]) == .birthday)
    }

    @Test func eachKindIsSaidEarlyEnoughToActOn() {
        let events = [Self.event("Gran's birthday", 3, 18), Self.event("World Book Day", 3, 14), Self.event("Robin's party", 3, 11, allDay: false)]
        func titles(_ d: Int) -> [String] { Occasions.toSort(events, now: Self.date(3, d, 7), calendar: Self.calendar).map(\.title) }
        #expect(titles(3).isEmpty)
        #expect(titles(4) == ["Robin's party", "World Book Day", "Gran's birthday"])
        // Not on the day itself, when it is too late to get anything.
        #expect(titles(18).isEmpty && titles(17) == ["Gran's birthday"])
    }

    @Test func itSaysWhenAndWhatToDo() throws {
        let gran = try #require(Occasions.toSort([Self.event("Gran's birthday", 3, 18)], now: Self.date(3, 4), calendar: Self.calendar).first)
        #expect(Occasions.line(gran, now: Self.date(3, 4), calendar: Self.calendar) == "Gran's birthday is in 2 weeks, on Thursday 18 March. Time for a card and a present.")
        #expect(Occasions.line(gran, now: Self.date(3, 17, 9), calendar: Self.calendar) == "Gran's birthday is tomorrow. Time for a card and a present.")
        let book = try #require(Occasions.toSort([Self.event("World Book Day", 3, 14)], now: Self.date(3, 4), calendar: Self.calendar).first)
        #expect(Occasions.line(book, now: Self.date(3, 4), calendar: Self.calendar) == "World Book Day is in 10 days, on Sunday 14 March. Time to sort an outfit.")
    }

    /// Once in the briefing, on its lead, and not the days either side.
    @Test func theMorningSaysItOnce() throws {
        let occasions = [Self.event("Gran's birthday", 3, 18)]
        func lines(_ d: Int, _ level: BriefingLevel) throws -> [String] {
            try #require(BriefingBuilder.build(for: Self.date(3, d), events: [], level: level, calendar: Self.calendar, occasions: occasions)).lines
        }
        let first = try lines(4, .details), counts = try lines(4, .summary)
        #expect(first == ["Nothing on.", "Gran's birthday is in 2 weeks, on Thursday 18 March. Time for a card and a present."])
        #expect(counts == ["Nothing on.", "1 occasion coming up to get ready for"])
        for day in [3, 5, 12, 17] {
            let other = try lines(day, .details)
            #expect(other == ["Nothing on."], "\(day)")
        }
    }

    @Test func sortedIsSortedForThisTimeAlone() throws {
        var days = DaysThatMatter.none
        let gran = try #require(Occasions.toSort([Self.event("Gran's birthday", 3, 18)], now: Self.date(3, 4), calendar: Self.calendar).first)
        days.sort(gran, now: Self.date(3, 4))
        #expect(Occasions.toSort([Self.event("Gran's birthday", 3, 18)], settled: Set(days.sorted.keys), now: Self.date(3, 5), calendar: Self.calendar).isEmpty)
        // Next year's is another day, and the old mark goes once its day has gone.
        let party = try #require(Occasions.toSort([Self.event("Robin's party", 4, 11)], now: Self.date(4, 5), calendar: Self.calendar).first)
        days.sort(party, now: Self.date(4, 5))
        #expect(days.sorted.keys.sorted() == [party.id])
        // What is kept says nothing.
        let kept = String(decoding: try JSONEncoder().encode(days), as: UTF8.self)
        #expect(!kept.contains("Robin") && !kept.contains("party"))
        #expect(try JSONDecoder().decode(DaysThatMatter.self, from: Data(kept.utf8)) == days)
    }

    /// A surprise that is Only me is on your own Home, and never in what others read.
    @Test func aPrivateOneIsYoursAlone() {
        var vault = Vault()
        vault.onlyMe = OnlyMe(calendars: ["private"])
        let read = [Self.event("Ella's surprise party", 3, 11, calendar: "Private")]
        #expect(Occasions.toSort(read, now: Self.date(3, 5), calendar: Self.calendar).count == 1)
        #expect(Occasions.outside(on: Self.date(3, 4), events: vault.eventsForOthers(read), level: .details, calendar: Self.calendar) == nil)
    }

    /// The gap this closed: the week that is held is too short for a gift idea's birthday from the calendar.
    @Test func aWeekIsTooShortForAPresent() {
        #expect(Occasions.readAhead >= GiftPrompts.birthdayLeadDays)
        #expect(Occasions.Kind.allCases.allSatisfy { $0.lead + 7 < Occasions.readAhead })
    }
}
