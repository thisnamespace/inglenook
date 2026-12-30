import Foundation

// The family's favourite dinners (asked for by Michael, 30 Dec 2026): the list most families have in a notes app. A
// favourite may be only a name. It can still be picked, and what it needs is asked for only then. The family's own
// words, kept in the vault with the recipes, listed in What Inglenook knows, and shown to no brain.

/// One dinner the family likes.
public struct FavouriteDish: Codable, Sendable, Hashable, Identifiable {
    public static let maxNoteLength = 80

    public var id: UUID
    public var title: String
    /// Its recipe, once it has one.
    public var recipeID: UUID?
    /// What stood in brackets beside it in a list, such as "makes two".
    public var note: String?
    public var addedAt: Date

    public init(id: UUID = UUID(), title: String, recipeID: UUID? = nil, note: String? = nil, addedAt: Date = Date()) {
        self.id = id
        self.title = title
        self.recipeID = recipeID
        self.note = note
        self.addedAt = addedAt
    }

    enum CodingKeys: String, CodingKey { case id, title, recipeID, note, addedAt }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        title = try c.decode(String.self, forKey: .title)
        recipeID = try c.decodeIfPresent(UUID.self, forKey: .recipeID)
        note = try c.decodeIfPresent(String.self, forKey: .note)
        addedAt = try c.decodeIfPresent(Date.self, forKey: .addedAt) ?? Date(timeIntervalSince1970: 0)
    }
}

/// When each dish was last on the plan, worked out from the plan each time and kept nowhere.
public struct DishHistory: Sendable {
    private var byRecipe: [UUID: String] = [:]
    private var byName: [String: String] = [:]

    /// - Parameter day: only meals before this day count.
    public init(_ plan: MealPlan, before day: String) {
        for meal in plan.meals where meal.day < day {
            for dish in meal.dishes {
                // Leftovers of it are the same dinner again.
                if let id = dish.recipeID { byRecipe[id] = max(byRecipe[id] ?? "", meal.day) }
                let key = Self.key(dish.title)
                byName[key] = max(byName[key] ?? "", meal.day)
            }
        }
    }

    /// The last day it was on the plan, by its recipe or by its name. Nil when it never was.
    public func lastHad(recipe: UUID?, title: String) -> String? {
        [recipe.flatMap { byRecipe[$0] }, byName[Self.key(title)]].compactMap { $0 }.max()
    }

    /// "Fish Pies" and "fish pie" are one dish.
    static func key(_ title: String) -> String { GroceryBuilder.key(for: title) }

    /// "4 December", with the year once it is most of one ago.
    static func dayWords(_ stamp: String, from today: String, calendar: Calendar) -> String {
        guard let date = MealDay.date(stamp, calendar: calendar) else { return stamp }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = (MealDay.days(from: stamp, to: today) ?? 0) > 300 ? "d MMMM yyyy" : "d MMMM"
        return formatter.string(from: date)
    }
}

/// One favourite as its list shows it.
public struct FavouriteRow: Sendable, Hashable, Identifiable {
    public var favourite: FavouriteDish
    /// The last day it was on the plan, or nil.
    public var lastHad: String?
    /// "Not had since 4 December", "Had on 27 December", "Not on the plan yet".
    public var line: String

    public var id: UUID { favourite.id }
}

extension MealBook {
    public static let maxFavourites = 300

    public func favourite(named title: String) -> FavouriteDish? {
        let key = DishHistory.key(title)
        return key.isEmpty ? nil : favourites.first { DishHistory.key($0.title) == key }
    }

    public func isFavourite(_ recipe: UUID) -> Bool { favourites.contains { $0.recipeID == recipe } }

    /// Adds one, once. With no recipe given it takes the saved one of the same name. Nil when there is nothing to
    /// add, it is there already, or there is no room.
    @discardableResult
    public mutating func addFavourite(_ title: String, recipe: UUID? = nil, note: String? = nil, at now: Date = Date()) -> FavouriteDish? {
        let clean = String(MealText.oneLine(title).prefix(Dish.maxTitleLength))
        let key = DishHistory.key(clean)
        guard !key.isEmpty, favourites.count < Self.maxFavourites, favourite(named: clean) == nil,
              recipe.map({ !isFavourite($0) }) ?? true else { return nil }
        let known = recipe ?? recipes.first { DishHistory.key($0.title) == key }?.id
        let favourite = FavouriteDish(title: clean, recipeID: known, note: MealText.optional(note, max: FavouriteDish.maxNoteLength), addedAt: now)
        favourites.append(favourite)
        return favourite
    }

    /// Marks a saved recipe as a favourite, or takes the mark off. The recipe stays either way.
    public mutating func setFavourite(_ recipe: UUID, _ on: Bool, at now: Date = Date()) {
        guard on else { return favourites.removeAll { $0.recipeID == recipe } }
        guard !isFavourite(recipe), let saved = self.recipe(recipe) else { return }
        // One already there by its name now has its recipe.
        let key = DishHistory.key(saved.title)
        if let index = favourites.firstIndex(where: { DishHistory.key($0.title) == key }) {
            favourites[index].recipeID = recipe
        } else {
            addFavourite(saved.title, recipe: recipe, at: now)
        }
    }

    public mutating func renameFavourite(_ id: FavouriteDish.ID, to title: String) {
        let clean = String(MealText.oneLine(title).prefix(Dish.maxTitleLength))
        guard !DishHistory.key(clean).isEmpty, let index = favourites.firstIndex(where: { $0.id == id }) else { return }
        favourites[index].title = clean
    }

    public mutating func removeFavourites(_ ids: [FavouriteDish.ID]) {
        let going = Set(ids)
        favourites.removeAll { going.contains($0.id) }
    }

    /// A recipe was saved: the favourite of the same name has it from now on, and one that had it takes its new name.
    mutating func matchFavourites(to recipe: Recipe) {
        let key = DishHistory.key(recipe.title)
        for index in favourites.indices {
            if favourites[index].recipeID == recipe.id {
                favourites[index].title = recipe.title
            } else if favourites[index].recipeID == nil, DishHistory.key(favourites[index].title) == key {
                favourites[index].recipeID = recipe.id
            }
        }
    }

    /// The favourites, the ones not had for longest first, then those never on the plan, by name.
    public func favouriteRows(now: Date, calendar: Calendar) -> [FavouriteRow] {
        let today = MealDay.stamp(now, calendar: calendar), history = DishHistory(plan, before: today)
        let rows = favourites.map { favourite -> FavouriteRow in
            let last = history.lastHad(recipe: favourite.recipeID, title: favourite.title)
            return FavouriteRow(favourite: favourite, lastHad: last, line: Self.lastHadLine(last, today: today, calendar: calendar))
        }
        return rows.sorted { one, other in
            switch (one.lastHad, other.lastHad) {
            case let (first?, second?) where first != second: return first < second
            case (.some, nil): return true
            case (nil, .some): return false
            default: return one.favourite.title.localizedCaseInsensitiveCompare(other.favourite.title) == .orderedAscending
            }
        }
    }

    /// Two weeks without it is "not had since".
    static let whileAway = 14

    static func lastHadLine(_ last: String?, today: String, calendar: Calendar) -> String {
        guard let last else { return "Not on the plan yet" }
        let words = DishHistory.dayWords(last, from: today, calendar: calendar)
        return (MealDay.days(from: last, to: today) ?? 0) >= whileAway ? "Not had since \(words)" : "Had on \(words)"
    }
}
