import Foundation
import Testing
@testable import InglenookCore

/// The Who row on the event and reminder forms. The names and calendars are invented (rule 7).
@Suite("Form who")
struct FormWhoTests {
    static let tags = ["cal-sam": "Sam", "cal-ella": "Ella", "list-percy": "Percy"]
    static let calendars = ["cal-home", "cal-ella", "cal-work", "cal-sam"]

    static func matcher(names: [String] = ["Sam", "Ella", "Percy"]) -> FormWhoMatcher {
        FormWhoMatcher(names: names, tags: tags, calendarIDs: calendars)
    }

    @Test("Who offers Everyone, then the family in order, then any other name a calendar has")
    func choices() {
        let matcher = FormWhoMatcher(names: ["Ella", "sam", " "], tags: Self.tags.merging(["cal-work": "Robin"]) { $1 },
                                     calendarIDs: Self.calendars)
        #expect(matcher.choices == [.everyone, .person("Ella"), .person("sam"), .person("Robin"), .person("Percy")])
    }

    @Test("A calendar with a name is that person's, and one without is everyone's")
    func whoForCalendar() {
        let matcher = Self.matcher(names: ["sam", "Ella"])
        #expect(matcher.who(forCalendar: "cal-sam") == .person("sam"), "The family's spelling of the name is shown.")
        #expect(matcher.who(forCalendar: "cal-ella") == .person("Ella"))
        #expect(matcher.who(forCalendar: "cal-home") == .everyone)
        #expect(matcher.who(forCalendar: "unknown") == .everyone)
        let blank = FormWhoMatcher(names: [], tags: ["cal-home": "  "], calendarIDs: ["cal-home"])
        #expect(blank.who(forCalendar: "cal-home") == .everyone)
    }

    @Test("Choosing a person picks their calendar")
    func personPicksCalendar() {
        let matcher = Self.matcher()
        #expect(matcher.calendar(for: .person("Sam"), current: "cal-home") == "cal-sam")
        #expect(matcher.calendar(for: .person("Ella"), current: "cal-sam") == "cal-ella")
    }

    @Test("A person with no calendar here picks nothing, so the form keeps the one it has")
    func personWithoutCalendar() {
        let matcher = Self.matcher()
        // Percy's name is on a Reminders list, not on a calendar the event form offers.
        #expect(matcher.calendar(for: .person("Percy"), current: "cal-home") == nil)
        #expect(matcher.calendar(for: .person("Robin"), current: "cal-home") == nil)
    }

    @Test("Everyone keeps a calendar that is no one's, then takes the default, then the first that is no one's")
    func everyonePicksUntagged() {
        let matcher = Self.matcher()
        #expect(matcher.calendar(for: .everyone, current: "cal-work") == "cal-work")
        #expect(matcher.calendar(for: .everyone, current: "cal-sam", preferred: "cal-work") == "cal-work")
        #expect(matcher.calendar(for: .everyone, current: "cal-sam", preferred: "cal-ella") == "cal-home",
                "A default that is someone's is not everyone's.")
        #expect(matcher.calendar(for: .everyone, current: "cal-sam") == "cal-home")
        let allTagged = FormWhoMatcher(names: [], tags: Self.tags, calendarIDs: ["cal-sam", "cal-ella"])
        #expect(allTagged.calendar(for: .everyone, current: "cal-sam") == nil)
    }

    @Test("A name matches whatever its case")
    func caseInsensitive() {
        let lower = FormWhoMatcher(names: ["Sam"], tags: ["cal-sam": "sam"], calendarIDs: ["cal-sam", "cal-home"])
        #expect(lower.choices == [.everyone, .person("Sam")])
        #expect(lower.calendar(for: .person("Sam"), current: "cal-home") == "cal-sam")
    }

    @Test("A name given to the form is the family's spelling, and no name is Everyone")
    func whoNamed() {
        let matcher = Self.matcher()
        #expect(matcher.who(named: "ella ") == .person("Ella"))
        #expect(matcher.who(named: "Robin") == .person("Robin"))
        #expect(matcher.who(named: nil) == .everyone)
        #expect(matcher.who(named: "") == .everyone)
    }

    @Test("The footer says the person has no calendar or list, and where it stays")
    func note() {
        #expect(FormWhoMatcher.note(for: .person("Percy"), reminder: false, stayingIn: "Home")
                == "Percy has no calendar of their own, so the event stays in Home. Choose whose each calendar is in Settings, People and invites.")
        #expect(FormWhoMatcher.note(for: .person("Sam"), reminder: true, stayingIn: "House jobs")
                == "Sam has no list of their own, so the reminder stays in House jobs. Choose whose each list is in Settings, People and invites.")
        #expect(FormWhoMatcher.note(for: .everyone, reminder: false, stayingIn: "Sam's calendar")
                == "Every calendar here is someone's, so the event stays in Sam's calendar.")
    }

    @Test("Choosing a calendar and then its owner keeps that calendar")
    func roundTrip() {
        let matcher = Self.matcher()
        for id in Self.calendars {
            #expect(matcher.calendar(for: matcher.who(forCalendar: id), current: id) == id)
        }
    }
}
