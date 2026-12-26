import Foundation
import Testing
@testable import InglenookCore

/// The morning briefing as it is rebuilt while Inglenook is closed: chores due and the evening's
/// meal at the level allowed outside the lock, and never "Nothing on" from something read long ago.
@Suite("Briefing when Inglenook is closed")
struct BriefingWhenClosedTests {
    var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    func date(_ text: String) -> Date {
        ISO8601DateFormatter().date(from: text)!
    }

    /// Tuesday 8 December 2026, and the morning notification at 07:00.
    var day: Date { date("2026-12-08T00:00:00Z") }
    var morning: Date { date("2026-12-08T07:00:00Z") }

    var swimming: FamilyEvent {
        FamilyEvent(id: "a", title: "Swimming", start: date("2026-12-08T17:00:00Z"), end: date("2026-12-08T18:00:00Z"),
                    calendarID: "c", person: "Ella")
    }

    var chores: [FamilyReminder] {
        [
            FamilyReminder(id: "1", title: "Bins out", due: date("2026-12-08T00:00:00Z"), listID: "l", person: "Sam", repeats: .weekly),
            FamilyReminder(id: "2", title: "Feed the fish", due: date("2026-12-07T00:00:00Z"), listID: "l", repeats: .daily),
            // Not a chore: it doesn't repeat.
            FamilyReminder(id: "3", title: "Post the parcel", due: date("2026-12-08T00:00:00Z"), listID: "l"),
            // Due later in the week.
            FamilyReminder(id: "4", title: "Water the plants", due: date("2026-12-10T00:00:00Z"), listID: "l", repeats: .weekly),
            // Already done.
            FamilyReminder(id: "5", title: "Hoover", due: date("2026-12-08T00:00:00Z"), listID: "l", repeats: .weekly, isDone: true)
        ]
    }

    var meals: LockScreenMeals {
        LockScreenMeals(person: "Sam", items: [
            LockScreenMeal(day: "2026-12-08", slot: .breakfast, title: "Porridge"),
            LockScreenMeal(day: "2026-12-08", slot: .dinner, title: "Cottage pie", shared: true),
            LockScreenMeal(day: "2026-12-09", slot: .dinner, title: "Fish pie")
        ])
    }

    @Test func detailsSaysTheChoresDueAndTonightsMeal() throws {
        let briefing = try #require(BriefingBuilder.build(for: day, events: [swimming], level: .details, calendar: utc,
                                                          chores: chores, meals: meals, readAt: morning, shownAt: morning))
        #expect(briefing.lines == [
            "17:00 Swimming (Ella)",
            "Chores due: Feed the fish, Bins out (Sam)",
            "Tonight's meal: Cottage pie"
        ])
    }

    @Test func summarySaysOnlyCounts() throws {
        let counted = LockScreenMeals(counts: ["2026-12-08": .init(planned: 2, shared: 1)])
        let briefing = try #require(BriefingBuilder.build(for: day, events: [swimming], level: .summary, calendar: utc,
                                                          chores: chores, meals: counted))
        #expect(briefing.lines == ["1 event, the first at 17:00", "2 chores due", "2 meals planned, 1 shared"])
        for secret in ["Bins", "Feed", "Sam", "Cottage", "Swimming", "Ella"] {
            #expect(!briefing.spoken.contains(secret))
        }
    }

    /// A meal is a title, so a file somehow holding meals at Counts only still says no name.
    @Test func summaryNeverNamesAMeal() throws {
        let briefing = try #require(BriefingBuilder.build(for: day, events: [], level: .summary, calendar: utc, meals: meals))
        #expect(!briefing.spoken.contains("Cottage"))
    }

    /// Someone else's dinner isn't this device's evening meal.
    @Test func anotherPersonsDinnerIsNotSaid() throws {
        let theirs = LockScreenMeals(person: "Sam", items: [
            LockScreenMeal(day: "2026-12-08", slot: .dinner, person: "Ella", title: "Fish fingers")
        ])
        let briefing = try #require(BriefingBuilder.build(for: day, events: [], level: .details, calendar: utc, meals: theirs))
        #expect(!briefing.spoken.contains("Fish fingers"))
        let mine = LockScreenMeals(person: "Sam", items: [
            LockScreenMeal(day: "2026-12-08", slot: .dinner, person: "Sam", title: "Pasta bake")
        ])
        let own = try #require(BriefingBuilder.build(for: day, events: [], level: .details, calendar: utc, meals: mine))
        #expect(own.lines.contains("Tonight's meal: Pasta bake"))
    }

    /// Reminders on in Inglenook but refused by iOS: said, never taken as no chores due.
    @Test func unreadableRemindersAreSaid() throws {
        let briefing = try #require(BriefingBuilder.build(for: day, events: [swimming], level: .details, calendar: utc,
                                                          chores: [], remindersReadable: false))
        #expect(briefing.lines.contains(BriefingBuilder.remindersUnreadableLine))
        // With Reminders off in Inglenook, chores aren't mentioned at all.
        let off = try #require(BriefingBuilder.build(for: day, events: [swimming], level: .details, calendar: utc,
                                                     remindersReadable: false))
        #expect(!off.lines.contains(BriefingBuilder.remindersUnreadableLine))
    }

    /// Read days before it is shown: never "Nothing on", and it says when it was read.
    @Test func oldDataIsNeverNothingOn() throws {
        let readAt = date("2026-12-05T18:30:00Z")
        for level in [BriefingLevel.summary, .details] {
            let briefing = try #require(BriefingBuilder.build(for: day, events: [], level: level, calendar: utc,
                                                              readAt: readAt, shownAt: morning))
            #expect(!briefing.lines.contains("Nothing on."))
            #expect(briefing.lines == [
                "Nothing was on when Inglenook last read your calendars, on Saturday 5 December at 18:30. Open Inglenook to check."
            ])
        }
    }

    @Test func oldEventsSayWhenTheyWereRead() throws {
        let readAt = date("2026-12-05T18:30:00Z")
        let briefing = try #require(BriefingBuilder.build(for: day, events: [swimming], level: .details, calendar: utc,
                                                          readAt: readAt, shownAt: morning))
        #expect(briefing.lines.last == "From what Inglenook last read, on Saturday 5 December at 18:30. Open Inglenook to see any changes.")
    }

    /// Read the evening before is fresh enough: "Nothing on" stands.
    @Test func lastNightIsFresh() throws {
        let briefing = try #require(BriefingBuilder.build(for: day, events: [], level: .details, calendar: utc,
                                                          readAt: date("2026-12-07T21:00:00Z"), shownAt: morning))
        #expect(briefing.lines == ["Nothing on."])
    }

    /// Calendars refused and the data old: says it can't read them, and still never "Nothing on".
    @Test func unreadableAndOld() throws {
        let briefing = try #require(BriefingBuilder.build(for: day, events: [], level: .summary, calendar: utc, calendarsReadable: false,
                                                          readAt: date("2026-12-01T09:00:00Z"), shownAt: morning))
        #expect(briefing.lines.first == BriefingBuilder.unreadableLine)
        #expect(!briefing.body.contains("Nothing on"))
    }
}
