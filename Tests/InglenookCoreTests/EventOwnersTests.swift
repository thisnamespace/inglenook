import Foundation
import Testing
@testable import InglenookCore

/// Who an event is for, chosen when its calendar is no one's. Invented people and events (rule 7).
@Suite("Who an event is for")
struct EventOwnersTests {
    static let sam = FamilyProfile(name: "Sam", stage: .child)
    static let ella = FamilyProfile(name: "Ella", stage: .child)
    static let profiles = ProfileBook(people: [sam, ella])

    static func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    static func event(_ id: String, calendar: String = "family", person: String? = nil,
                      at start: String = "2027-01-14T16:00:00Z", title: String = "Swimming") -> FamilyEvent {
        let begins = date(start)
        return FamilyEvent(id: id, title: title, start: begins, end: begins.addingTimeInterval(3600),
                           calendarID: calendar, person: person)
    }

    @Test func anEventInNoOnesCalendarBecomesTheirs() {
        var owners = EventOwners()
        owners.set(Self.sam.id, for: "swim#2027-01-14T16:00:00Z", wholeSeries: true)
        let read = owners.applied(to: [Self.event("swim#2027-01-14T16:00:00Z"), Self.event("swim#2027-01-21T16:00:00Z")],
                                  profiles: Self.profiles)
        #expect(read.map(\.person) == ["Sam", "Sam"])
        // Only the identifier and the person are kept, never the title or the time.
        #expect(owners.entries.map(\.event) == ["swim"])
    }

    @Test func oneDayWinsOverTheWholeSeries() {
        var owners = EventOwners()
        owners.set(Self.sam.id, for: "swim#2027-01-14T16:00:00Z", wholeSeries: true)
        owners.set(Self.ella.id, for: "swim#2027-01-21T16:00:00Z", wholeSeries: false)
        let read = owners.applied(to: [Self.event("swim#2027-01-14T16:00:00Z"), Self.event("swim#2027-01-21T16:00:00Z")],
                                  profiles: Self.profiles)
        #expect(read.map(\.person) == ["Sam", "Ella"])
        // Choosing for every day again takes the one-day choice away.
        owners.set(Self.sam.id, for: "swim#2027-01-21T16:00:00Z", wholeSeries: true)
        #expect(owners.entries.count == 1)
    }

    @Test func aCalendarsOwnPersonAlwaysWins() {
        var owners = EventOwners()
        owners.set(Self.sam.id, for: "swim#2027-01-14T16:00:00Z", wholeSeries: true)
        let read = owners.applied(to: [Self.event("swim#2027-01-14T16:00:00Z", calendar: "ella", person: "Ella")],
                                  profiles: Self.profiles)
        #expect(read.first?.person == "Ella")
    }

    @Test func clashesCountTheChosenPerson() {
        var owners = EventOwners()
        owners.set(Self.sam.id, for: "swim#2027-01-14T16:00:00Z", wholeSeries: false)
        let piano = Self.event("piano#2027-01-14T16:30:00Z", calendar: "sam", person: "Sam", at: "2027-01-14T16:30:00Z", title: "Piano")
        let before = ClashDetector.clashes(in: [Self.event("swim#2027-01-14T16:00:00Z"), piano])
        #expect(before.isEmpty)
        let after = ClashDetector.clashes(in: owners.applied(to: [Self.event("swim#2027-01-14T16:00:00Z"), piano], profiles: Self.profiles))
        #expect(after.map(\.person) == ["Sam"])
    }

    @Test func aCopyWithNoOneGetsTheChoice() {
        var merged = Self.event("swim#2027-01-14T16:00:00Z")
        merged.copies = [CalendarCopy(id: "swim#2027-01-14T16:00:00Z", calendarID: "family", calendarTitle: "Family"),
                         CalendarCopy(id: "club#2027-01-14T16:00:00Z", calendarID: "ella", calendarTitle: "Ella", person: "Ella")]
        merged.person = "Ella"
        var owners = EventOwners()
        owners.set(Self.sam.id, for: "swim#2027-01-14T16:00:00Z", wholeSeries: true)
        let read = owners.applied(to: [merged], profiles: Self.profiles)
        #expect(read.first?.people == ["Sam", "Ella"])
    }

    @Test func goesWhenTheEventOrThePersonGoes() {
        var owners = EventOwners()
        owners.set(Self.sam.id, for: "swim#2027-01-14T16:00:00Z", wholeSeries: true)
        owners.set(Self.ella.id, for: "swim#2027-01-21T16:00:00Z", wholeSeries: false)
        owners.set(Self.ella.id, for: "swim#2027-01-28T16:00:00Z", wholeSeries: false)
        owners.set(Self.ella.id, for: "fete#2027-02-06", wholeSeries: true)

        var deleted = owners
        deleted.forget(deleted: "fete#2027-02-06", span: .thisEvent, repeats: false)
        #expect(!deleted.entries.contains { $0.event == "fete" })
        deleted.forget(deleted: "swim#2027-01-21T16:00:00Z", span: .thisEvent, repeats: true)
        #expect(deleted.entries.map(\.event) == ["swim", "swim#2027-01-28T16:00:00Z"])
        deleted = owners
        deleted.forget(deleted: "swim#2027-01-21T16:00:00Z", span: .futureEvents, repeats: true)
        // Earlier days are still there, so the choice for the series stays.
        #expect(deleted.entries.map(\.event) == ["swim", "fete"])

        // Gone from the calendar by another way: the choice goes a week later.
        let start = Self.date("2027-01-10T09:00:00Z")
        var vault = Vault()
        vault.profiles = Self.profiles
        vault.eventOwners = owners
        _ = vault.forgetGoneEventOwners(now: start) { _ in .here }
        _ = vault.forgetGoneEventOwners(now: start) { $0.identifier == "fete" ? .gone : .here }
        #expect(vault.eventOwners == owners)
        _ = vault.forgetGoneEventOwners(now: start.addingTimeInterval(MissingFor.week)) { $0.identifier == "fete" ? .gone : .here }
        #expect(!vault.eventOwners.entries.contains { $0.event == "fete" })
        // Someone whose profile is deleted takes their choices with them at once.
        vault.eventOwners = owners
        vault.profiles.people.removeAll { $0.id == Self.ella.id }
        _ = vault.forgetGoneEventOwners(now: start) { _ in .here }
        #expect(vault.eventOwners.entries.map(\.event) == ["swim"])
    }

    @Test func clearTakesAwayTheChoiceThatApplies() {
        var owners = EventOwners()
        owners.set(Self.sam.id, for: "swim#2027-01-14T16:00:00Z", wholeSeries: true)
        owners.set(Self.ella.id, for: "swim#2027-01-21T16:00:00Z", wholeSeries: false)
        owners.clear(for: "swim#2027-01-21T16:00:00Z")
        #expect(owners.entries.map(\.event) == ["swim"])
        owners.clear(for: "swim#2027-01-28T16:00:00Z")
        #expect(owners.entries.isEmpty)
    }

    @Test func keptInTheVault() throws {
        var vault = Vault()
        vault.eventOwners.set(Self.sam.id, for: "swim#2027-01-14T16:00:00Z", wholeSeries: false)
        let back = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
        #expect(back.eventOwners == vault.eventOwners)
        #expect(EventOwners.scope(of: back.eventOwners.entries[0]).hasPrefix("Only on Thursday 14 January"))
    }
}
