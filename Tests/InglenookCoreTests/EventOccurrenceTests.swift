import Foundation
import Testing
@testable import InglenookCore

/// A calendar that behaves as EventKit does for a weekly series: the look-up by identifier gives
/// the first day, a change to one day detaches it (its occurrence date stays the planned day), and
/// deleting one day adds an exception. Invented events only (rule 7).
final class FakeOccurrenceCalendar: OccurrenceStore {
    struct Series {
        var identifier: String
        var calendarID: String
        var title: String
        var first: Date
        var length: TimeInterval
        var isAllDay: Bool
        var weeks: Int
        var deleted: Set<Date> = []
        var detached: [Date: (start: Date, end: Date, title: String)] = [:]
    }

    var series: [String: Series] = [:]
    var singles: [String: OccurrenceFacts] = [:]
    let calendar: Calendar
    private var made = 0

    init(calendar: Calendar) { self.calendar = calendar }

    func addSeries(_ identifier: String, calendarID: String, title: String, first: Date, hours: Double = 1,
                   isAllDay: Bool = false, weeks: Int = 104) {
        series[identifier] = Series(identifier: identifier, calendarID: calendarID, title: title, first: first,
                                    length: isAllDay ? 86_400 : hours * 3600, isAllDay: isAllDay, weeks: weeks)
    }

    private func all(of s: Series) -> [OccurrenceFacts] {
        (0..<s.weeks).compactMap { week in
            guard let day = calendar.date(byAdding: .weekOfYear, value: week, to: s.first),
                  !s.deleted.contains(day) else { return nil }
            let moved = s.detached[day]
            return OccurrenceFacts(identifier: s.identifier, occurrenceDate: day,
                                   start: moved?.start ?? day, end: moved?.end ?? day.addingTimeInterval(s.length),
                                   isAllDay: s.isAllDay, repeats: true, calendarID: s.calendarID,
                                   title: moved?.title ?? s.title)
        }
    }

    /// Every event in every calendar, for proving what a change left alone.
    func everything() -> [OccurrenceFacts] {
        (series.values.flatMap(all(of:)) + singles.values)
            .sorted { ($0.calendarID, $0.identifier, $0.occurrenceDate) < ($1.calendarID, $1.identifier, $1.occurrenceDate) }
    }

    // MARK: OccurrenceStore

    func firstOccurrence(withIdentifier identifier: String) -> OccurrenceFacts? {
        if let single = singles[identifier] { return single }
        // As EventKit: the series' first day, whichever day was asked about.
        return series[identifier].flatMap { all(of: $0).first }
    }

    func occurrences(from start: Date, to end: Date, calendarID: String?) -> [OccurrenceFacts] {
        everything().filter { ($0.calendarID == calendarID || calendarID == nil) && $0.start < end && $0.end > start }
    }

    func facts(of item: OccurrenceFacts) -> OccurrenceFacts { item }

    // MARK: Changes, this occurrence only (EKSpan.thisEvent)

    func save(_ item: OccurrenceFacts, start: Date, end: Date, title: String) {
        if var s = series[item.identifier] {
            s.detached[item.occurrenceDate] = (start, end, title)
            series[item.identifier] = s
        } else {
            singles[item.identifier]?.start = start
            singles[item.identifier]?.end = end
            singles[item.identifier]?.title = title
        }
    }

    func remove(_ item: OccurrenceFacts) {
        if var s = series[item.identifier] {
            s.deleted.insert(item.occurrenceDate)
            s.detached[item.occurrenceDate] = nil
            series[item.identifier] = s
        } else {
            singles[item.identifier] = nil
        }
    }

    /// Undo of a delete: the day comes back as a one-off with no repeat rule.
    @discardableResult
    func addOneOff(copy: OccurrenceFacts) -> OccurrenceFacts {
        made += 1
        let one = OccurrenceFacts(identifier: "restored-\(made)", occurrenceDate: copy.start, start: copy.start,
                                  end: copy.end, isAllDay: copy.isAllDay, repeats: false,
                                  calendarID: copy.calendarID, title: copy.title)
        singles[one.identifier] = one
        return one
    }
}

