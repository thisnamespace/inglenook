#if DEBUG
import Foundation
import InglenookCore

/// The top of Home, the day's rows and what Home learned, for looking at them (rule 7: all invented). Beside
/// "-InglenookSeedBoard" and "-InglenookHomeCalm":
/// - "-InglenookSeedHomeDay": Ella's school with a kit and a form, swimming Robin takes Percy to, and fish pie for
///   dinner with others saved to swap it for, the bins to put out, and rain from nine. In the morning it is half an hour
///   before leaving. In the evening the day is done, the dentist is first tomorrow, and there are two things from emails.
/// - "-InglenookSeedHomeLearned": the shopping list opened at this time of the week for four weeks, so Home puts it in
///   front as it opens and says so, with the switch at Learn and show me. "-InglenookSeedHomeAsks" beside it is the same with the switch at Ask me.
enum HomeDaySeed {
    private static let arguments = ProcessInfo.processInfo.arguments
    static let isOn = BoardSeed.isOn && arguments.contains("-InglenookSeedHomeDay")
    static let hasLearned = BoardSeed.isOn && arguments.contains("-InglenookSeedHomeLearned")

    static func vault(_ fresh: Vault, now: Date) -> Vault {
        var vault = fresh
        if isOn {
            let robin = FamilyProfile(name: "Robin")
            vault.profiles.people.append(robin)
            vault.personTags["seed-robin"] = "Robin"
            // Ella is at school here.
            if let ella = vault.profiles.people.firstIndex(where: { $0.name == "Ella" }) { vault.profiles.people[ella].stage = .child }
            vault.profiles.owner = vault.profiles.people.first { $0.name == "Sam" }?.id
            // Where a thing from an email opens.
            if HomeShot.isEvening { vault.policy.set(Grant(access: .read), for: .capture) }
            let day = MealDay.stamp(now, calendar: .current)
            for (title, food) in [("Fish pie", "400 g fish"), ("Tomato pasta", "400 g pasta"), ("Bean chilli", "2 tins beans")] {
                let recipe = Recipe(title: title, serves: 4, ingredients: [food].compactMap(IngredientParser.ingredient(from:)))
                _ = try? vault.meals.save(recipe)
                if title == "Fish pie" {
                    vault.meals.plan.set([Dish(recipeID: recipe.id, title: title, eaters: vault.profiles.people.map(\.id))], on: day, at: .dinner)
                }
            }
        }
        if hasLearned {
            _ = vault.meals.list.add(["Milk", "Bread"], reason: .added(by: nil), at: now)
            if let time = HomeTime(now, moment: HomeShot.moment ?? .day, calendar: .current) {
                for back in [4, 3, 2, 1] {
                    guard let then = Calendar.current.date(byAdding: .day, value: -7 * back, to: now) else { continue }
                    vault.homeHabits.opened(.part(.shopping), at: time, now: then, calendar: .current)
                }
            }
            vault.policy.learning.set(arguments.contains("-InglenookSeedHomeAsks") ? .askMe : .learnAndShow, for: .home)
        }
        return vault
    }

    /// A time on the seeded day, or on a day after it.
    private static func at(_ now: Date, _ hour: Int, _ minute: Int = 0, days: Int = 0) -> Date {
        let day = Calendar.current.date(byAdding: .day, value: days, to: Calendar.current.startOfDay(for: now)) ?? now
        return Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
    }

    static func events(now: Date) -> [FamilyEvent] {
        let school = FamilyEvent(id: "seed-school", title: "School", start: at(now, 8, 45), end: at(now, 15, 15), calendarID: "seed-ella", calendarTitle: "Ella",
                                 notes: "Bring: PE kit\nSign: form", person: "Ella")
        var swim = FamilyEvent(id: "seed-swim", title: "Swimming", start: at(now, 16), end: at(now, 16, 45), calendarID: "seed-percy", calendarTitle: "Percy",
                               person: "Percy")
        swim.copies = [CalendarCopy(of: swim), CalendarCopy(id: "seed-swim-robin", calendarID: "seed-robin", calendarTitle: "Robin", person: "Robin")]
        return [school, swim, FamilyEvent(id: "seed-dentist", title: "Dentist", start: at(now, 9, 10, days: 1), end: at(now, 9, 40, days: 1),
                                          calendarID: "seed-percy", calendarTitle: "Percy", person: "Percy")]
    }

    static func leaveBy(now: Date) -> [String: Date] {
        ["seed-school": at(now, 8, 20), "seed-dentist": at(now, 8, 45, days: 1)]
    }

    /// The one job of the day.
    static func reminders(now: Date) -> [FamilyReminder] {
        [FamilyReminder(id: "seed-bins", title: "Bins out tonight", due: at(now, 0), listID: "seed-family", listTitle: "Home", repeats: .fortnightly)]
    }

    /// What two emails had in them, for the evening.
    static func fromEmails(now: Date) -> [EmailThing] {
        guard isOn, HomeShot.isEvening else { return [] }
        let show = CaptureDraft(kind: .event, title: "Ballet show", start: at(now, 14, days: 8), end: at(now, 15, 30, days: 8), isAllDay: false, person: nil,
                                line: "The ballet show is at 14:00.")
        let form = CaptureDraft(kind: .reminder, title: "Return the trip form", start: at(now, 0, days: 6), end: at(now, 0, days: 6), isAllDay: true, person: nil,
                                line: "Please return the trip form.")
        let read = [("Ballet show", show), ("The trip", form)].compactMap { subject, draft in
            (try? SavedEmail.read(text: draft.line, subject: subject, sender: "Riverside School <office@riverside-school.example.com>", now: now).get())
                .map { EmailThing(draft, in: $0) }
        }
        return read
    }

    /// 4° and dry first thing, with rain from nine until three.
    static func weather(now: Date) -> WeatherDay {
        var day = WeatherDay(date: Calendar.current.startOfDay(for: now), symbol: "cloud.rain", words: "Rain", high: 8, low: 3, rainChance: 0.7)
        day.hours = (6...22).map { hour in
            WeatherHour(start: at(now, hour), degrees: hour < 9 ? 4 : hour < 18 ? 8 : 5, rainChance: (9..<15).contains(hour) ? 0.8 : 0.1)
        }
        return day
    }
}
#endif
