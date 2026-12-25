import Foundation
import Testing
@testable import InglenookCore

@Suite("The walk-through's last screen shows the family's own day")
struct SetUpFirstEventTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }()

    /// Wednesday 9 June 2027, at the hour and minute given.
    private func at(_ hour: Int, _ minute: Int = 0, day: Int = 9) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: 6, day: day, hour: hour, minute: minute))!
    }

    private func event(_ id: String, _ start: Date, minutes: Int = 60, who: String? = nil, allDay: Bool = false) -> FamilyEvent {
        FamilyEvent(id: id, title: id, start: start, end: start.addingTimeInterval(TimeInterval(minutes * 60)),
                    isAllDay: allDay, calendarID: "home", person: who)
    }

    @Test func todaysFirstEventIsShown() {
        let events = [event("Piano", at(16), who: "Ella"), event("Swimming", at(9), who: "Sam")]
        let shown = SetUpFirstEvent.pick(events: events, now: at(7), calendar: calendar, namesOnCalendars: true)
        #expect(shown.event?.title == "Swimming")
        #expect(shown.heading == "First today")
        #expect(shown.lead == nil)
        #expect(shown.footer == SetUpFirstEvent.readLive)
    }

    @Test func aTimedEventComesBeforeAnAllDayOne() {
        let events = [event("Winter fair", at(0), minutes: 24 * 60, allDay: true), event("Swimming", at(9))]
        let shown = SetUpFirstEvent.pick(events: events, now: at(7), calendar: calendar, namesOnCalendars: true)
        #expect(shown.event?.title == "Swimming")
        #expect(shown.heading == "First today")
    }

    @Test func anEventUnderWayIsOnNowAndOneAfterAnEndedEventIsNext() {
        let events = [event("Swimming", at(9), who: "Sam"), event("Piano", at(16), who: "Ella")]
        #expect(SetUpFirstEvent.pick(events: events, now: at(9, 30), calendar: calendar, namesOnCalendars: true).heading == "On now")
        let later = SetUpFirstEvent.pick(events: events, now: at(12), calendar: calendar, namesOnCalendars: true)
        #expect(later.event?.title == "Piano")
        #expect(later.heading == "Next today")
    }

    /// The screen shows the event with Today's row, which says its clash in words.
    @Test func theFirstEventsClashIsTheOneTodaySays() {
        let events = [event("Piano", at(16), who: "Ella"), event("Vet", at(16, 30), who: "Ella")]
        let shown = SetUpFirstEvent.pick(events: events, now: at(7), calendar: calendar, namesOnCalendars: true)
        #expect(shown.event?.title == "Piano")
        #expect(shown.event.flatMap { EventRowStyle.clashLine(for: $0, in: ClashDetector.clashes(in: events)) } == "Clashes with Vet")
    }

    @Test func onceTodayIsOverTheNextDaysFirstEventIsShown() {
        let events = [event("Swimming", at(9)), event("Film club", at(18, day: 10), who: "Pip"),
                      event("Football", at(10, day: 12), who: "Sam")]
        let tomorrow = SetUpFirstEvent.pick(events: events, now: at(20), calendar: calendar, namesOnCalendars: true)
        #expect(tomorrow.event?.title == "Film club")
        #expect(tomorrow.heading == "Tomorrow")
        #expect(tomorrow.lead == "Nothing more on today.")

        let saturday = SetUpFirstEvent.pick(events: [event("Football", at(10, day: 12), who: "Sam")], now: at(8),
                                            calendar: calendar, namesOnCalendars: true)
        #expect(saturday.heading == "Saturday")
        #expect(saturday.lead == "Nothing on today.")
    }

    @Test func aClearWeekSaysSo() {
        let shown = SetUpFirstEvent.pick(events: [], now: at(8), calendar: calendar, namesOnCalendars: true)
        #expect(shown.event == nil)
        #expect(shown.lead == "Nothing on today or in the week ahead.")
        let over = SetUpFirstEvent.pick(events: [event("Swimming", at(7))], now: at(9), calendar: calendar, namesOnCalendars: true)
        #expect(over.event == nil)
        #expect(over.lead == "Nothing more on today or in the week ahead.")
    }

    @Test func withNoNameOnACalendarItSaysHowToGiveOne() {
        let shown = SetUpFirstEvent.pick(events: [event("Swimming", at(9))], now: at(7), calendar: calendar, namesOnCalendars: false)
        #expect(shown.footer == SetUpFirstEvent.readLive + " " + SetUpFirstEvent.noNames)
        #expect(shown.footer.contains("Settings, People"))
    }

    @Test func theLastScreenSaysItShowsYourDayOnlyWithCalendarsOn() {
        var policy = AccessPolicy()
        #expect(OnboardingStep.done.detail(policy: policy, brains: []) == "Today is ready.")
        policy.set(Grant(access: .read), for: .calendar)
        #expect(OnboardingStep.done.detail(policy: policy, brains: []) == "Here is your day, as Today will show it.")
    }

    @Test func itsWordsFollowTheVoice() {
        let lines = [SetUpFirstEvent.calendarsOff, SetUpFirstEvent.readLive, SetUpFirstEvent.noNames]
        for line in lines {
            #expect(!line.contains("\u{2014}") && !line.contains("!"))
        }
        #expect(SetUpFirstEvent.calendarsOff.contains("Settings, Connections"))
    }
}
