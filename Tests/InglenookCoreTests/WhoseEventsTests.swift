import Foundation
import Testing
@testable import InglenookCore

/// The names over Calendar's day, and what each leaves on it. Invented names (rule 7).
@Suite("Whose events Calendar shows")
struct WhoseEventsTests {
    static let choices = WhoseEvents.choices(people: ["Sam", "Ella", "Percy"])

    func event(_ title: String, _ person: String?) -> FamilyEvent {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        return FamilyEvent(id: title, title: title, start: start, end: start.addingTimeInterval(3600), calendarID: "c-\(person ?? "")", person: person)
    }

    func chosen(_ taps: WhoseEvents.Choice...) -> WhoseEvents {
        var who = WhoseEvents()
        for tap in taps { who.tap(tap) }
        return who
    }

    @Test func everyoneIsFirstThenThePeopleThenTheWholeFamily() {
        #expect(Self.choices == [.everyone, .person("Sam"), .person("Ella"), .person("Percy"), .wholeFamily])
        #expect(WhoseEvents.choices(people: ["Sam", " Sam ", ""]) == [.everyone, .person("Sam"), .wholeFamily])
        #expect(WhoseEvents.choices(people: []).isEmpty)
    }

    @Test func itStartsOnEveryoneAndShowsEverything() {
        let who = WhoseEvents()
        #expect(who.isEveryone && who.isOn(.everyone) && !who.isOn(.person("Sam")))
        #expect(who.shows(event("Dentist", "Sam")) && who.shows(event("Bank holiday", nil)))
        #expect(who.words(in: Self.choices) == nil)
    }

    @Test func aPersonPickedShowsOnlyTheirs() {
        let who = chosen(.person("Ella"))
        #expect(who.shows(event("Piano", "Ella")))
        #expect(!who.shows(event("Dentist", "Sam")) && !who.shows(event("Bank holiday", nil)))
        #expect(!who.isOn(.everyone) && who.isOn(.person("Ella")))
        // A calendar given the name in other capitals is hers too, as in People.
        #expect(who.shows(event("Ballet", "ella")) && !who.shows(event("Ballet", "Elsa")))
    }

    @Test func severalCanBePickedAndTheLastOneOffIsEveryone() {
        var who = chosen(.person("Percy"), .wholeFamily, .person("Ella"))
        #expect(who.shows(event("Piano", "Ella")) && who.shows(event("Swimming", "Percy")) && who.shows(event("Bank holiday", nil)))
        #expect(!who.shows(event("Dentist", "Sam")))
        // In the order offered, whatever order they were tapped in.
        #expect(who.words(in: Self.choices) == "Ella, Percy and the whole family")
        who.tap(.person("Percy"))
        who.tap(.wholeFamily)
        #expect(who == chosen(.person("Ella")))
        who.tap(.person("Ella"))
        #expect(who.isEveryone)
        #expect(chosen(.person("Ella"), .everyone).isEveryone)
    }

    /// The same event in two people's calendars is one row, and is there for either of them.
    @Test func anEventForTwoPeopleShowsForEach() {
        let merged = SameEvent.merge([event("Assembly", "Ella"), event("Assembly", "Sam")].enumerated().map { index, event in
            var event = event
            event.id = "assembly-\(index)"
            return event
        })
        #expect(merged.count == 1)
        #expect(merged.allSatisfy { chosen(.person("Ella")).shows($0) && chosen(.person("Sam")).shows($0) && !chosen(.person("Percy")).shows($0) })
    }

    @Test func toDosAndClashesGoWithTheirPerson() {
        func reminder(_ person: String?) -> FamilyReminder { FamilyReminder(id: "r", title: "PE kit", listID: "l", person: person) }
        let ella = chosen(.person("Ella"))
        #expect(ella.shows(reminder("Ella")) && !ella.shows(reminder("Sam")) && !ella.shows(reminder(nil)))
        #expect(chosen(.wholeFamily).shows(reminder(nil)) && WhoseEvents().shows(reminder(nil)))
        let clashes = ClashDetector.clashes(in: [event("Piano", "Ella"), event("Vet", "Ella")])
        #expect(clashes.count == 1)
        #expect(clashes.allSatisfy { ella.shows($0) && !chosen(.person("Sam")).shows($0) })
    }

    @Test func aPersonNoLongerThereNeverLeavesTheDayEmpty() {
        let who = chosen(.person("Percy"))
        let left = who.among(WhoseEvents.choices(people: ["Sam", "Ella"]))
        #expect(left.isEveryone && left.shows(event("Dentist", "Sam")))
        #expect(who.among(Self.choices) == who)
    }

    @Test func itSaysWhoHasNoCalendarYet() {
        #expect(chosen(.person("Ella"), .person("Percy")).withoutCalendar(in: Self.choices, calendars: ["Sam", "Ella"]) == ["Percy"])
        #expect(chosen(.wholeFamily).withoutCalendar(in: Self.choices, calendars: []).isEmpty)
        #expect(WhoseEvents().withoutCalendar(in: Self.choices, calendars: []).isEmpty)
    }
}