@Suite("One occurrence of a repeating event")
struct EventOccurrenceTests {
    static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    static func at(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        utc.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    /// Swimming, every Thursday at 16:00 since 3 September 2026: months before the day changed.
    static let firstSwim = at(2026, 9, 3, 16)
    static let thisWeek = at(2027, 1, 14, 16)

    static func swimming(in calendars: [String] = ["family"], allDay: Bool = false) -> FakeOccurrenceCalendar {
        let fake = FakeOccurrenceCalendar(calendar: utc)
        for (index, calendarID) in calendars.enumerated() {
            fake.addSeries(index == 0 ? "swim" : "swim-\(calendarID)", calendarID: calendarID, title: "Swimming",
                           first: allDay ? at(2026, 9, 3) : firstSwim, isAllDay: allDay)
        }
        return fake
    }

    static func ref(_ identifier: String, _ occurrence: Date, allDay: Bool = false) -> EventOccurrenceRef {
        // Through the token, as it travels in the app.
        EventOccurrenceRef(token: EventOccurrenceRef(identifier: identifier, occurrence: occurrence, isAllDay: allDay,
                                                     calendar: utc).token)
    }

    static func resolve(_ ref: EventOccurrenceRef, in fake: FakeOccurrenceCalendar) throws -> OccurrenceFacts {
        try OccurrenceResolver.resolve(ref, in: fake, calendar: utc).get()
    }

    /// Everything except one day of one event, to prove a change touched nothing else.
    static func others(_ fake: FakeOccurrenceCalendar, except identifier: String, _ day: Date) -> [OccurrenceFacts] {
        fake.everything().filter { !($0.identifier == identifier && $0.occurrenceDate == day) }
    }

    // MARK: The reference

    @Test func aReferenceCarriesTheDayThroughItsToken() {
        let timed = EventOccurrenceRef(identifier: "ABC:123", occurrence: Self.thisWeek, isAllDay: false, calendar: Self.utc)
        #expect(timed.token == "ABC:123#2027-01-14T16:00:00Z")
        #expect(EventOccurrenceRef(token: timed.token) == timed)

        let allDay = EventOccurrenceRef(identifier: "ABC:123", occurrence: Self.at(2027, 1, 14), isAllDay: true, calendar: Self.utc)
        #expect(allDay.token == "ABC:123#2027-01-14")
        #expect(EventOccurrenceRef(token: allDay.token) == allDay)
    }

    @Test func anIdSavedBeforeTheDayWasAddedReadsAsAnIdWithNoDay() {
        #expect(EventOccurrenceRef(token: "ABC:123").day == nil)
        #expect(EventOccurrenceRef(token: "ABC:123").identifier == "ABC:123")
        // A '#' that isn't followed by a date is part of the identifier.
        #expect(EventOccurrenceRef(token: "server#item").identifier == "server#item")
        #expect(EventOccurrenceRef(token: "server#item").day == nil)
        #expect(EventOccurrenceRef(token: "ABC#2027-13-40").day == nil)
        #expect(EventOccurrenceRef(token: "ABC#2027-01-14T16:00").day == nil)
    }

    @Test func aFamilyEventsIdIsItsReference() {
        let ref = EventOccurrenceRef(identifier: "swim", occurrence: Self.thisWeek, isAllDay: false, calendar: Self.utc)
        let event = FamilyEvent(id: ref.token, title: "Swimming", start: Self.thisWeek,
                                end: Self.thisWeek.addingTimeInterval(3600), calendarID: "family")
        #expect(event.occurrence == ref)
        #expect(event.contextItem(calendar: Self.utc).id == "swim#2027-01-14T16:00:00Z")
    }

    // MARK: Finding the day, never the first one

    @Test func findsThisWeeksDayAndNotTheFirstOneInTheSeries() throws {
        let fake = Self.swimming()
        // The look-up by identifier alone gives September, which is the bug this guards against.
        #expect(fake.firstOccurrence(withIdentifier: "swim")?.occurrenceDate == Self.firstSwim)
        let found = try Self.resolve(Self.ref("swim", Self.thisWeek), in: fake)
        #expect(found.occurrenceDate == Self.thisWeek)
        #expect(found.start == Self.thisWeek)
    }

    @Test func changingOneDaysTimeLeavesEveryOtherDayAlone() throws {
        let fake = Self.swimming()
        let before = Self.others(fake, except: "swim", Self.thisWeek)
        let found = try Self.resolve(Self.ref("swim", Self.thisWeek), in: fake)
        let times = OccurrenceChange.times(start: found.start, end: found.end, isAllDay: false,
                                           newStart: Self.at(2027, 1, 14, 17), newEnd: nil)
        fake.save(found, start: times.start, end: times.end, title: found.title)

        let after = try Self.resolve(Self.ref("swim", Self.thisWeek), in: fake)
        #expect(after.start == Self.at(2027, 1, 14, 17))
        #expect(after.end == Self.at(2027, 1, 14, 18))
        #expect(Self.others(fake, except: "swim", Self.thisWeek) == before)
        #expect(fake.firstOccurrence(withIdentifier: "swim")?.start == Self.firstSwim)
    }

    @Test func movingOneDayToAnotherDayKeepsItFindableAndTheRestUntouched() throws {
        let fake = Self.swimming()
        let before = Self.others(fake, except: "swim", Self.thisWeek)
        let found = try Self.resolve(Self.ref("swim", Self.thisWeek), in: fake)
        let times = OccurrenceChange.times(start: found.start, end: found.end, isAllDay: false,
                                           newStart: Self.at(2027, 1, 16, 10), newEnd: nil)
        fake.save(found, start: times.start, end: times.end, title: found.title)
        #expect(Self.others(fake, except: "swim", Self.thisWeek) == before)

        // The reference still names the planned day, and finds the day where it went.
        let moved = try Self.resolve(Self.ref("swim", Self.thisWeek), in: fake)
        #expect(moved.start == Self.at(2027, 1, 16, 10))
        #expect(moved.occurrenceDate == Self.thisWeek)
        // Saturday's other events: there are none of Swimming's, so nothing else is found there.
        #expect(fake.occurrences(from: Self.at(2027, 1, 16), to: Self.at(2027, 1, 17), calendarID: "family").count == 1)
    }

    @Test func aDayMovedWeeksAwayIsFoundByTheWiderSearch() throws {
        let fake = Self.swimming()
        let found = try Self.resolve(Self.ref("swim", Self.thisWeek), in: fake)
        fake.save(found, start: Self.at(2027, 3, 1, 9), end: Self.at(2027, 3, 1, 10), title: "Swimming")
        let moved = try Self.resolve(Self.ref("swim", Self.thisWeek), in: fake)
        #expect(moved.start == Self.at(2027, 3, 1, 9))
        #expect(moved.occurrenceDate == Self.thisWeek)
    }

    @Test func aDayAlreadyMovedCanBeChangedAgainAndOnlyItChanges() throws {
        let fake = Self.swimming()
        let first = try Self.resolve(Self.ref("swim", Self.thisWeek), in: fake)
        fake.save(first, start: Self.at(2027, 1, 14, 18), end: Self.at(2027, 1, 14, 19), title: "Swimming")
        let before = Self.others(fake, except: "swim", Self.thisWeek)

        // Read again as Today would: the id is built from the detached day's occurrence date.
        let shown = try #require(fake.occurrences(from: Self.at(2027, 1, 14), to: Self.at(2027, 1, 15), calendarID: nil).first)
        let again = try Self.resolve(Self.ref(shown.identifier, shown.occurrenceDate), in: fake)
        #expect(again.start == Self.at(2027, 1, 14, 18))
        fake.save(again, start: Self.at(2027, 1, 14, 19), end: Self.at(2027, 1, 14, 20), title: "Swimming gala")

        let after = try Self.resolve(Self.ref("swim", Self.thisWeek), in: fake)
        #expect(after.title == "Swimming gala")
        #expect(after.start == Self.at(2027, 1, 14, 19))
        #expect(Self.others(fake, except: "swim", Self.thisWeek) == before)
    }

    @Test func deletingOneDayAndUndoingItBringsBackThatDayAlone() throws {
        let fake = Self.swimming()
        let before = Self.others(fake, except: "swim", Self.thisWeek)
        let found = try Self.resolve(Self.ref("swim", Self.thisWeek), in: fake)
        let copy = found
        fake.remove(found)

        #expect(Self.others(fake, except: "swim", Self.thisWeek) == before)
        #expect(fake.occurrences(from: Self.at(2027, 1, 14), to: Self.at(2027, 1, 15), calendarID: nil).isEmpty)

        // The same reference is refused now, and never taken as September's swim.
        let again = OccurrenceResolver.resolve(Self.ref("swim", Self.thisWeek), in: fake, calendar: Self.utc)
        #expect(throws: OccurrenceRefusal.self) { try again.get() }
        if case .failure(let refusal) = again {
            #expect(refusal.reason == .gone)
            #expect(refusal.message == "This occurrence of Swimming on Thursday 14 January at 16:00 is no longer in the calendar, so nothing was changed.")
        }

        // Undo: that day back as a one-off. No second series, and every other day as it was.
        let seriesBefore = fake.series.count
        let restored = fake.addOneOff(copy: copy)
        #expect(fake.series.count == seriesBefore)
        #expect(restored.repeats == false)
        let thursday = fake.occurrences(from: Self.at(2027, 1, 14), to: Self.at(2027, 1, 15), calendarID: "family")
        #expect(thursday.count == 1)
        #expect(thursday.first?.start == Self.thisWeek)
        #expect(thursday.first?.end == Self.at(2027, 1, 14, 17))
        let otherDays = fake.everything().filter { $0.identifier == "swim" }
        #expect(otherDays == before.filter { $0.identifier == "swim" })
    }

    @Test func undoOfAMovedDayBringsBackItsMovedTime() throws {
        let fake = Self.swimming()
        let found = try Self.resolve(Self.ref("swim", Self.thisWeek), in: fake)
        fake.save(found, start: Self.at(2027, 1, 15, 9), end: Self.at(2027, 1, 15, 10), title: "Swimming")
        let before = Self.others(fake, except: "swim", Self.thisWeek)
        let moved = try Self.resolve(Self.ref("swim", Self.thisWeek), in: fake)
        fake.remove(moved)
        let restored = fake.addOneOff(copy: moved)
        #expect(restored.start == Self.at(2027, 1, 15, 9))
        #expect(Self.others(fake, except: "swim", Self.thisWeek).filter { $0.identifier != restored.identifier } == before)
    }

    // MARK: All-day

    @Test func allDayWeeklyEventsChangeAndDeleteOneDay() throws {
        let fake = Self.swimming(allDay: true)
        let day = Self.at(2027, 1, 14)
        let ref = Self.ref("swim", day, allDay: true)
        #expect(ref.token == "swim#2027-01-14")
        let before = Self.others(fake, except: "swim", day)

        let found = try Self.resolve(ref, in: fake)
        #expect(found.occurrenceDate == day)
        let times = OccurrenceChange.times(start: found.start, end: found.end, isAllDay: true,
                                           newStart: Self.at(2027, 1, 15), newEnd: nil)
        #expect(times.end == Self.at(2027, 1, 16))
        fake.save(found, start: times.start, end: times.end, title: "Sports day")
        #expect(Self.others(fake, except: "swim", day) == before)

        let moved = try Self.resolve(ref, in: fake)
        #expect(moved.title == "Sports day")
        fake.remove(moved)
        #expect(Self.others(fake, except: "swim", day) == before)
        #expect(throws: OccurrenceRefusal.self) { try Self.resolve(ref, in: fake) }
    }

    @Test func anAllDayDayIsMatchedInTheDevicesTimeZone() throws {
        var london = Calendar(identifier: .gregorian)
        london.timeZone = TimeZone(identifier: "Europe/London")!
        // Midnight in London in summer is 23:00 the evening before in UTC.
        let midnight = london.date(from: DateComponents(year: 2027, month: 6, day: 10))!
        let ref = EventOccurrenceRef(identifier: "fair", occurrence: midnight, isAllDay: true, calendar: london)
        #expect(ref.token == "fair#2027-06-10")
        #expect(ref.matches(identifier: "fair", occurrence: midnight, calendar: london))
        #expect(!ref.matches(identifier: "fair", occurrence: midnight.addingTimeInterval(86_400), calendar: london))
        #expect(!ref.matches(identifier: "other", occurrence: midnight, calendar: london))
    }

    // MARK: Copies in three calendars

    @Test func oneDayOfOneCopyChangesAndTheOtherCopiesDoNot() throws {
        let fake = Self.swimming(in: ["family", "ella", "school"])
        let before = Self.others(fake, except: "swim-ella", Self.thisWeek)
        let found = try Self.resolve(Self.ref("swim-ella", Self.thisWeek), in: fake)
        #expect(found.calendarID == "ella")
        fake.save(found, start: Self.at(2027, 1, 14, 17), end: Self.at(2027, 1, 14, 18), title: "Swimming")
        #expect(Self.others(fake, except: "swim-ella", Self.thisWeek) == before)
        #expect(try Self.resolve(Self.ref("swim", Self.thisWeek), in: fake).start == Self.thisWeek)
        #expect(try Self.resolve(Self.ref("swim-school", Self.thisWeek), in: fake).start == Self.thisWeek)
    }

    @Test func deletingOneDayFromEachOfThreeCopiesLeavesEveryOtherDay() throws {
        let fake = Self.swimming(in: ["family", "ella", "school"])
        let ids = ["swim", "swim-ella", "swim-school"]
        let untouched = fake.everything().filter { $0.occurrenceDate != Self.thisWeek }
        for id in ids { fake.remove(try Self.resolve(Self.ref(id, Self.thisWeek), in: fake)) }
        #expect(fake.everything() == untouched)
        #expect(fake.everything().count == 3 * 103)
    }

    // MARK: Refusals

    @Test func aDayTheSeriesDoesNotHaveIsRefusedNotRedirected() {
        let fake = Self.swimming()
        let wednesday = OccurrenceResolver.resolve(Self.ref("swim", Self.at(2027, 1, 13, 16)), in: fake, calendar: Self.utc)
        guard case .failure(let refusal) = wednesday else { Issue.record("A day that isn't there was found"); return }
        #expect(refusal.message == "This occurrence of Swimming on Wednesday 13 January at 16:00 is no longer in the calendar, so nothing was changed.")
    }

    @Test func aRepeatingEventWithNoDayIsRefused() {
        let fake = Self.swimming()
        let bare = OccurrenceResolver.resolve(EventOccurrenceRef(token: "swim"), in: fake, calendar: Self.utc)
        guard case .failure(let refusal) = bare else { Issue.record("An id with no day reached the series"); return }
        #expect(refusal.reason == .noDay)
        #expect(refusal.message.contains("couldn't tell which day of Swimming"))
    }

    @Test func aDeletedSeriesIsRefusedAndTheTitleShownIsUsed() {
        let fake = Self.swimming()
        let result = OccurrenceResolver.resolve(Self.ref("gone", Self.thisWeek), in: fake, title: "Piano", calendar: Self.utc)
        guard case .failure(let refusal) = result else { Issue.record("A missing event was found"); return }
        #expect(refusal.message == "This occurrence of Piano on Thursday 14 January at 16:00 is no longer in the calendar, so nothing was changed.")
    }

    @Test func aOneOffEventIsFoundByItsIdentifierAlone() throws {
        let fake = Self.swimming()
        fake.singles["dentist"] = OccurrenceFacts(identifier: "dentist", occurrenceDate: Self.at(2027, 1, 12, 9),
                                                  start: Self.at(2027, 1, 12, 9), end: Self.at(2027, 1, 12, 10),
                                                  isAllDay: false, repeats: false, calendarID: "family", title: "Dentist")
        #expect(try Self.resolve(EventOccurrenceRef(token: "dentist"), in: fake).title == "Dentist")
        // Moved in Calendar since Today was read: still the same one-off.
        #expect(try Self.resolve(Self.ref("dentist", Self.at(2027, 1, 11, 9)), in: fake).title == "Dentist")
    }

    @Test func aNewEndOrStartKeepsTheLengthAndOrder() {
        let start = Self.at(2027, 1, 14, 16), end = Self.at(2027, 1, 14, 17)
        let later = OccurrenceChange.times(start: start, end: end, isAllDay: false, newStart: Self.at(2027, 1, 14, 18), newEnd: nil)
        #expect(later.start == Self.at(2027, 1, 14, 18))
        #expect(later.end == Self.at(2027, 1, 14, 19))
        let backwards = OccurrenceChange.times(start: start, end: end, isAllDay: false, newStart: nil, newEnd: Self.at(2027, 1, 14, 15))
        #expect(backwards.end == start.addingTimeInterval(60))
    }
}
