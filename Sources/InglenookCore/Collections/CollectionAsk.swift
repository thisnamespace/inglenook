import Foundation

/// Something asked for about one of the family's own collections in the conversation: its pictures, or to
/// put it right and add the rest (Michael, 30 Dec 2026). "Can you get the product images for Thimble Row?"
/// is a job for Inglenook, not a web search with a list of links, and not a question for a brain, which is
/// shown nothing of a collection until Fix is tapped. Read by plain code against the collections' own
/// names, which go nowhere.
public struct CollectionAsk: Sendable, Hashable {
    public enum Job: String, Sendable, Hashable {
        /// Find pictures of the things in it.
        case pictures
        /// Put its names right and add the rest of the range.
        case fix
    }

    public var job: Job
    /// The collection meant, or each it might be when that isn't clear. Never empty.
    public var collections: [ItemCollection.ID]

    public init(job: Job, collections: [ItemCollection.ID]) {
        self.job = job
        self.collections = collections
    }

    /// The one collection it is about, once that is known.
    public var one: ItemCollection.ID? { collections.count == 1 ? collections.first : nil }

    // MARK: Words

    static let pictureWords: Set<String> = ["picture", "pictures", "photo", "photos", "image", "images", "pic", "pics"]
    static let pictureVerbs: Set<String> = ["get", "find", "add", "fetch", "download", "look", "pull", "put", "search", "grab", "source"]
    static let fixVerbs: Set<String> = ["fix", "correct", "complete", "finish", "tidy", "improve"]
    /// Two or three words that open the same request.
    static let fixOpenings = ["build out", "build up", "fill in", "fill out", "sort out", "put right", "add the rest", "add the others", "add the missing",
                              "get the rest", "get the others", "find the rest", "build the rest", "add everything else", "add all the others"]
    /// What stands for a collection without its name.
    static let standIns: Set<String> = ["collection", "collections", "catalogue", "catalog", "range"]
    /// Said beside the request, adding nothing to it.
    static let filler: Set<String> = Set("""
    a all also and any anywhere as at be both can catalogue catalog collection collections correct could each else every everything find fix for \
    from get go had has have he her hers him his i in into is it item items just know list maker makers maker's manufacturer me missing more my \
    name names need now number numbers of off official on one ones online or other others our out own please product products proper properly put \
    range real rest right set sets she so some still that the their them then there these they thing things this those three to too two up us we \
    website websites web site internet were what's which with add added build complete you your new newest last four five ten few i've i'd we've \
    figures figure cards card stickers sticker toys toy pieces piece family families series look search
    """.split(whereSeparator: \.isWhitespace).map(String.init)).union(pictureWords)

    // MARK: Reading

    /// The request, or nil when it isn't plainly one about a collection they have.
    /// - Parameter last: the request just before this one, so "I don't mind where you get them from" and
    ///   "Ella's", said to "which one?", carry on from it.
    public static func read(_ said: String, in book: CollectionBook, after last: CollectionAsk? = nil) -> CollectionAsk? {
        guard !book.collections.isEmpty, !WebSearchIntent.asksForTheWeb(said) else { return nil }
        let text = WebSearchIntent.strippedOpening(SearchShield.normalised(said).trimmingCharacters(in: .whitespacesAndNewlines))
        let bare = text.lowercased().trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
        var words = SearchShield.words(in: bare)
        guard !words.isEmpty, words.count <= 30 else { return nil }
        let named = collections(named: words, in: book)
        if let last {
            if last.collections.count > 1, words.count <= 8 {
                let meant = narrowed(named.isEmpty ? last.collections : named.filter(last.collections.contains), to: words, in: book)
                if meant.count == 1 { return CollectionAsk(job: last.job, collections: meant) }
            }
            switch SearchFollowUp.read(bare) {
            case .goAhead?, .again?, .anyWillDo?: return last
            case .narrows?, nil: break
            }
        }
        // "I want", "just" and "now" before the request itself.
        var wanted = false
        for opening in [["i", "want"], ["we", "want"], ["i", "need"], ["we", "need"], ["i'd", "like"], ["we'd", "like"]] where words.starts(with: opening) {
            words.removeFirst(opening.count)
            wanted = true
        }
        words = Array(words.drop { ["just", "now", "also", "then", "ok", "okay", "and", "so", "go", "ahead", "yes", "to", "you", "please"].contains($0) })
        guard let job = job(words, wanted: wanted) else { return nil }

        let extra = words.filter { !filler.contains($0) && !pictureVerbs.contains($0) && !fixVerbs.contains($0) }
        if !named.isEmpty {
            let meant = narrowed(named, to: words, in: book)
            let known = Set(meant.flatMap { id in book.collections.first { $0.id == id }.map(everyWord) ?? [] })
            // One word it doesn't know is let through: "all the little Thimble Row animals".
            guard extra.filter({ !known.contains(stem($0)) }).count <= 1 else { return nil }
            return CollectionAsk(job: job, collections: meant)
        }
        let owners = Set(book.collections.flatMap(ownerWords))
        guard extra.allSatisfy({ owners.contains(stem($0)) }) else { return nil }
        if let last, extra.isEmpty { return CollectionAsk(job: job, collections: last.collections) }
        // No name: only when it says a collection is what it means.
        guard !Set(words).isDisjoint(with: standIns) else { return nil }
        return CollectionAsk(job: job, collections: narrowed(book.collections.map(\.id), to: words, in: book))
    }

