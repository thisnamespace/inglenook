import Foundation
import Testing
@testable import InglenookCore

@Suite("Event rows")
struct EventRowStyleTests {
    private let base = Date(timeIntervalSince1970: 1_797_000_000)

    private func event(_ id: String, _ title: String, at hour: Double, person: String? = "Sam") -> FamilyEvent {
        let start = base.addingTimeInterval(hour * 3600)
        return FamilyEvent(id: id, title: title, start: start, end: start.addingTimeInterval(3600),
                           calendarID: "cal", person: person)
    }

    @Test func eachPersonKeepsTheirColour() {
        let people = ["Ada", "Ben", "Sam"]
        #expect(EventRowStyle.colourSlot(for: "Ada", among: people) == 1)
        #expect(EventRowStyle.colourSlot(for: "Sam", among: people) == 3)
        #expect(EventRowStyle.colourSlot(for: "Sam", among: people) == EventRowStyle.colourSlot(for: "Sam", among: people))
    }

    @Test func everyoneAndUnknownTagsTakeTheLastColour() {
        let people = ["Ada", "Ben"]
        #expect(EventRowStyle.colourSlot(for: nil, among: people) == 6)
        #expect(EventRowStyle.colourSlot(for: "Zoe", among: people) == 6)
    }

    @Test func aSeventhPersonStartsTheColoursAgain() {
        let people = ["A", "B", "C", "D", "E", "F", "G"]
        #expect(EventRowStyle.colourSlot(for: "F", among: people) == 6)
        #expect(EventRowStyle.colourSlot(for: "G", among: people) == 1)
    }

    @Test func theInitialIsTheFirstLetterInCapitals() {
        #expect(EventRowStyle.initial(for: "sam") == "S")
        #expect(EventRowStyle.initial(for: " Éva") == "É")
        #expect(EventRowStyle.initial(for: nil) == nil)
        #expect(EventRowStyle.initial(for: "  ") == nil)
    }

    @Test func anUntaggedEventIsForEveryone() {
        #expect(EventRowStyle.name(for: nil) == "Everyone")
        #expect(EventRowStyle.name(for: "") == "Everyone")
        #expect(EventRowStyle.name(for: "Ada") == "Ada")
    }

    @Test func aClashIsSaidInWords() {
        let swim = event("1", "Swimming", at: 0)
        let piano = event("2", "Piano", at: 0.5)
        let clashes = ClashDetector.clashes(in: [swim, piano])
        #expect(EventRowStyle.clashLine(for: swim, in: clashes) == "Clashes with Piano")
        #expect(EventRowStyle.clashLine(for: piano, in: clashes) == "Clashes with Swimming")
    }

    @Test func noClashNoLine() {
        let swim = event("1", "Swimming", at: 0)
        let piano = event("2", "Piano", at: 2)
        let other = event("3", "Football", at: 0, person: "Ada")
        let clashes = ClashDetector.clashes(in: [swim, piano, other])
        #expect(EventRowStyle.clashLine(for: swim, in: clashes) == nil)
        #expect(EventRowStyle.clashLine(for: other, in: clashes) == nil)
    }

    @Test func severalClashesAreListedInStartOrder() {
        let party = event("1", "Party", at: 0)
        let piano = event("2", "Piano", at: 0.75)
        let swim = event("3", "Swimming", at: 0.25)
        let drama = event("4", "Drama", at: 0.5)
        let long = FamilyEvent(id: "1", title: "Party", start: party.start, end: party.start.addingTimeInterval(4 * 3600),
                               calendarID: "cal", person: "Sam")
        let clashes = ClashDetector.clashes(in: [long, piano, swim, drama])
        #expect(EventRowStyle.clashing(with: long, in: clashes).map(\.title) == ["Swimming", "Drama", "Piano"])
        #expect(EventRowStyle.clashLine(for: long, in: clashes) == "Clashes with Swimming, Drama and Piano")
        #expect(EventRowStyle.clashLine(for: swim, in: [ClashDetector.clashes(in: [long, swim])].flatMap { $0 })
                == "Clashes with Party")
    }
}
