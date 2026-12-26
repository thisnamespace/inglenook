import Foundation

/// Someone who eats somewhere else on the same days each week (Michael, 26 Dec 2026): a child who has
/// lunch at nursery on Mondays and Tuesdays. The family meal is then planned, portioned and shopped for
/// without them, and the week says where they are. Entered by the family, listed in Settings, Meals to
/// change or delete (rule 6), and shown to no brain.
public struct EatsElsewhere: Codable, Sendable, Hashable, Identifiable {
    public static let maxPlaceLength = 40
    public static let most = 40

    public var id: UUID
    /// A profile (`FamilyProfile.id`).
    public var person: UUID
    /// Where, as the family says it: "nursery", "school", "Gran's".
    public private(set) var place: String
    /// Calendar weekdays: 1 is Sunday, 7 is Saturday.
    public private(set) var weekdays: Set<Int>
    public var slots: Set<MealSlot>

    public init(id: UUID = UUID(), person: UUID, place: String, weekdays: Set<Int>, slots: Set<MealSlot>) {
        self.id = id
        self.person = person
        self.place = Self.cleaned(place)
        self.weekdays = weekdays.filter { (1...7).contains($0) }
        self.slots = slots
    }

    enum CodingKeys: String, CodingKey { case id, person, place, weekdays, slots }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(UUID.self, forKey: .id), person: try c.decode(UUID.self, forKey: .person),
                  place: try c.decodeIfPresent(String.self, forKey: .place) ?? "",
                  weekdays: try c.decodeIfPresent(Set<Int>.self, forKey: .weekdays) ?? [],
                  slots: try c.decodeIfPresent(Set<MealSlot>.self, forKey: .slots) ?? [])
    }

    static func cleaned(_ text: String) -> String {
        String(MealText.oneLine(text).prefix(maxPlaceLength)).trimmingCharacters(in: .whitespaces)
    }

    /// Something to go by: a day and a meal.
    public var isComplete: Bool { !weekdays.isEmpty && !slots.isEmpty }

    /// The place, or plain words when none was typed.
    public var whereTo: String { place.isEmpty ? "eating elsewhere" : "at \(place)" }

    func covers(_ day: String, _ slot: MealSlot, calendar: Calendar) -> Bool {
        guard slots.contains(slot), let date = MealDay.date(day, calendar: calendar) else { return false }
        return weekdays.contains(calendar.component(.weekday, from: date))
    }
}

/// "Lunch: Pip is at nursery", for the week of meals.
public struct ElsewhereLine: Sendable, Hashable, Identifiable {
    public var slot: MealSlot
    public var text: String
    public var id: String { slot.rawValue }
}

extension MealBook {
    /// Who usually eats somewhere else at this meal, whatever is planned.
    public func elsewhere(on day: String, at slot: MealSlot, calendar: Calendar) -> [EatsElsewhere] {
        var seen = Set<UUID>()
        return eatsElsewhere.filter { $0.covers(day, slot, calendar: calendar) && seen.insert($0.person).inserted }
    }

    /// Who a new dish starts with: everyone not already eating something else at this meal and not
    /// usually somewhere else for it. Anyone can still be added by hand.
    public func usualEaters(on day: String, at slot: MealSlot, people: [UUID], calendar: Calendar) -> [UUID] {
        let taken = plan.meal(on: day, at: slot)?.eaters ?? []
        let away = Set(elsewhere(on: day, at: slot, calendar: calendar).map(\.person))
        return people.filter { !taken.contains($0) && !away.contains($0) }
    }

    /// The day's lines about who is somewhere else, breakfast first. Someone put on a dish at that meal
    /// after all is left out: they are eating at home.
    public func elsewhereLines(on day: String, people: [FamilyProfile], calendar: Calendar) -> [ElsewhereLine] {
        let names = Dictionary(people.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        return MealSlot.allCases.compactMap { slot in
            let eating = plan.meal(on: day, at: slot)?.eaters ?? []
            let away = elsewhere(on: day, at: slot, calendar: calendar).filter { names[$0.person] != nil && !eating.contains($0.person) }
            guard !away.isEmpty else { return nil }
            let words = away.map { "\(names[$0.person] ?? "") is \($0.whereTo)" }
            let list = words.count == 1 ? words[0] : words.dropLast().joined(separator: ", ") + " and " + (words.last ?? "")
            return ElsewhereLine(slot: slot, text: "\(slot.label): \(list)")
        }
    }

    /// Adds or changes one, and takes the person off the family dishes already planned for those meals
    /// from `today` on. A dish only they are having stays: it is theirs to take, such as a packed lunch.
    public mutating func setElsewhere(_ entry: EatsElsewhere, today: String, calendar: Calendar) {
        if let index = eatsElsewhere.firstIndex(where: { $0.id == entry.id }) {
            eatsElsewhere[index] = entry
        } else {
            guard eatsElsewhere.count < EatsElsewhere.most else { return }
            eatsElsewhere.append(entry)
        }
        takeOffFamilyDishes([entry], days: plan.meals.map(\.day).filter { $0 >= today }, calendar: calendar)
    }

    /// Takes people who are somewhere else off the shared dishes on these days.
    mutating func takeOffFamilyDishes(_ entries: [EatsElsewhere], days: [String], calendar: Calendar) {
        let days = Set(days)
        for meal in plan.meals where days.contains(meal.day) {
            let away = Set(entries.filter { $0.covers(meal.day, meal.slot, calendar: calendar) }.map(\.person))
            guard !away.isEmpty else { continue }
            let dishes = meal.dishes.map { dish -> Dish in
                // Theirs alone, or theirs and another who is out too: nobody at home is having it.
                guard !Set(dish.eaters).isSubset(of: away) else { return dish }
                var copy = dish
                copy.eaters.removeAll { away.contains($0) }
                for person in away { copy.portions[person] = nil }
                copy.swaps = copy.swaps.compactMap { swap in
                    var kept = swap
                    kept.eaters.removeAll { away.contains($0) }
                    return kept.eaters.isEmpty ? nil : kept
                }
                return copy
            }
            if dishes != meal.dishes { plan.set(dishes, on: meal.day, at: meal.slot) }
        }
    }
}
