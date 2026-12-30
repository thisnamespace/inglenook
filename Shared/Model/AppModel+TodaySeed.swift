import Foundation
import InglenookCore

#if DEBUG
/// Invented events for looking at Today in test mode, where no calendar is read. Only with
/// "-InglenookUITestMode -InglenookSeedToday", in the throwaway vault a UI test runs with
/// (rule 7). They are held in memory as read events are, and never written anywhere.
///
/// "-InglenookTodayDay 2" opens Today on the day two after today (any whole number: 9 is in the
/// week after next, -3 three days ago), and "-InglenookOpenEvent" opens the first event with
/// notes on the day on show, since a screenshot can't tap. "-InglenookOpenEventForm new" opens
/// the form for a new event on the day on show, and "-InglenookOpenEventForm edit" opens it on
/// the event "-InglenookOpenEvent" would open.
enum TodaySeed {
    private static var arguments: [String] { ProcessInfo.processInfo.arguments }

    static var isOn: Bool { arguments.contains("-InglenookSeedToday") }
    static var opensEvent: Bool { arguments.contains("-InglenookOpenEvent") }
    /// "-InglenookOpenGoToDate" opens Today's Go to date calendar.
    static var opensGoToDate: Bool { arguments.contains("-InglenookOpenGoToDate") }

    /// How many days after today to show, from "-InglenookTodayDay".
    static var dayOffset: Int? {
        guard let flag = arguments.firstIndex(of: "-InglenookTodayDay"), flag + 1 < arguments.count,
              let offset = Int(arguments[flag + 1]), (-3660...3660).contains(offset) else { return nil }
        return offset
    }

    /// "new" or "edit", from "-InglenookOpenEventForm".
    static var opensForm: String? {
        guard let flag = arguments.firstIndex(of: "-InglenookOpenEventForm"), flag + 1 < arguments.count,
              ["new", "edit"].contains(arguments[flag + 1]) else { return nil }
        return arguments[flag + 1]
    }

    /// The calendars the form offers, in place of the device's: the ones the seeded events are in.
    static var calendars: [DeviceSources.CalendarInfo] {
        let family: [DeviceSources.CalendarInfo] = [.init(id: "seed-family", title: "Home", account: "Seed"),
         .init(id: "seed-ella", title: "Ella's calendar", account: "Seed"),
         .init(id: "seed-percy", title: "Percy's calendar", account: "Seed"),
         .init(id: "seed-sam", title: "Sam's calendar", account: "Seed")]
        return DaysSeed.isOn ? family + [DeviceSources.CalendarInfo(id: "seed-private", title: "Private", account: "Seed")] : family
    }

    /// The piano lesson is weekly, so the form on it says what a change does to the others.
    static func repeats(_ id: String) -> Bool { id == "seed-piano" }

    /// Calendars set to Read, and three invented people, so the rows show whose each event is.
    static func vault(_ fresh: Vault) -> Vault {
        var vault = fresh
        var grant = vault.policy.grant(for: .calendar)
        grant.access = .read
        vault.policy.set(grant, for: .calendar)
        vault.personTags = ["seed-sam": "Sam", "seed-ella": "Ella", "seed-percy": "Percy"]
        return DaysSeed.isOn ? DaysSeed.vault(vault) : vault
    }

    static func events(now: Date, calendar: Calendar = .current) -> [FamilyEvent] {
        if DaysSeed.isOn { return DaysSeed.events(now: now) }
        let today = calendar.startOfDay(for: now)
        func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            let start = calendar.date(byAdding: .day, value: day, to: today) ?? today
            return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: start) ?? start
        }
        func event(_ id: String, _ title: String, day: Int, from: (Int, Int), to: (Int, Int), who: String? = nil,
                   place: String? = nil, notes: String? = nil) -> FamilyEvent {
            FamilyEvent(id: "seed-\(id)", title: title, start: at(day, from.0, from.1), end: at(day, to.0, to.1),
                        calendarID: who.map { "seed-\($0.lowercased())" } ?? "seed-family",
                        calendarTitle: who.map { "\($0)'s calendar" } ?? "Home", location: place, notes: notes, person: who)
        }
        return [
            FamilyEvent(id: "seed-fair", title: "School winter fair", start: at(0, 0), end: at(0, 23, 59), isAllDay: true,
                        calendarID: "seed-family", calendarTitle: "Home"),
            event("swim", "Swimming", day: 0, from: (7, 30), to: (8, 15), who: "Sam", place: "Leisure centre"),
            event("piano", "Piano lesson", day: 0, from: (16, 0), to: (16, 45), who: "Ella", place: "12 Mill Lane",
                  notes: "Bring the grade 2 book and the practice diary.\nUse the side gate: the front bell doesn't work."),
            event("vet", "Vet, Percy's rabbit has her yearly check and her claws clipped", day: 0, from: (16, 30), to: (17, 0),
                  who: "Ella"),
            event("club", "Film club", day: 1, from: (18, 0), to: (20, 0), who: "Percy"),
            event("football", "Football", day: 2, from: (10, 0), to: (11, 30), who: "Sam", place: "Rec ground",
                  notes: "Away kit. Lift home with Robin's dad."),
            event("lunch", "Lunch at Gran's", day: 2, from: (13, 0), to: (15, 0)),
            event("dentist", "Dentist", day: 4, from: (9, 10), to: (9, 40), who: "Percy")
        ]
    }
}
#endif