    private static func job(_ words: [String], wanted: Bool) -> Job? {
        guard let first = words.first else { return nil }
        let bare = words.joined(separator: " ")
        // "My photos of the garden" is Find photos.
        let own = zip(words, words.dropFirst()).contains { ["my", "our"].contains($0) && pictureWords.contains($1) }
        let pictures = !Set(words).isDisjoint(with: pictureWords) && !own
        // Fix does the names and the pictures together.
        let names = !Set(words).isDisjoint(with: ["name", "names", "number", "numbers"])
        if pictures, !names, wanted || pictureVerbs.contains(first) || pictureWords.contains(first) { return .pictures }
        if fixVerbs.contains(first) || fixOpenings.contains(where: { bare.hasPrefix($0 + " ") || bare == $0 }) { return .fix }
        if names, wanted || pictureVerbs.contains(first), pictures || words.contains("right") { return .fix }
        return nil
    }

    // MARK: Which collection

    /// The collections whose name is in the words, the longest name winning: "Thimble Row Babies" and not
    /// "Thimble Row" when both are there. "The Thimble Row family" is Thimble Row.
    static func collections(named words: [String], in book: CollectionBook) -> [ItemCollection.ID] {
        let said = Set(words.map(stem))
        let found = book.collections.compactMap { collection -> (id: ItemCollection.ID, length: Int)? in
            let name = nameWords(collection.name)
            return !name.isEmpty && name.isSubset(of: said) ? (collection.id, name.count) : nil
        }
        guard let longest = found.map(\.length).max() else { return [] }
        return found.filter { $0.length == longest }.map(\.id)
    }

    /// Those whose owner is in the words, or all of them when no owner is.
    private static func narrowed(_ ids: [ItemCollection.ID], to words: [String], in book: CollectionBook) -> [ItemCollection.ID] {
        let said = Set(words.map(stem))
        let theirs = ids.filter { id in
            book.collections.first { $0.id == id }.map { !Set(ownerWords($0)).isDisjoint(with: said) } ?? false
        }
        return theirs.isEmpty ? ids : theirs
    }

    /// The words of a name that tell it from another, or all of them when none do ("The Family").
    private static func nameWords(_ name: String) -> Set<String> {
        let all = SearchShield.words(in: ProfileText.folded(name)).map(stem)
        let telling = all.filter { !["a", "an", "the", "of", "and", "collection", "set", "family", "range", "series"].contains($0) }
        return Set(telling.isEmpty ? all : telling)
    }

    private static func everyWord(_ collection: ItemCollection) -> [String] {
        SearchShield.words(in: ProfileText.folded(collection.name)).map(stem) + ownerWords(collection)
    }

    private static func ownerWords(_ collection: ItemCollection) -> [String] {
        SearchShield.words(in: ProfileText.folded(collection.owner)).map(stem)
    }

    /// "Ella's" and "Ella", "families" and "family".
    private static func stem(_ word: String) -> String {
        let word = SearchShield.stripPossessive(ProfileText.folded(word), allowBareS: false).0
        if word.count > 4, word.hasSuffix("ies") { return word.dropLast(3) + "y" }
        return word.count > 3 && word.hasSuffix("s") && !word.hasSuffix("ss") ? String(word.dropLast()) : word
    }

    // MARK: What is said

    /// "Ella's Thimble Row".
    public static func title(_ collection: ItemCollection) -> String {
        "\(collection.owner)\(collection.owner.hasSuffix("s") ? "'" : "'s") \(collection.name)"
    }

    /// "Which one: Ella's Thimble Row or Sam's Thimble Row?"
    public static func which(_ collections: [ItemCollection]) -> String {
        let shown = collections.prefix(4).map(title)
        guard let last = shown.last, shown.count > 1 else { return "Which collection?" }
        return "Which one: \(shown.dropLast().joined(separator: ", ")) or \(last)?"
    }

    /// Until pictures can be found from here: what can be done, and where.
    /// Said over the button that starts it (`CollectionTurnRows`).
    public static func picturesFromHere(_ collection: ItemCollection) -> String {
        let bare = collection.items.count { $0.picture == nil }
        guard !collection.items.isEmpty else { return "There's nothing in \(title(collection)) yet. Fix can fill it in, pictures and all." }
        guard bare > 0 else { return "Everything in \(title(collection)) has a picture already." }
        return "I can look for \(bare == 1 ? "the one that's missing" : "all \(bare) that are missing") in \(title(collection)). You look through them before any are added."
    }

    public static func fixFromHere(_ collection: ItemCollection) -> String {
        "Fix does that. It looks the range up, puts right the names in \(title(collection)), adds the rest and finds pictures, for you to check before anything changes."
    }
}
