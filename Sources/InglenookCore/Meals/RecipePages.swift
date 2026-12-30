import Foundation

// Several photos of a cookery book's pages, read together (30 Dec 2026). Each recipe is offered to check, the ones that
// look right to save together and the doubtful ones one by one. A recipe over two pages is joined, and can be split
// again. Only the words are here, in memory: the pictures are dropped as each is read, and nothing is saved without a tap.

/// One recipe read from one photo or more, not saved yet.
public struct ReadRecipe: Sendable, Hashable, Identifiable {
    /// Its first photo's place among the photos.
    public var id: Int
    /// The photos it is on, counted from 1.
    public var photos: [Int]
    public var title: String
    /// Nil when the page didn't say.
    public var serves: Int?
    public var minutes: Int?
    public var ingredients: [ReadLine]
    public var steps: [ReadLine]
    /// The page's own printed number.
    public var page: Int?
    /// What to look at before it is saved, each a sentence. Empty when it looks right.
    public var doubts: [String]

    public var looksRight: Bool { doubts.isEmpty }
    public var unsureLines: [String] { (ingredients + steps).filter(\.isUnsure).map(\.text) }

    /// "Sunday Pots, page 84", "Page 84", or nil. Kept with the recipe as where it came from.
    public static func source(book: String, page: Int?) -> String? {
        let name = MealText.oneLine(book), number = page.map { "page \($0)" }
        if name.isEmpty { return number.map { $0.prefix(1).uppercased() + $0.dropFirst() } }
        return number.map { "\(name), \($0)" } ?? name
    }

    public func recipe(book: String, now: Date = Date()) -> Recipe {
        Recipe(title: title, serves: serves ?? 4, ingredients: ingredients.compactMap { IngredientParser.ingredient(from: $0.text) },
               steps: steps.map(\.text), minutes: minutes, source: .book, sourceNote: Self.source(book: book, page: page), createdAt: now)
    }
}

public struct RecipePages: Sendable {
    /// The most photos read at once.
    public static let most = 10

    /// Each photo's words, in the order they came. Empty for one that couldn't be read.
    private var photos: [[PrintedLine]] = []
    /// The photos of each recipe.
    private var groups: [[Int]] = []
    /// Recipes saved or left out, by their first photo.
    private var done: Set<Int> = []

    public init() {}

    public var count: Int { photos.count }
    public var room: Int { max(0, Self.most - photos.count) }
    /// The words of the pages with a recipe still to save, in the order they came.
    public var left: [[PrintedLine]] {
        groups.filter { group in group.first.map { !done.contains($0) } ?? false }.flatMap { $0 }.sorted().map { photos[$0] }
    }

    /// Takes in one photo's words. One that only carries on with the recipe before it is joined to it.
    public mutating func add(_ lines: [PrintedLine]) {
        guard room > 0 else { return }
        let index = photos.count
        photos.append(lines)
        if let last = groups.last, let first = last.first, !done.contains(first), carriesOn(index, from: last) {
            groups[groups.count - 1].append(index)
        } else {
            groups.append([index])
        }
    }

    /// Fewer words than this is a photo that couldn't be read.
    private static let fewest = 8

    private func isUnreadable(_ photo: Int) -> Bool {
        photos[photo].reduce(0) { $0 + $1.text.split(separator: " ").count } < Self.fewest
    }

    private func findings(_ group: [Int]) -> PageFindings { RecipePageReader.read(group.map { photos[$0] }) }

    private func carriesOn(_ photo: Int, from group: [Int]) -> Bool {
        guard !isUnreadable(photo), !group.contains(where: isUnreadable) else { return false }
        let page = findings([photo]), before = findings(group)
        // A name of its own is a recipe of its own.
        guard !page.isTitleClear else { return false }
        if before.ingredients.isEmpty { return before.isTitleClear && !page.ingredients.isEmpty }
        return page.ingredients.isEmpty && !page.steps.isEmpty
    }

    /// The recipes still to save, in the order of their pages.
    /// - Parameter book: the recipes saved already, so one of the same name is pointed out.
    public func recipes(beside book: MealBook) -> [ReadRecipe] {
        let saved = Set(book.recipes.map { DishHistory.key($0.title) })
        return groups.compactMap { group -> ReadRecipe? in
            guard let first = group.first, !done.contains(first), !group.contains(where: isUnreadable) else { return nil }
            let found = findings(group)
            guard !found.ingredients.isEmpty || !found.steps.isEmpty else { return nil }
            return ReadRecipe(id: first, photos: group.map { $0 + 1 }, title: String((found.title ?? "").prefix(Recipe.maxTitleLength)), serves: found.serves,
                              minutes: found.minutes, ingredients: Array(found.ingredients.prefix(Recipe.maxIngredients)),
                              steps: Array(found.steps.prefix(Recipe.maxSteps)), page: found.page, doubts: doubts(found, saved: saved))
        }
    }

