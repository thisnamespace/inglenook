import Foundation
import Testing
@testable import InglenookCore

// Invented people and food (AGENTS.md rule 7).

@Suite("A recipe's figures")
struct RecipeFiguresTests {
    private let sam = FamilyProfile(name: "Sam"), percy = FamilyProfile(name: "Percy", stage: .child)
    private let pie = Recipe(title: "Fish pie", serves: 4, ingredients: ["400 g salmon", "800 g potatoes", "parsley"]
        .compactMap(IngredientParser.ingredient(from:)))

    @Test func aRecipeShowsOnlyWhatAnAdultTracks() {
        var book = MealBook()
        #expect(RecipeFigures(for: pie, people: [sam, percy], in: book) == nil, "Nothing until someone tracks a figure")
        book.tracking.set(PersonTracking(picks: [.variety, .protein, .calories]), for: sam)
        let figures = RecipeFigures(for: pie, people: [sam, percy], in: book)
        #expect(figures?.rows.map(\.pick) == [.protein, .calories])
        #expect(figures?.rows.last?.text.hasSuffix("kcal") == true)
        #expect(figures?.coverage == "from 2 of 3 ingredients")
    }

    @Test func aChildNeverBringsAFigure() {
        var book = MealBook()
        var grown = percy
        grown.stage = .adult
        // Saved while the profile was an adult's.
        book.tracking.set(PersonTracking(picks: [.calories]), for: grown)
        #expect(RecipeFigures(for: pie, people: [grown], in: book) != nil)
        #expect(RecipeFigures(for: pie, people: [percy], in: book) == nil)
    }

    @Test func nothingIsShownWhenNoIngredientCouldBeCounted() {
        var book = MealBook()
        book.tracking.set(PersonTracking(picks: [.calories]), for: sam)
        #expect(RecipeFigures(for: Recipe(title: "Salad", ingredients: [Ingredient(name: "parsley")]), people: [sam], in: book) == nil)
    }
}
