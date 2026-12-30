import Foundation

/// What an adult portion of a recipe holds, for the recipe's own screen. Only the figures an adult on this
/// device tracks, and nothing at all when none does: a child never has any (`PersonTracking.forAChild`),
/// and calories are never shown for one (Michael, 22 Dec 2026).
public struct RecipeFigures: Sendable, Hashable {
    /// The figures to show, in Tracking's order.
    public var rows: [Row]
    /// "from 7 of 9 ingredients", or nil when every ingredient was counted.
    public var coverage: String?

    public struct Row: Sendable, Hashable, Identifiable {
        public var pick: TrackPick
        /// "520 kcal".
        public var text: String
        public var id: TrackPick { pick }
    }

    /// - Parameter people: whose tracking this device shows. Children are passed over.
    public init?(for recipe: Recipe, people: [FamilyProfile], in book: MealBook, tables: FoodTables = .shared) {
        let picks = Set(people.filter { $0.stage != .child }.flatMap { book.tracking.tracking(for: $0).figures })
        guard !picks.isEmpty else { return nil }
        var found = DishNutrition()
        // A scanned packet's own figures come first here, as they do in a planned dish.
        MealNutrition.add(recipe.ingredients, share: 1 / Double(max(recipe.serves, 1)), to: &found, tables: tables, labels: book)
        guard found.counted > 0 else { return nil }
        rows = TrackPick.allCases.filter(picks.contains).compactMap { pick in
            pick.amount(in: found.perPortion).map { Row(pick: pick, text: pick.text($0)) }
        }
        coverage = found.coverage
    }
}
