import Foundation
import InglenookCore
import Observation

/// The recipes read from photos of a cookery book's pages, while they are checked. In memory only, while the sheet is
/// open and Inglenook is unlocked: `clear` drops all of it on Done, at a lock and on Erase. A picture is never held
/// here. Each is read and let go before the next, and only its words stay.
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

    @ObservationIgnored private var turn = 0
    @ObservationIgnored private var work: Task<Void, Never>?

    var isEmpty: Bool { pages.count == 0 }
    var sure: [ReadRecipe] { recipes.filter(\.looksRight) }
    var doubtful: [ReadRecipe] { recipes.filter { !$0.looksRight } }

    func clear() {
        work?.cancel()
        work = nil
        turn += 1
        pages = RecipePages()
        recipes = []
        problems = []
        reading = nil
        note = nil
        book = ""
        saved = []
    }

    /// Reads some photos, one after another.
    /// - Parameter beside: the recipes saved already, asked for as each page is done.
    func read(_ photos: [Data], beside: @escaping @MainActor () -> MealBook) {
        guard reading == nil else { return }
        let taking = Array(photos.prefix(pages.room)), mine = turn
        guard !taking.isEmpty else { return }
        note = photos.count > taking.count ? "Up to \(RecipePages.most) pages at a time. The rest were left out." : nil
        saved = []
        reading = "Reading page 1 of \(taking.count)"
        work = Task { [weak self] in
            for (index, photo) in taking.enumerated() {
                guard let self, self.turn == mine else { return }
                self.reading = "Reading page \(index + 1) of \(taking.count)"
                let lines = await RecipePageText.lines(in: photo)
                // Locked or put away meanwhile: the words go with this.
                guard self.turn == mine else { return }
                self.pages.add(lines)
                self.look(beside())
            }
            self?.reading = nil
        }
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
    func readRecipePages(_ photos: [Data]) {
        guard state == .unlocked else { return }
        recipePages.read(photos) { [weak self] in self?.meals ?? .empty }
    }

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
