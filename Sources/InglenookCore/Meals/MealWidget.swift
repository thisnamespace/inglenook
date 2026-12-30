import Foundation

// Meals and groceries, step 4 (docs/plans/meals.md, section 10): meals on the widget. The widget
// can't open the vault, so the next few days' meals are copied into the lock-screen settings, and
// only at Titles, times and names, since a meal's name is a title (rule 10). Each person's meals
// are listed under their name, so a widget set to one person shows theirs, with the shared mark.

/// One meal as it may sit outside the vault. Only ever written at `.details`.
public struct LockScreenMeal: Codable, Sendable, Equatable, Identifiable {
    /// The day, as the plan keeps it: "2027-01-04".
    public var day: String
    public var slot: MealSlot
    /// Whose meal it is, by their profile's name. Nil for a line of the whole family's plan.
    public var person: String?
    /// What they are having, with their swap applied.
    public var title: String
    /// True when someone else is having the same thing, which is what the mark shows.
    public var shared: Bool
    /// "With Sam" or "For Alex and Jo".
    public var with: String?

    public var id: String { [day, slot.rawValue, person ?? "", title].joined(separator: "|") }

    public init(day: String, slot: MealSlot, person: String? = nil, title: String, shared: Bool = false, with: String? = nil) {
        self.day = day
        self.slot = slot
        self.person = person
        self.title = title
        self.shared = shared
        self.with = with
    }
}

/// The meals copied outside the vault, and whose this device is.
public struct LockScreenMeals: Codable, Sendable, Equatable {
    /// The name of the person this device belongs to, from Meals, Recipes and choices. Nil when none is set.
    public var person: String?
    public var items: [LockScreenMeal]
    /// At Counts only: for each day, how many meals are planned and how many of them are shared,
    /// for this device's person or the whole family. No titles and no names. Nil at `.details`.
    public var counts: [String: Count]?

    public struct Count: Codable, Sendable, Equatable {
        public var planned: Int
        public var shared: Int

        public init(planned: Int, shared: Int) {
            self.planned = planned
            self.shared = shared
        }
    }

    public init(person: String? = nil, items: [LockScreenMeal] = [], counts: [String: Count]? = nil) {
        self.person = person
        self.items = items
        self.counts = counts
    }

    enum CodingKeys: String, CodingKey { case person, items, counts }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        person = try c.decodeIfPresent(String.self, forKey: .person)
        items = try c.decodeIfPresent([LockScreenMeal].self, forKey: .items) ?? []
        counts = try? c.decodeIfPresent([String: Count].self, forKey: .counts)
    }
}

extension MealBook {
    /// How many days of meals go outside the vault: today and the two after, so the widget still
    /// has tomorrow's if Inglenook isn't opened for a day.
    public static let lockScreenDays = 3

    /// The meals that may sit outside the vault, or nil when there are none or the briefing is off.
    /// At Titles, times and names, each person's meals; at Counts only, numbers and nothing else.
    public func lockScreenMeals(people: [FamilyProfile], level: BriefingLevel, now: Date, calendar: Calendar) -> LockScreenMeals? {
        guard level != .off else { return nil }
        let owner = thisPerson.flatMap { id in people.first { $0.id == id } }
        var items: [LockScreenMeal] = []
        var counts: [String: LockScreenMeals.Count] = [:]
        for offset in 0..<Self.lockScreenDays {
            guard let date = calendar.date(byAdding: .day, value: offset, to: now) else { continue }
            let day = MealDay.stamp(date, calendar: calendar)
            if level == .summary {
                let lines = lines(on: day, for: owner?.id, people: people)
                if !lines.isEmpty { counts[day] = .init(planned: lines.count, shared: lines.filter(\.shared).count) }
                continue
            }
            for line in lines(on: day, for: nil, people: people) {
                items.append(LockScreenMeal(day: day, slot: line.slot, title: NeverOutside.title(line.title), shared: line.shared, with: line.with))
            }
            for person in people {
                for line in lines(on: day, for: person.id, people: people) {
                    items.append(LockScreenMeal(day: day, slot: line.slot, person: person.name, title: NeverOutside.title(line.title),
                                                shared: line.shared, with: line.with))
                }
            }
        }
        if level == .summary { return counts.isEmpty ? nil : LockScreenMeals(counts: counts) }
        guard !items.isEmpty else { return nil }
        return LockScreenMeals(person: owner?.name, items: items)
    }
}

