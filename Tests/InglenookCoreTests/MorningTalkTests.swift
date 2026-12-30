import Foundation
import Testing
@testable import InglenookCore

/// The morning, heard: under a minute, by plain code, and with nothing in it the whole room may not hear.
@Suite("Good morning")
struct MorningTalkTests {
    static let calendar = DayDetailsTests.calendar
    static func date(_ h: Int, _ min: Int = 0) -> Date { MailDatesTests.date(2027, 1, 14, h, min) }

    static func event(_ id: String, _ title: String, _ start: Date, who: String? = nil, place: String? = nil, notes: String? = nil, allDay: Bool = false) -> FamilyEvent {
        DayDetailsTests.event(id, title, start, hours: allDay ? 24 : 1, allDay: allDay, place: place, notes: notes, person: who)
    }

    static func words(_ day: MorningTalk.Day, at now: Date = date(7)) -> String { MorningTalk.words(day, now: now, calendar: calendar) }

    @Test func itSaysTheDayInOrder() {
        let day = MorningTalk.Day(
            events: [Self.event("b", "Ballet", Self.date(16), who: "Ella", place: "Church hall, Mill Lane", notes: "Wear: fairy outfit"),
                     Self.event("s", "Swimming", Self.date(9), who: "Sam"), Self.event("d", "Dentist", Self.date(14, 30), who: "Sam"),
                     Self.event("f", "School fair", Self.date(0), allDay: true)],
            people: ["Ella", "Sam", "Robin"], weather: WeatherDay(date: Self.date(0), symbol: "cloud.rain", words: "Rain", high: 8, low: 3, rainChance: 0.7),
            leaveBy: ["s": Self.date(8, 35), "b": Self.date(15, 40)], dinner: "Cottage pie")
        #expect(Self.words(day) == "Good morning. It's Thursday 14 January. Rain, 8 degrees at most, and a 70% chance of rain. "
            + "Ella has Ballet at 16:00, Church hall. Sam has Swimming at 09:00, then Dentist at 14:30. For everyone, there's School fair all day. "
            + "Ready for Ballet: fairy outfit. Leave by 08:35 for Swimming. Cottage pie for dinner.")
    }

    /// Everything that is off or empty is left out, and nothing says that it was.
    @Test func aQuietDayIsShort() {
        #expect(Self.words(.init(events: [])) == "Good morning. It's Thursday 14 January. Nothing on today.")
        let over = Self.event("s", "Swimming", Self.date(9), who: "Sam")
        #expect(Self.words(.init(events: [over]), at: Self.date(11)) == "Good morning. It's Thursday 14 January. Nothing on today.")
    }

    @Test func itIsAlwaysUnderAMinute() {
        let names = ["Ella", "Sam", "Robin", "Juno", "Ottilie", "Gran"]
        let events = names.flatMap { name in
            (0..<5).map { Self.event("\(name)\($0)", "Something with quite a long name for a calendar", Self.date(8 + $0 * 2), who: name,
                                     place: "The big hall by the river", notes: "Bring: a towel, a drink, a form, a book") }
        }
        let said = Self.words(.init(events: events, people: names, dinner: "Cottage pie with peas"))
        #expect(said.split(separator: " ").count <= MorningTalk.mostWords)
        // Who is where gives way, and what can't wait doesn't.
        #expect(said.contains("And there's more on Home.") && said.contains("Ready for") && said.hasSuffix("for dinner."))
    }

    @Test func withNoTravelTimesItSaysWhenToBeThere() {
        let visit = Self.event("m", "Science Museum", Self.date(10), notes: "Be there by 09:45")
        #expect(Self.words(.init(events: [visit])).contains("Be there by 09:45 for Science Museum."))
    }

    /// It is given the events other people may see, so what is Only me is said only as the family sees it.
    @Test func nothingOnlyMeIsSaidAloud() {
        let read = [FamilyCoverTests.real(), FamilyCoverTests.plain(), FamilyCoverTests.lunch]
        let said = Self.words(.init(events: FamilyCoverTests.vault().eventsForOthers(read)))
        #expect(said.contains("Doctor") && said.contains("Lunch"))
        FamilyCoverTests.saysNothing(said, "morning")
    }

    @Test func itIsAskedForInPlainWordsAndNothingElseIsTakenForIt() {
        for words in ["Good morning", "good morning!", "Good morning, Inglenook.", "Morning", "Good morning Mary"] {
            #expect(HeardPart.read(words, name: "Mary") == .morning, "\(words)")
        }
        for words in ["Good morning, what's the weather?", "Is the morning free?", "Good morning Sam", "What's on this morning"] {
            #expect(HeardPart.read(words) == nil, "\(words)")
        }
    }

    /// The headlines come after all of it (`HeadlineRound`), so stopping them never costs the day. Trouble on the way comes just before when to leave.
    @Test func theTalkItselfHasNoNews() {
        #expect(MorningTalk.Part.allCases.map(\.rawValue) == ["hello", "weather", "people", "bring", "way", "leave", "dinner"])
    }

    @Test func aProblemOnTheWayIsSaidBeforeWhenToLeave() {
        let swim = Self.event("s", "Swimming", Self.date(9), who: "Sam")
        let line = "The Northern line has severe delays, on the way to Swimming."
        let said = Self.words(.init(events: [swim], leaveBy: ["s": Self.date(8, 15)], way: [line, "Two.", "Three."]))
        #expect(said.hasSuffix(line + " Two. Leave by 08:15 for Swimming."))
    }

    @Test func theButtonStartsOff() {
        #expect(!Vault.fresh.daysThatMatter.morningButton)
    }
}
