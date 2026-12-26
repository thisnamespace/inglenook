import Foundation
import Testing
@testable import InglenookCore

/// A change or delete a brain proposed, to an event in several calendars: the waiting card offers
/// every copy, still waits for a tap, and each copy is found by its own id and occurrence date
/// (Michael, 26 Dec 2026). Invented calendars and events (rule 7).
@Suite("A brain's change to every copy")
struct ProposedCopiesTests {
    static let utc = EventOccurrenceTests.utc
    static let thisWeek = EventOccurrenceTests.thisWeek

    static func at(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
        EventOccurrenceTests.at(year, month, day, hour)
    }

    static func policy() -> AccessPolicy {
        var policy = AccessPolicy()
        policy.set(Grant(access: .readWrite), for: .calendar)
        return policy
    }

    /// What a brain sees and names: the event shown once, by its lead copy's id.
    static func proposal(_ tool: String, _ event: FamilyEvent, _ extra: [String: String] = [:]) -> ProposedAction {
        ProposedAction(tool: tool, arguments: extra.merging(["eventID": event.id]) { $1 })
    }

    /// A brain's change, applied as the app applies it: each copy found on its own, and only the
    /// fields the change gives written.
    static func apply(title: String? = nil, start: Date? = nil, end: Date? = nil, to copies: [CalendarCopy],
                      eventTitle: String, in fake: FakeOccurrenceCalendar) -> CopiesOutcome {
        OccurrenceCopies.each(copies, title: eventTitle, in: fake, calendar: utc) { _, item in
            let edit = EventEdit.proposed(title: title, start: start, end: end,
                                          to: (item.title, item.start, item.end, item.isAllDay))
            guard !edit.isEmpty else { return }
            fake.save(item, start: edit.times?.start ?? item.start, end: edit.times?.end ?? item.end,
                      title: edit.title ?? item.title)
        }
    }

    @Test func theCardOffersEveryCopyTheNamedOneFirst() throws {
        let fake = EventOccurrenceTests.swimming(in: ["family", "ella", "school"])
        let event = try OccurrenceCopiesTests.thursday(fake)
        for tool in ["calendar.update", "calendar.delete"] {
            let copies = ProposedCopies.copies(for: Self.proposal(tool, event), in: OccurrenceCopiesTests.week(fake))
            #expect(copies.count == 3)
            #expect(copies.first?.id == event.id)
        }
        #expect(ProposedCopies.allTitle("calendar.update", count: 3) == "Change all 3 copies")
        #expect(ProposedCopies.allTitle("calendar.delete", count: 3) == "Delete all 3 copies")
        let copies = ProposedCopies.copies(for: Self.proposal("calendar.delete", event), in: OccurrenceCopiesTests.week(fake))
        #expect(ProposedCopies.line(copies) == "In 3 calendars: \(EventRowStyle.list(copies.map(\.calendarTitle))).")
    }

    @Test func anEventInOneCalendarOrAnotherToolOffersNoCopies() throws {
        let fake = EventOccurrenceTests.swimming(in: ["family"])
        let week = OccurrenceCopiesTests.week(fake)
        let event = try OccurrenceCopiesTests.thursday(fake)
        #expect(ProposedCopies.copies(for: Self.proposal("calendar.delete", event), in: week).isEmpty)
        let three = EventOccurrenceTests.swimming(in: ["family", "ella", "school"])
        let shared = try OccurrenceCopiesTests.thursday(three)
        #expect(ProposedCopies.copies(for: Self.proposal("calendar.create", shared), in: OccurrenceCopiesTests.week(three)).isEmpty)
        #expect(ProposedCopies.line([]) == nil)
    }

    @Test func copiesInCalendarsInglenookCantChangeAreNotOffered() {
        let events = SameEvent.merge([
            SameEventTests.timed("family-1", "Parents' evening", Self.at(2027, 2, 3, 18), in: "family"),
            SameEventTests.timed("ella-1", "Parents' evening", Self.at(2027, 2, 3, 18), in: "ella"),
            SameEventTests.timed("school-1", "Parents' evening", Self.at(2027, 2, 3, 18), in: "school", mayChange: false)
        ], calendar: Self.utc)
        let event = events[0]
        let copies = ProposedCopies.copies(for: Self.proposal("calendar.update", event, ["title": "Parents' evening (Ella)"]),
                                           in: events)
        #expect(Set(copies.map(\.calendarID)) == ["family", "ella"])
    }

    /// Both tools always wait for a tap, so the copies are only reached from it. Each copy's own
    /// action still waits, from every proposer and whatever the grant says, and keeps where it came from.
    @Test func everyCopyStillWaitsForATap() throws {
        let fake = EventOccurrenceTests.swimming(in: ["family", "ella", "school"])
        let event = try OccurrenceCopiesTests.thursday(fake)
        var policy = Self.policy()
        var grant = policy.grant(for: .calendar)
        grant.approvals["calendar.update"] = .allowAndTell
        policy.set(grant, for: .calendar)
        for tool in ["calendar.update", "calendar.delete"] {
            var proposal = Self.proposal(tool, event, tool == "calendar.update" ? ["title": "Swimming lesson"] : [:])
            proposal.fromMail = true
            let copies = ProposedCopies.copies(for: proposal, in: OccurrenceCopiesTests.week(fake))
            let actions = ProposedCopies.actions(proposal, copies: copies)
            #expect(actions.map { $0.arguments["eventID"] } == copies.map(\.id))
            #expect(actions.allSatisfy { $0.fromMail })
            #expect(Set(actions.map(\.id)).count == 3)
            for proposer in [Proposer.onDeviceBrain, .cloudBrain, .skill, .macApp, .pastedAnswer] {
                for action in actions {
                    #expect(ActionValidator.decide(action, policy: policy, from: proposer) == .needsConfirmation)
                }
            }
        }
    }