/// A meal as the widget shows it.
public struct WidgetMeal: Sendable, Equatable, Identifiable {
    public var id: String
    /// "Dinner", or "Tomorrow, breakfast".
    public var label: String
    public var title: String
    public var shared: Bool
    public var with: String?

    public init(id: String, label: String, title: String, shared: Bool = false, with: String? = nil) {
        self.id = id
        self.label = label
        self.title = title
        self.shared = shared
        self.with = with
    }

    /// As VoiceOver reads it: "Dinner: Cottage pie, shared with Sam".
    public var spoken: String {
        var text = "\(label): \(title)"
        if let with {
            let lower = with.prefix(1).lowercased() + with.dropFirst()
            text += with.hasPrefix("With") ? ", shared \(lower)" : ", \(lower)"
        } else if shared {
            text += ", shared"
        }
        return text
    }
}

public enum WidgetMeals {
    /// The hour each meal stops being the next one: breakfast at 10, lunch at 2, dinner at 9.
    static let ends: [(slot: MealSlot, hour: Int)] = [(.breakfast, 10), (.lunch, 14), (.dinner, 21), (.snack, 21)]

    /// The meals still to come today, or tomorrow's once today's are over. `person` is the widget's
    /// Whose day choice; with none, this device's person, and with neither, the whole family's plan.
    /// A widget set to someone with no meals under that name shows none, never someone else's.
    /// With `andTomorrow`, tomorrow's follow today's, as the large widget shows them.
    public static func upcoming(_ meals: LockScreenMeals?, person: String?, now: Date, calendar: Calendar, limit: Int = 4,
                                andTomorrow: Bool = false) -> [WidgetMeal] {
        guard let meals, limit > 0 else { return [] }
        let who = (person ?? meals.person).map(MealText.folded)
        let mine = meals.items.filter { $0.person.map(MealText.folded) == who }
        let today = MealDay.stamp(now, calendar: calendar)
        let hour = calendar.component(.hour, from: now)
        let open = Set(ends.filter { hour < $0.hour }.map(\.slot))

        func rows(_ day: String, slots: Set<MealSlot>, tomorrow: Bool) -> [WidgetMeal] {
            mine.filter { $0.day == day && slots.contains($0.slot) }
                .sorted { $0.slot < $1.slot }
                .map { item in
                    let slot = item.slot == .snack ? "Snack" : item.slot.label
                    return WidgetMeal(id: item.id, label: tomorrow ? "Tomorrow, \(slot.lowercased())" : slot,
                                      title: item.title, shared: item.shared, with: item.with)
                }
        }

        let left = rows(today, slots: open, tomorrow: false)
        if !left.isEmpty, !andTomorrow { return Array(left.prefix(limit)) }
        guard let next = calendar.date(byAdding: .day, value: 1, to: now) else { return Array(left.prefix(limit)) }
        return Array((left + rows(MealDay.stamp(next, calendar: calendar), slots: Set(MealSlot.allCases), tomorrow: true)).prefix(limit))
    }

    /// At Counts only: "3 meals planned, 2 shared", for today. Nil when nothing is planned.
    public static func countLine(_ meals: LockScreenMeals?, now: Date, calendar: Calendar) -> String? {
        guard let count = meals?.counts?[MealDay.stamp(now, calendar: calendar)], count.planned > 0 else { return nil }
        let planned = count.planned == 1 ? "1 meal planned" : "\(count.planned) meals planned"
        return count.shared > 0 ? "\(planned), \(count.shared) shared" : planned
    }

    /// The moments between `now` and `until` when a meal drops off, so the widget moves on in time.
    public static func changeDates(now: Date, until: Date, calendar: Calendar) -> [Date] {
        Set(ends.map(\.hour)).compactMap { hour in
            calendar.date(bySettingHour: hour, minute: 0, second: 0, of: now)
        }.filter { $0 > now && $0 < until }.sorted()
    }
}
