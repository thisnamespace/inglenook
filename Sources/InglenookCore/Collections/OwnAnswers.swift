import Foundation

// Questions in Ask that plain code answers from gift ideas and collections, with no brain (Michael,
// 26 Dec 2026): "What can I get Mum under £30?", "Has Isla got the orchid?", "What's missing from
// Isla's Lego under £25?". Neither is ever shown to a brain, so a brain could only guess. The answer
// stays out of the conversation a brain is given.

public enum OwnAnswers {
    /// The answer, or nil when the question isn't one of these and goes on as usual.
    /// - Parameter aloud: true when it will be spoken. What you've bought, and the ideas for someone,
    ///   are never said aloud: they may be in the room.
    public static func answer(_ question: String, gifts: GiftBook, collections: CollectionBook,
                              profiles: ProfileBook = .empty, aloud: Bool = false) -> String? {
        if let asked = GiftQuestion.read(question) {
            return gift(asked, gifts: gifts, collections: collections, profiles: profiles, aloud: aloud)
        }
        return collection(question, in: collections, aloud: aloud)
    }

    static func gift(_ asked: GiftQuestion, gifts: GiftBook, collections: CollectionBook, profiles: ProfileBook,
                     aloud: Bool) -> String? {
        let known = gifts.people(named: asked.who)
        guard known.count <= 1 else {
            return "I have gift ideas for more than one \(asked.who). Open Gift ideas to choose."
        }
        let profile = known.first?.profileID.flatMap(profiles.profile) ?? GiftBook.profile(named: asked.who, in: profiles)
        // Nobody Inglenook knows: a brain or the web may still help.
        guard let person = known.first ?? profile.map({ GiftPerson(name: $0.name, profileID: $0.id) }) else { return nil }
        let theirs = collections.collections.filter { $0.profileID != nil ? $0.profileID == person.profileID : $0.owner == person.name }
        let gaps = theirs.flatMap { collection in
            collection.missing(under: asked.budgetPence).map { GiftGap(what: $0.name, pricePence: $0.knownPence, collection: collection.name) }
        }
        let found = GiftPlanner.suggest(for: person, in: gifts, budgetPence: asked.budgetPence, gaps: gaps,
                                        profileLikes: (profile?.likes ?? []).map(\.text))
        guard !found.isEmpty else { return nil }
        if aloud { return "I have \(found.count == 1 ? "an idea" : "\(found.count) ideas"). They're on the screen in Gift ideas, so nobody overhears." }
        return GiftPlanner.answer(found, for: person, budgetPence: asked.budgetPence)
    }

    static func collection(_ question: String, in book: CollectionBook, aloud: Bool) -> String? {
        guard !book.collections.isEmpty else { return nil }
        let line = ProfileText.oneLine(question.replacingOccurrences(of: "\u{2019}", with: "'"))
            .trimmingCharacters(in: CharacterSet(charactersIn: " ?.!"))
        // Whose: only someone who has a collection, so an ordinary question is never taken.
        var asked = book
        if aloud {
            for i in asked.collections.indices { asked.collections[i] = asked.collections[i].forSharing }
        }
        for owner in owners(in: book) {
            let name = NSRegularExpression.escapedPattern(for: owner)
            if let match = CollectionReading.groups(#"^(?i:has|does)\s+(?i:"# + name + #")\s+(?i:already\s+)?(?i:got|have|own)\s+(?i:the\s+|a\s+|an\s+)?(.+)$"#, line) {
                return CollectionAnswers.has(match[0], owner: owner, in: asked)
            }
            let missing = #"(?i)^what(?:'s| is| does)\b.*\b"# + name + #"\b.*\b(?:missing|need|needs|still\s+want)\b|^what(?:'s| is)\s+missing\b.*\b"# + name + #"\b"#
            if line.range(of: missing, options: .regularExpression) != nil {
                return CollectionAnswers.missing(owner: owner, under: CollectionAnswers.budget(in: line), in: asked)
            }
        }
        return nil
    }

    /// Everyone with a collection, by full name and first name, the longest first.
    static func owners(in book: CollectionBook) -> [String] {
        var names: Set<String> = []
        for owner in book.collections.map(\.owner) {
            names.insert(owner)
            if let first = owner.split(separator: " ").first { names.insert(String(first)) }
        }
        return names.sorted { ($1.count, $0) < ($0.count, $1) }
    }
}
