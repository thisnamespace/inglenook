#if DEBUG
import Foundation
import InglenookCore

/// Invented days that matter, for looking at what is done with them: "-InglenookSeedDays" beside
/// "-InglenookUITestMode -InglenookSeedToday". Only in the throwaway vault a UI test runs with (rule 7). With
/// "-InglenookSeedMail days" the pretend mailbox has the two emails they are about: a dress-up day at a class that
/// is in the calendar already, and a visit whose time has changed. "-InglenookOpenSettings evenings" opens on when
/// the phone goes quiet.
enum DaysSeed {
    static var isOn: Bool { ProcessInfo.processInfo.arguments.contains("-InglenookSeedDays") }

    /// Calendars at Read and write, so what each screen offers is there.
    static func vault(_ fresh: Vault, now: Date = Date()) -> Vault {
        var vault = fresh
        vault.policy.set(Grant(access: .readWrite), for: .calendar)
        // A clinic visit that is Only me, which the family sees as Doctor.
        vault.onlyMe.calendars.insert("seed-private")
        vault.daysThatMatter.familyCalendar = "seed-family"
        vault.daysThatMatter.covers.set(cover("seed-clinic", copy: "seed-doctor", at(2, 11, now: now)))
        // Quiet from 20:00 on this phone, with the line about tomorrow and one check-in after that.
        vault.briefing.level = .details
        vault.daysThatMatter.evening = EveningSettings(quietFrom: 20 * 60, mayCome: .bigTomorrow, tomorrowAt: 19 * 60 + 30, readsTomorrow: true)
        vault.checkIns = [CheckIn(id: "seed-bins", subject: .own(question: "Are the bins out?"), start: 20 * 60 + 30, lastAsk: 21 * 60, created: now)]
        // Two children and a babysitter this evening.
        var juno = FamilyProfile(name: "Juno", stage: .child, birthMonth: 5, birthYear: 2020, allergies: [ProfileTag(text: "nuts")],
                                 likes: [ProfileTag(text: "dinosaurs")], dislikes: [ProfileTag(text: "the dark")])
        juno.food = [ProfileTag(text: "vegetarian")]
        let ella = FamilyProfile(name: "Ella", stage: .child)
        vault.profiles.people = [juno, ella]
        vault.daysThatMatter.sitter.set(SitterNotes(bedtime: "19:30, bath and two stories, night light on", meals: "Tea at 17:00, milk at 18:30"), for: juno.id)
        if let call = SitterCall(name: "Robin", number: "07700 900123") { vault.daysThatMatter.sitter.add(call) }
        let sitter = Visitor(name: "Ottilie", kind: .babysitter)
        vault.visitors = VisitorBook(people: [sitter], visits: [Visit(visitorID: sitter.id, day: MealDay.stamp(now, calendar: .current), arrives: 18 * 60)])
        return vault
    }

    static func at(_ day: Int, _ hour: Int, _ minute: Int = 0, now: Date = Date()) -> Date {
        let calendar = Calendar.current
        let date = calendar.date(byAdding: .day, value: day, to: calendar.startOfDay(for: now)) ?? now
        return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: date) ?? date
    }

    static func cover(_ event: String, copy: String, _ start: Date) -> FamilyCover {
        FamilyCover(event: event, eventCalendar: "seed-private", copy: copy, calendar: "seed-family", words: "Doctor", start: start,
                    end: start.addingTimeInterval(1800), isAllDay: false)
    }

    static func events(now: Date) -> [FamilyEvent] {
        [
            FamilyEvent(id: "seed-clinic", title: "Fertility clinic", start: at(2, 11, now: now), end: at(2, 11, 30, now: now), calendarID: "seed-private",
                        calendarTitle: "Private", location: "Mill Lane Clinic", notes: "Ask about the results"),
            FamilyEvent(id: "seed-doctor", title: "Doctor", start: at(2, 11, now: now), end: at(2, 11, 30, now: now), calendarID: "seed-family",
                        calendarTitle: "Home"),
            FamilyEvent(id: "seed-swim", title: "Swimming", start: at(0, 17, now: now), end: at(0, 18, now: now), calendarID: "seed-sam",
                        calendarTitle: "Sam's calendar", location: "Leisure centre", notes: "Bring: towel, goggles\nPay: £2", person: "Sam"),
            FamilyEvent(id: "seed-ballet", title: "Ballet", start: at(1, 16, now: now), end: at(1, 17, now: now), calendarID: "seed-family",
                        calendarTitle: "Home", location: "Church hall"),
            FamilyEvent(id: "seed-museum", title: "Science Museum", start: at(3, 10, now: now), end: at(3, 12, now: now), calendarID: "seed-family",
                        calendarTitle: "Home", location: "Science Museum", notes: "Be there by 09:45"),
            FamilyEvent(id: "seed-book", title: "World Book Day", start: at(9, 0, now: now), end: at(9, 23, 59, now: now), isAllDay: true,
                        calendarID: "seed-family", calendarTitle: "Home")
        ]
    }
}
#endif
