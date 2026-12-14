import Foundation
import Testing
@testable import InglenookCore

/// What an event needs, from facts the family has told Inglenook. Every event and fact is invented.
@Suite("What an event needs")
struct EventNeedsTests {
    static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    /// 16 Mar 2027, 00:00 UTC: tomorrow, seen from the evening of the 15th.
    static let tomorrow = Date(timeIntervalSince1970: 1_805_155_200)

    static func event(_ id: String, _ title: String, hour: Int, allDay: Bool = false, dayOffset: Int = 0) -> FamilyEvent {
        let start = tomorrow.addingTimeInterval(Double(dayOffset) * 86_400 + Double(hour) * 3600)
        return FamilyEvent(id: id, title: title, start: start, end: start.addingTimeInterval(3600), isAllDay: allDay, calendarID: "c1")
    }

    static func fact(_ text: String) -> MemoryItem { MemoryItem(text: text, origin: .user) }

    func needs(_ events: [FamilyEvent], _ facts: [String]) -> [EventNeed] {
        EventNeeds.needs(on: Self.tomorrow, events: events, facts: facts.map(Self.fact), calendar: Self.utc)
    }

    @Test func aFactIsReadAsASubjectAndAList() throws {
        let read = try #require(EventNeeds.parse("Swimming needs kit, a towel and £1."))
        #expect(read.subject == "Swimming")
        #expect(read.items == ["kit", "a towel", "£1"])
        #expect(EventNeeds.parse("Forest school need: wellies, waterproofs")?.items == ["wellies", "waterproofs"])
    }

    @Test func otherFactsAreLeftAlone() {
        #expect(EventNeeds.parse("Sam swims on Tuesdays") == nil)
        #expect(EventNeeds.parse("needs a towel") == nil)
        #expect(EventNeeds.parse("Swimming needs") == nil)
    }

    @Test func tomorrowsEventSaysWhatItNeeds() {
        let found = needs([Self.event("e1", "Swimming lesson", hour: 17)], ["Swimming needs kit, a towel and £1"])
        #expect(found.map(\.text) == ["Swimming lesson, 17:00: kit, a towel, £1"])
        #expect(found.first?.id == "e1")
    }

    @Test func aShortSubjectMatchesWholeWordsOnly() {
        let found = needs([Self.event("e1", "PE with Class 4", hour: 9), Self.event("e2", "Opera trip", hour: 13)],
                          ["PE needs trainers"])
        #expect(found.map(\.id) == ["e1"])
    }

    @Test func everyWordOfTheSubjectMustBeInTheTitle() {
        let found = needs([Self.event("e1", "School trip to the farm", hour: 9), Self.event("e2", "School photo", hour: 11)],
                          ["School trip needs a packed lunch and the form"])
        #expect(found.map(\.id) == ["e1"])
        #expect(found.first?.items == ["a packed lunch", "the form"])
    }

    @Test func severalFactsForOneEventAreJoinedEachThingOnce() {
        let found = needs([Self.event("e1", "Swimming gala", hour: 10)],
                          ["Swimming needs kit and a towel", "Gala needs a towel, snacks"])
        #expect(found.first?.items == ["kit", "a towel", "snacks"])
    }

    @Test func onlyThatDaysEventsCountInTheOrderTheyHappen() {
        let found = needs([
            Self.event("late", "Football", hour: 16), Self.event("early", "Swimming", hour: 8),
            Self.event("other-day", "Swimming", hour: 8, dayOffset: 1), Self.event("nothing", "Dentist", hour: 12)
        ], ["Swimming needs kit", "Football needs boots, shin pads"])
        #expect(found.map(\.id) == ["early", "late"])
    }

    @Test func anAllDayEventHasNoTime() {
        let found = needs([Self.event("e1", "Non-uniform day", hour: 0, allDay: true)], ["Non-uniform day needs £1"])
        #expect(found.map(\.text) == ["Non-uniform day: £1"])
    }

    @Test func theEveningLineFollowsTheBriefingLevel() {
        let found = needs([Self.event("e1", "Swimming", hour: 17), Self.event("e2", "Football", hour: 18)],
                          ["Swimming needs kit", "Football needs boots"])
        #expect(EventNeeds.line(found, level: .off) == nil)
        #expect(EventNeeds.line(found, level: .summary) == "2 things tomorrow need getting ready")
        #expect(EventNeeds.line(found, level: .details) == "For tomorrow. Swimming, 17:00: kit. Football, 18:00: boots.")
        #expect(EventNeeds.line([], level: .details) == nil)
    }

    @Test func aFactAboutAPersonIsNotAboutTheirEvents() {
        let events = [Self.event("e1", "Sam dentist", hour: 15)]
        let withNames = EventNeeds.needs(on: Self.tomorrow, events: events, facts: [Self.fact("Sam needs new shoes")],
                                         people: ["Sam", "Alex"], calendar: Self.utc)
        #expect(withNames.isEmpty)
    }

    @Test func withNoSuchFactsNothingIsSaid() {
        #expect(needs([Self.event("e1", "Swimming", hour: 17)], ["Sam swims on Tuesdays"]).isEmpty)
    }
}
