import Foundation
import InglenookCore
import Observation

/// The recipes read from photos of a cookery book's pages, while they are checked. In memory only, while the sheet is
/// open and Inglenook is unlocked: `clear` drops all of it on Done, at a lock and on Erase. What was read and not saved as
/// Inglenook locks waits on Home (`packRecipePages`). A picture is never held here, and only its words stay.
@MainActor
@Observable
final class RecipePageSession {
    private(set) var pages = RecipePages()
    /// Worked out once after each change, since reading ten pages again for each redraw would be slow.
    private(set) var recipes: [ReadRecipe] = []
    private(set) var problems: [String] = []
    /// "Reading page 3 of 8", or nil.
    private(set) var reading: String?
    private(set) var note: String?
    /// The book's name, as typed.
    var book = ""
    /// What the last tap saved, for Undo.
    private(set) var saved: [(read: ReadRecipe.ID, saved: Recipe.ID)] = []

    /// The row on Home these came from, if they did.
    @ObservationIgnored private(set) var awayID: AwayResult.ID?

    @ObservationIgnored private var turn = 0

    var isEmpty: Bool { pages.count == 0 }
    var sure: [ReadRecipe] { recipes.filter(\.looksRight) }
    var doubtful: [ReadRecipe] { recipes.filter { !$0.looksRight } }

    func clear() {
        // One still being read is let go of as it comes (`isOn`).
        turn += 1
        pages = RecipePages()
        recipes = []
        problems = []
        reading = nil
        note = nil
        book = ""
        saved = []
        awayID = nil
    }

    /// Takes some photos to read, no more than there is room for. Nil while some are being read already. The reading is
    /// `AppModel.readRecipePages`, which goes on when Inglenook locks.
    func begin(_ photos: [Data]) -> (turn: Int, photos: [Data])? {
        let taking = Array(photos.prefix(pages.room))
        guard reading == nil, !taking.isEmpty else { return nil }
        note = photos.count > taking.count ? "Up to \(RecipePages.most) pages at a time. The rest were left out." : nil
        saved = []
        reading = "Reading page 1 of \(taking.count)"
        return (turn, taking)
    }

    /// Not locked or put away since.
    func isOn(_ mine: Int) -> Bool { turn == mine }

    func isReading(_ page: Int, of count: Int, in mine: Int) {
        if isOn(mine) { reading = "Reading page \(page) of \(count)" }
    }

    func take(_ lines: [PrintedLine], beside book: MealBook) {
        pages.add(lines)
        look(book)
    }

    func endReading(in mine: Int) {
        if isOn(mine) { reading = nil }
    }

    /// Pages that were read while Inglenook was locked, to check.
    func reopen(_ read: [[PrintedLine]], from name: String, beside meals: MealBook, for id: AwayResult.ID) {
        clear()
        book = name
        awayID = id
        for page in read { pages.add(page) }
        look(meals)
    }

    #if DEBUG
    /// Invented pages for a UI test, as if they had just been read.
    func hold(_ seeded: [[PrintedLine]], beside book: MealBook) {
        for page in seeded { pages.add(page) }
        look(book)
    }
    #endif

    func say(_ words: String?) { note = words }

    func look(_ book: MealBook) {
        recipes = pages.recipes(beside: book)
        problems = pages.problems
    }

    func join(_ id: ReadRecipe.ID, _ book: MealBook) {
        pages.join(id)
        look(book)
    }

    func split(_ id: ReadRecipe.ID, _ book: MealBook) {
        pages.split(id)
        look(book)
    }

    func leaveOut(_ id: ReadRecipe.ID, _ book: MealBook) {
        pages.finish(id)
        look(book)
    }

    /// Some were saved, together or from the form.
    func noteSaved(_ done: [(read: ReadRecipe.ID, saved: Recipe.ID)], _ book: MealBook) {
        for one in done { pages.finish(one.read) }
        saved = done
        note = done.count == 1 ? "Saved 1 recipe" : "Saved \(done.count) recipes"
        look(book)
    }

    func undone(_ book: MealBook) {
        pages.reopen(saved.map(\.read))
        saved = []
        note = nil
        look(book)
    }
}

// Recipes from cookery books (asked for by Michael, 30 Dec 2026).
extension AppModel {
    /// "Save all that look right", on that tap.
    func saveReadRecipes(_ read: [ReadRecipe]) {
        let name = recipePages.book
        var done: [(read: ReadRecipe.ID, saved: Recipe.ID)] = []
        setMeals { done = $0.save(read, from: name) }
        recipePages.noteSaved(done, meals)
        if done.count < read.count { recipePages.say("\(read.count - done.count) couldn't be saved. The recipe book holds up to \(MealBook.maxRecipes).") }
    }

    func undoSavedRecipes() {
        let ids = recipePages.saved.map(\.saved)
        setMeals { book in for id in ids { book.deleteRecipe(id) } }
        recipePages.undone(meals)
    }
}
