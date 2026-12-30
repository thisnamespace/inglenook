#if DEBUG
import Foundation
import InglenookCore

/// The top of Home, the day's rows and what Home learned, for looking at them (rule 7: all invented). Beside
/// "-InglenookSeedBoard" and "-InglenookHomeCalm":
/// - "-InglenookSeedHomeDay": Ella's school with a kit and a form, swimming Robin takes Percy to, and fish pie for
///   dinner with others saved to swap it for. The weather is on, and it is nearly time to leave.
/// - "-InglenookSeedHomeLearned": the shopping list opened at this time of the week for four weeks, so Home puts it in
///   front as it opens and says so. "-InglenookSeedHomeAsks" beside it is the same with the switch at Ask me.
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
            if arguments.contains("-InglenookSeedHomeAsks") { vault.policy.learning.set(.askMe, for: .home) }
        }
        return vault
    }

    /// On the quarter hour, so the times read as a calendar's do.
    private static func soon(_ minutes: Int, _ now: Date) -> Date {
        let start = Calendar.current.startOfDay(for: now)
        return now.addingTimeInterval(TimeInterval(minutes * 60) - now.timeIntervalSince(start).truncatingRemainder(dividingBy: 900))
    }

    static func events(now: Date) -> [FamilyEvent] {
        let school = FamilyEvent(id: "seed-school", title: "School", start: soon(60, now), end: soon(120, now), calendarID: "seed-ella", calendarTitle: "Ella",
                                 notes: "Bring: PE kit\nSign: form", person: "Ella")
        var swim = FamilyEvent(id: "seed-swim", title: "Swimming", start: soon(180, now), end: soon(225, now), calendarID: "seed-percy", calendarTitle: "Percy",
                               person: "Percy")
        swim.copies = [CalendarCopy(of: swim), CalendarCopy(id: "seed-swim-robin", calendarID: "seed-robin", calendarTitle: "Robin", person: "Robin")]
        let morning = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now)) ?? now
        let dentist = morning.addingTimeInterval(9 * 3_600 + 600)
        return [school, swim, FamilyEvent(id: "seed-dentist", title: "Dentist", start: dentist, end: dentist.addingTimeInterval(1_800),
                                          calendarID: "seed-percy", calendarTitle: "Percy", person: "Percy")]
    }

    static func leaveBy(now: Date = Date()) -> [String: Date] {
        let dentist = events(now: now).first { $0.id == "seed-dentist" }?.start
        return ["seed-school": soon(45, now), "seed-dentist": (dentist ?? now).addingTimeInterval(-25 * 60)]
    }

    static func weather(now: Date = Date()) -> WeatherDay {
        var day = WeatherDay(date: Calendar.current.startOfDay(for: now), symbol: "cloud.rain", words: "Rain", high: 8, low: 3, rainChance: 0.7)
        day.hours = (0..<6).map { WeatherHour(start: soon($0 * 60, now), degrees: 4, rainChance: $0 < 2 ? 0.1 : 0.8) }
        return day
    }
}
#endif