    private func doubts(_ found: PageFindings, saved: Set<String>) -> [String] {
        var doubts: [String] = []
        if let title = found.title {
            if !found.isTitleClear { doubts.append("Check its name.") }
            if saved.contains(DishHistory.key(title)) { doubts.append("You have a recipe with this name already.") }
        } else {
            doubts.append("Its name couldn't be read.")
        }
        if found.serves == nil { doubts.append("The page doesn't say how many it serves. 4 is a guess.") }
        if found.ingredients.count < 2 { doubts.append(found.ingredients.isEmpty ? "No ingredients were found." : "Only one ingredient was found.") }
        if found.steps.isEmpty {
            doubts.append("No steps were found.")
        } else if let last = found.steps.last?.text.last, !".!?)".contains(last) {
            doubts.append("The last step may carry on over the page.")
        }
        if found.hasTwoLists { doubts.append("There may be two recipes on this page.") }
        let unsure = (found.ingredients + found.steps).filter(\.isUnsure).count
        if unsure > 0 { doubts.append(unsure == 1 ? "1 line was hard to read." : "\(unsure) lines were hard to read.") }
        return doubts
    }

    /// What to say about the photos nothing came from, plainly and with what to do.
    public var problems: [String] {
        groups.compactMap { group -> String? in
            guard let first = group.first, !done.contains(first) else { return nil }
            let which = photos.count == 1 ? "That page" : "Page \(first + 1) of \(photos.count)"
            if group.contains(where: isUnreadable) { return "\(which) couldn't be read. Try it again flat, closer and in better light." }
            let found = findings(group)
            return found.ingredients.isEmpty && found.steps.isEmpty ? "\(which) doesn't look like a recipe." : nil
        }
    }

    // MARK: Joining and splitting

    private func place(of id: ReadRecipe.ID) -> Int? { groups.firstIndex { $0.first == id } }

    /// The recipe before this one is still here to join it to.
    public func canJoin(_ id: ReadRecipe.ID) -> Bool {
        guard let place = place(of: id), place > 0, let before = groups[place - 1].first else { return false }
        return !done.contains(before) && !done.contains(id) && !groups[place - 1].contains(where: isUnreadable)
    }

    /// "It's part of the one before".
    public mutating func join(_ id: ReadRecipe.ID) {
        guard canJoin(id), let place = place(of: id) else { return }
        groups[place - 1] += groups[place]
        groups.remove(at: place)
    }

    /// "They're separate recipes": each photo by itself again.
    public mutating func split(_ id: ReadRecipe.ID) {
        guard let place = place(of: id), groups[place].count > 1 else { return }
        groups.replaceSubrange(place...place, with: groups[place].map { [$0] })
    }

    /// Saved, or left out.
    public mutating func finish(_ id: ReadRecipe.ID) { done.insert(id) }

    /// Undo of a save: it is there to save again.
    public mutating func reopen(_ ids: [ReadRecipe.ID]) { done.subtract(ids) }
}

extension Recipe {
    /// Where it came from, for the foot of its page: "From Sunday Pots, page 84", "Added by you".
    public var cameFrom: String {
        guard source == .book, let sourceNote, !sourceNote.isEmpty else { return source.label }
        return "From \(sourceNote)"
    }
}

extension MealBook {
    /// The cookery books recipes were saved from, the newest first, to offer the name again.
    public var cookeryBooks: [String] {
        var seen = Set<String>()
        return recipes.filter { $0.source == .book }.sorted { $0.createdAt > $1.createdAt }.compactMap { recipe -> String? in
            guard let note = recipe.sourceNote else { return nil }
            let name = note.range(of: ",? ?[Pp]age \\d+$", options: .regularExpression).map { String(note[..<$0.lowerBound]) } ?? note
            return !name.isEmpty && seen.insert(MealText.folded(name)).inserted ? name : nil
        }
    }

    /// Saves several read recipes on one tap. Gives those saved, by the one they were read as.
    public mutating func save(_ read: [ReadRecipe], from book: String, now: Date = Date()) -> [(read: ReadRecipe.ID, saved: Recipe.ID)] {
        read.compactMap { one in (try? save(one.recipe(book: book, now: now))).map { (read: one.id, saved: $0.id) } }
    }
}
