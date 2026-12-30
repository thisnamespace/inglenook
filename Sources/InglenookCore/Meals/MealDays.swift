import Foundation

/// Days as the meal plan keeps them: "2027-01-04". Plain text sorts in date order and survives a
/// change of time zone, where a moment would not.
public enum MealDay {
    public static func stamp(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        func two(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }
        let year = String(parts.year ?? 0)
        return String(repeating: "0", count: max(0, 4 - year.count)) + year + "-" + two(parts.month ?? 0) + "-" + two(parts.day ?? 0)
    }

    /// The start of the day a stamp names, or nil if it isn't a day.
    public static func date(_ stamp: String, calendar: Calendar) -> Date? {
        let parts = stamp.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, stamp.count == 10 else { return nil }
        let wanted = DateComponents(year: parts[0], month: parts[1], day: parts[2])
        guard let date = calendar.date(from: wanted), self.stamp(date, calendar: calendar) == stamp else { return nil }
        return date
    }

    /// The seven days of the week holding `date`, starting on the calendar's first weekday, moved
    /// on or back by whole weeks.
    public static func week(of date: Date, offset: Int = 0, calendar: Calendar) -> [String] {
        let start = calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
        return (0..<7).compactMap { day in
            calendar.date(byAdding: .day, value: day + offset * 7, to: start).map { stamp($0, calendar: calendar) }
        }
    }
}

/// One line about a meal, for Today: "Dinner", "Cottage pie", and who it is shared with.
public struct MealLine: Sendable, Hashable, Identifiable {
    public var slot: MealSlot
    public var title: String
    /// True when the shared mark shows beside it.
    public var shared: Bool
    /// Who it is with, for the line under the title and for VoiceOver: "With everyone", "With Sam",
    /// "With Sam and Robin", or "For Alex and Jo" when no one person's meals are being shown.
    public var with: String?
    public var dishID: UUID
    /// True when someone eating it has an allergy and the check found something, or the dish has
    /// no recipe to check for one of the 14: the "Check for allergies" mark on Today, the Board
    /// and the week. An ingredient the check doesn't know, or an allergy outside the 14, is a
    /// quiet line inside the dish instead.
    public var checkAllergies: Bool
    /// "Uses Sunday's roast chicken", under the dish, with Use what we have on. Never copied outside the lock.
    public var uses: String?

    public var id: UUID { dishID }

    public init(slot: MealSlot, title: String, shared: Bool, with: String?, dishID: UUID, checkAllergies: Bool = false,
                uses: String? = nil) {
        self.slot = slot
        self.title = title
        self.shared = shared
        self.with = with
        self.dishID = dishID
        self.checkAllergies = checkAllergies
        self.uses = uses
    }

    /// As VoiceOver reads the row: "Dinner: Cottage pie, shared with everyone".
    public var spoken: String {
        var text = "\(slot.label): \(title)"
        if let with {
            let lower = with.prefix(1).lowercased() + with.dropFirst()
            // "With Sam" is one person's view, where sharing is the point; "For Sam and Robin" already says it.
            text += with.hasPrefix("With") ? ", shared \(lower)" : ", \(lower)"
        }
        if let uses { text += ". \(uses)" }
        return checkAllergies ? text + ". Check for allergies" : text
    }
}

extension MealBook {
    /// The day's meals as Today shows them. With a person, their own meals and who each is shared
    /// with; with none, every dish and who it is for.
    public func lines(on day: String, for person: UUID?, people: [FamilyProfile], now: Date = Date(), calendar: Calendar = .current) -> [MealLine] {
        let today = pantry.isOn ? MealDay.stamp(now, calendar: calendar) : ""
        let names = Dictionary(people.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        let everyone = Set(people.map(\.id))

        func list(_ ids: [UUID]) -> String? {
            let known = ids.compactMap { names[$0] }
            switch known.count {
            case 0: return nil
            case 1: return known[0]
            default: return known.dropLast().joined(separator: ", ") + " and " + (known.last ?? "")
            }
        }

        if let person {
            return plan.meals(for: person, on: day).map { meal in
                let others = Set(meal.sharedWith)
                // Everyone else in the family is at the table.
                let all = everyone.count > 2 && others == everyone.subtracting([person])
                let with = all ? "With everyone" : list(meal.sharedWith).map { "With \($0)" }
                let dish = plan.dish(meal.dishID)
                let flagged = dish.map { MealCheck.isSerious($0, in: self, people: people) } ?? false
                return MealLine(slot: meal.slot, title: meal.title, shared: meal.isShared, with: with, dishID: meal.dishID,
                                checkAllergies: flagged, uses: dish.flatMap { usesLine(for: $0, on: day, today: today, people: people) })
            }
        }
        return plan.meals(on: day).flatMap { meal in
            meal.dishes.map { dish in
                let eaters = Set(dish.eaters)
                let all = !everyone.isEmpty && eaters == everyone
                let with = all && everyone.count > 1 ? "For everyone" : list(dish.eaters).map { "For \($0)" }
                return MealLine(slot: meal.slot, title: dish.title, shared: dish.isShared, with: with, dishID: dish.id,
                                checkAllergies: MealCheck.isSerious(dish, in: self, people: people),
                                uses: usesLine(for: dish, on: day, today: today, people: people))
            }
        }
    }

    /// Copies one week's meals onto another, replacing what was planned there. Anyone now somewhere else
    /// on those days is left off the family's dishes.
    public mutating func repeatWeek(from source: [String], onto target: [String], calendar: Calendar = .current) {
        let copies = plan.repeating(days: source, onto: target)
        for day in target { for slot in MealSlot.allCases { plan.set([], on: day, at: slot) } }
        for meal in copies { plan.set(meal.dishes, on: meal.day, at: meal.slot) }
        takeOffFamilyDishes(eatsElsewhere, days: target, calendar: calendar)
    }

    /// True when a dish on the plan, or the tracking settings, name this person.
    public func mentions(person: UUID) -> Bool {
        tracking.has(person: person) || pantry.lunches.place(of: person) != nil || eatsElsewhere.contains { $0.person == person } || plan.meals.contains { meal in meal.dishes.contains { $0.eaters.contains(person) } }
    }

    /// Takes someone who no longer has a profile off every dish, and forgets them as this device's person.
    public mutating func forget(person: UUID) {
        if thisPerson == person { thisPerson = nil }
        tracking.forget(person: person)
        eatsElsewhere.removeAll { $0.person == person }
        pantry.lunches.forget(person)
        for meal in plan.meals {
            let dishes: [Dish] = meal.dishes.compactMap { dish in
                guard dish.eaters.contains(person) else { return dish }
                var copy = dish
                copy.eaters.removeAll { $0 == person }
                copy.portions[person] = nil
                copy.swaps = copy.swaps.compactMap { swap in
                    var kept = swap
                    kept.eaters.removeAll { $0 == person }
                    return kept.eaters.isEmpty ? nil : kept
                }
                // A dish only they were having goes with them.
                return copy.eaters.isEmpty ? nil : copy
            }
            if dishes != meal.dishes { plan.set(dishes, on: meal.day, at: meal.slot) }
        }
    }
}
