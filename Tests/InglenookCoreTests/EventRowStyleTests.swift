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

    @Test func aLongOtherTitleIsCutOnTheRow() {
        #expect(EventRowStyle.shortTitle("Vet, Percy's rabbit has her yearly check and her claws clipped") == "Vet")
        #expect(EventRowStyle.shortTitle("Piano") == "Piano")
        #expect(EventRowStyle.shortTitle("  Piano 4821  ") == "Piano 4821")
        // No comma: cut at the last space within about 24 characters.
        #expect(EventRowStyle.shortTitle("Parents' evening at Sample Primary School") == "Parents' evening at\u{2026}")
        // A first part that is still long is cut too.
        #expect(EventRowStyle.shortTitle("Swimming gala at the leisure centre, lanes 3 and 4")
                == "Swimming gala at the\u{2026}")
        // One long word is cut where it reaches the limit.
        #expect(EventRowStyle.shortTitle("Supercalifragilisticexpialidocious") == "Supercalifragilisticexpi\u{2026}")
        // A title that starts with a comma keeps its words.
        #expect(EventRowStyle.shortTitle(", Football") == ", Football")
        // Exactly 24 characters stays whole.
        #expect(EventRowStyle.shortTitle("Football training at ten") == "Football training at ten")
    }

    @Test func theRowSaysTheClashShortAndTheEventSaysItWhole() {
        let vet = event("1", "Vet, Percy's rabbit has her yearly check and her claws clipped", at: 0)
        let swim = event("2", "Swimming", at: 0.5)
        let clashes = ClashDetector.clashes(in: [vet, swim])
        #expect(EventRowStyle.shortClashLine(for: swim, in: clashes) == "Clashes with Vet")
        #expect(EventRowStyle.clashLine(for: swim, in: clashes)
                == "Clashes with Vet, Percy's rabbit has her yearly check and her claws clipped")
        #expect(EventRowStyle.shortClashLine(for: vet, in: clashes) == "Clashes with Swimming")
        #expect(EventRowStyle.shortClashLine(for: event("3", "Chess", at: 5), in: clashes) == nil)
    }
}
