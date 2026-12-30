#if DEBUG
import Foundation
import InglenookCore

/// Invented days that matter, for looking at what is done with them: "-InglenookSeedDays" beside
/// "-InglenookUITestMode -InglenookSeedToday". Only in the throwaway vault a UI test runs with (rule 7). With
/// "-InglenookSeedMail days" the pretend mailbox has the two emails they are about: a dress-up day at a class that
/// is in the calendar already, and a visit whose time has changed.
enum DaysSeed {
    static var isOn: Bool { ProcessInfo.processInfo.arguments.contains("-InglenookSeedDays") }

    /// Calendars at Read and write, so what each screen offers is there.
    static func vault(_ fresh: Vault, now: Date = Date()) -> Vault {
        var vault = fresh
        vault.policy.set(Grant(access: .readWrite), for: .calendar)
        return vault
    }

    static func at(_ day: Int, _ hour: Int, _ minute: Int = 0, now: Date = Date()) -> Date {
        let calendar = Calendar.current
        let date = calendar.date(byAdding: .day, value: day, to: calendar.startOfDay(for: now)) ?? now
        return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: date) ?? date
    }

    static func events(now: Date) -> [FamilyEvent] {
        [
            FamilyEvent(id: "seed-swim", title: "Swimming", start: at(0, 17, now: now), end: at(0, 18, now: now), calendarID: "seed-sam",
                        calendarTitle: "Sam's calendar", location: "Leisure centre", notes: "Bring: towel, goggles\nPay: £2", person: "Sam"),
            FamilyEvent(id: "seed-ballet", title: "Ballet", start: at(1, 16, now: now), end: at(1, 17, now: now), calendarID: "seed-family",
                        calendarTitle: "Home", location: "Church hall"),
            FamilyEvent(id: "seed-museum", title: "Science Museum", start: at(3, 10, now: now), end: at(3, 12, now: now), calendarID: "seed-family",
                        calendarTitle: "Home", location: "Science Museum", notes: "Be there by 09:45")
        ]
    }
}
#endif
