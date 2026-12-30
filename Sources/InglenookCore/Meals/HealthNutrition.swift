import Foundation

// Meals and groceries, step 11b (docs/plans/meals.md, section 6): the link with diet apps, through
// Apple Health. None of them has an API Inglenook may use, but nearly all write what is logged to
// Health, which is on the device. This file is the plain half: what would be written for a meal
// marked eaten, and how planned and eaten are shown side by side. The app's `HealthNutritionStore`
// talks to HealthKit, on iPhone and iPad only. Health figures are read live and never kept (rule 6).

/// A nutrition figure Health holds that Inglenook reads or writes.
public enum HealthField: String, Sendable, CaseIterable, Hashable {
    case energy, protein, carbohydrate, fat, saturates, sugars, fibre, sodium

    /// The thing a person tracks that this figure answers.
    public var pick: TrackPick {
        switch self {
        case .energy: .calories
        case .protein: .protein
        case .carbohydrate: .carbohydrate
        case .fat: .fat
        case .saturates: .saturates
        case .sugars: .sugars
        case .fibre: .fibre
        case .sodium: .salt
        }
    }

    public init?(pick: TrackPick) {
        guard let field = Self.allCases.first(where: { $0.pick == pick }) else { return nil }
        self = field
    }

    /// Health keeps sodium, in milligrams; food labels and Inglenook show salt, in grams. Salt is
    /// 2.5 times its sodium.
    public static let sodiumMgPerGramOfSalt = 400.0

    /// The amount as Health holds it: kilocalories, grams, or milligrams of sodium.
    public func healthAmount(in nutrition: Nutrition) -> Double {
        switch self {
        case .sodium: nutrition.salt * Self.sodiumMgPerGramOfSalt
        default: pick.amount(in: nutrition) ?? 0
        }
    }

    /// A Health amount as Inglenook shows it: sodium becomes salt.
    public func shownAmount(fromHealth amount: Double) -> Double {
        self == .sodium ? amount / Self.sodiumMgPerGramOfSalt : amount
    }
}

/// One meal's figures, as written to Health when it is marked eaten.
public struct HealthEntry: Sendable, Hashable, Identifiable {
    /// The dish's id, which marks the entry in Health so it can be replaced or removed.
    public var id: UUID
    public var title: String
    public var date: Date
    /// In Health's units: see `HealthField.healthAmount`.
    public var amounts: [HealthField: Double]
}

/// What Health says was eaten of one figure, and which apps logged it.
public struct HealthEaten: Sendable, Hashable {
    /// In the tracked pick's own unit.
    public var amount: Double
    public var sources: [String]

    public init(amount: Double, sources: [String]) {
        self.amount = amount
        self.sources = sources
    }
}

public enum HealthNutrition {
    /// The person Health belongs to: whoever is you on this device (`ProfileBook.owner`), and only
    /// an adult. There is no Health link for a child's profile, or before someone has said which they are.
    public static func person(in book: ProfileBook) -> FamilyProfile? {
        guard let person = book.ownerProfile, !person.mayBeChild else { return nil }
        return person
    }

    /// Why Health can't be linked yet, or nil when it can.
    public static func problem(in book: ProfileBook) -> String? {
        guard let person = book.ownerProfile else {
            return "Say which one is you: Apple Health holds one person's figures."
        }
        if person.stage == .child { return "There is no Apple Health link for a child's profile." }
        return person.mayBeChild ? "Say whether \(person.name) is an adult or a child first: Apple Health is only linked for an adult." : nil
    }

    /// The time of day an entry is written at, since the plan has no times.
    public static func hour(for slot: MealSlot) -> Int {
        switch slot {
        case .breakfast: 8
        case .lunch: 13
        case .dinner: 18
        case .snack: 15
        }
    }

    /// What marking this dish eaten would write: the person's own portion of it. Nil when the dish
    /// has no recipe, or nothing in it could be worked out.
    public static func entry(for dish: Dish, on day: String, at slot: MealSlot, person: UUID, in book: MealBook,
                             calendar: Calendar = .current, tables: FoodTables = .shared) -> HealthEntry? {
        guard dish.eaters.contains(person), let start = MealDay.date(day, calendar: calendar),
              let date = calendar.date(bySettingHour: hour(for: slot), minute: 0, second: 0, of: start),
              let figures = MealNutrition.dish(dish, for: person, in: book, tables: tables), figures.counted > 0 else { return nil }
        var mine = Nutrition()
        mine.add(figures.perPortion, times: book.portions.size(for: person, at: dish))
        var amounts: [HealthField: Double] = [:]
        for field in HealthField.allCases {
            let amount = field.healthAmount(in: mine)
            if amount.isFinite, amount > 0 { amounts[field] = amount }
        }
        guard !amounts.isEmpty else { return nil }
        return HealthEntry(id: dish.id, title: dish.title(for: person), date: date, amounts: amounts)
    }

    /// A day's dishes for the person, with what each would write. Dishes with no figures are left out.
    public static func entries(on day: String, person: UUID, in book: MealBook, calendar: Calendar = .current,
                               tables: FoodTables = .shared) -> [HealthEntry] {
        book.plan.meals(on: day).flatMap { meal in
            meal.dishes.compactMap { entry(for: $0, on: day, at: meal.slot, person: person, in: book, calendar: calendar, tables: tables) }
        }
    }

    /// "Cottage pie: 520 kcal, protein 31 g, carbohydrate 48 g", for pasting into a diet app.
    public static func copyText(_ entry: HealthEntry) -> String {
        let parts = HealthField.allCases.compactMap { field -> String? in
            guard let amount = entry.amounts[field] else { return nil }
            let text = field.pick.text(field.shownAmount(fromHealth: amount))
            return field == .energy ? text : "\(field.pick.label.lowercased()) \(text)"
        }
        return "\(entry.title): \(parts.joined(separator: ", "))"
    }

    /// "Planned 1,900 kcal, eaten 1,750 kcal (from Diet app)".
    public static func line(_ pick: TrackPick, planned: Double?, eaten: HealthEaten?) -> String {
        let plan = planned.map { "Planned \(pick.text($0))" } ?? "Nothing planned"
        guard let eaten, eaten.amount > 0 else { return "\(plan), nothing logged in Health" }
        let from = eaten.sources.isEmpty ? "" : " (from \(eaten.sources.sorted().joined(separator: ", ")))"
        return "\(plan), eaten \(pick.text(eaten.amount))\(from)"
    }
}

extension MealBook {
    /// Marks a dish as eaten by this device's person, or takes the mark off. Marks for dishes no
    /// longer on the plan are dropped.
    public mutating func setEaten(_ dish: UUID, _ eaten: Bool) {
        var marks = self.eaten.filter { $0 != dish && plan.dish($0) != nil }
        if eaten, plan.dish(dish) != nil { marks.append(dish) }
        self.eaten = marks
    }
}