    @Test func aBrainsNewTitleChangesEveryCopyAndLeavesTheTimes() throws {
        let fake = EventOccurrenceTests.swimming(in: ["family", "ella", "school"])
        let untouched = fake.everything().filter { $0.occurrenceDate != Self.thisWeek }
        let event = try OccurrenceCopiesTests.thursday(fake)
        let copies = ProposedCopies.copies(for: Self.proposal("calendar.update", event, ["title": "Swimming gala"]),
                                           in: OccurrenceCopiesTests.week(fake))
        let outcome = Self.apply(title: "Swimming gala", to: copies, eventTitle: event.title, in: fake)
        #expect(outcome.done.count == 3)
        #expect(outcome.sentence("Changed", title: "Swimming") == "Changed Swimming in 3 calendars.")
        let changed = fake.everything().filter { $0.occurrenceDate == Self.thisWeek }
        #expect(changed.count == 3)
        #expect(changed.allSatisfy { $0.title == "Swimming gala" && $0.start == Self.thisWeek && $0.end == event.end })
        #expect(fake.everything().filter { $0.occurrenceDate != Self.thisWeek } == untouched)
    }

    @Test func aBrainsMoveFindsEachCopyAndNamesOneThatIsGone() throws {
        let fake = EventOccurrenceTests.swimming(in: ["family", "ella", "school"])
        let event = try OccurrenceCopiesTests.thursday(fake)
        let copies = ProposedCopies.copies(for: Self.proposal("calendar.update", event), in: OccurrenceCopiesTests.week(fake))
        // Someone deleted Thursday from Ella's calendar after the brain proposed the move.
        fake.remove(try EventOccurrenceTests.resolve(EventOccurrenceTests.ref("swim-ella", Self.thisWeek), in: fake))
        let untouched = fake.everything().filter { $0.occurrenceDate != Self.thisWeek }

        let outcome = Self.apply(start: Self.at(2027, 1, 14, 17), to: copies, eventTitle: event.title, in: fake)
        #expect(outcome.done.map(\.calendarID).sorted() == ["family", "school"])
        #expect(outcome.refused.map(\.copy.calendarID) == ["ella"])
        #expect(outcome.sentence("Changed", title: "Swimming").contains("Not changed in Ella:"))
        let moved = fake.everything().filter { $0.occurrenceDate == Self.thisWeek }
        // A new start with no end keeps the hour it lasted, and the title is left as it was.
        #expect(moved.allSatisfy { $0.start == Self.at(2027, 1, 14, 17) && $0.end == Self.at(2027, 1, 14, 18) && $0.title == "Swimming" })
        // Ella's series is never redirected to its first day.
        #expect(fake.everything().filter { $0.occurrenceDate != Self.thisWeek } == untouched)
    }

    @Test func aBrainsDeleteTakesThatDayFromEachCopyOnly() throws {
        let fake = EventOccurrenceTests.swimming(in: ["family", "ella", "school"])
        let untouched = fake.everything().filter { $0.occurrenceDate != Self.thisWeek }
        let event = try OccurrenceCopiesTests.thursday(fake)
        let copies = ProposedCopies.copies(for: Self.proposal("calendar.delete", event), in: OccurrenceCopiesTests.week(fake))
        let outcome = OccurrenceCopies.each(copies, title: event.title, in: fake, calendar: Self.utc) { _, item in fake.remove(item) }
        #expect(outcome.done.count == 3)
        #expect(fake.everything() == untouched)
    }

    @Test func onlyWhatTheBrainChangedIsWritten() {
        let start = Self.at(2027, 3, 4, 9), end = Self.at(2027, 3, 4, 10)
        let now = (title: "Dentist", start: start, end: end, isAllDay: false)
        #expect(EventEdit.proposed(title: "Dentist", start: nil, end: nil, to: now).isEmpty)
        #expect(EventEdit.proposed(title: "  Dentist ", start: start, end: nil, to: now).isEmpty)
        let renamed = EventEdit.proposed(title: "Dentist, Sam", start: nil, end: nil, to: now)
        #expect(renamed.title == "Dentist, Sam")
        #expect(renamed.times == nil)
        #expect(renamed.location == nil)
        let moved = EventEdit.proposed(title: nil, start: Self.at(2027, 3, 4, 11), end: nil, to: now)
        #expect(moved.title == nil)
        #expect(moved.times == EventEdit.Times(start: Self.at(2027, 3, 4, 11), end: Self.at(2027, 3, 4, 12), isAllDay: false))
        let longer = EventEdit.proposed(title: nil, start: nil, end: Self.at(2027, 3, 4, 11), to: now)
        #expect(longer.times?.start == start)
        #expect(longer.times?.end == Self.at(2027, 3, 4, 11))
    }
}
