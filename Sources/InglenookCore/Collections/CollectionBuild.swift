import Foundation

/// "Ask AI to build it" for a collection (Michael, 26 Dec 2026): a sentence, such as "Lego Botanical,
/// she has the orchid and wants the bonsai", becomes the whole list. The brain is shown only that
/// sentence, never what is in a collection already, and what it drafts waits for a tap (rule 4).
public struct CollectionBuild: Sendable, Hashable {
    public static let tool = "collections.build"
    /// The most things one proposal may add.
    public static let maxItems = 200

    public var name: String
    public var owner: FamilyProfile
    public var has: [String]
    public var wants: [String]
    /// The rest of the range, as far as the brain knows it. It can be wrong, and the card says so.
    public var needs: [String]

    public enum Problem: Error, Equatable, Sendable {
        case noName, noPerson(String), nothing, full

        /// What went wrong, to follow "The brain".
        public var reason: String {
            switch self {
            case .noName: "left out what the collection is"
            case .noPerson(let who): "named someone without a profile: \(ProposalSentence.clean(who))"
            case .nothing: "left out what is in the collection"
            case .full: "sent more than the collection has room for"
            }
        }
    }

    /// Reads a proposal. Each thing is listed once: had beats wanted, and wanted beats still needed.
    public init(from arguments: [String: String], profiles: ProfileBook) throws {
        name = String(ProfileText.oneLine(arguments["name"] ?? "").prefix(SharedCollection.maxNameLength))
        guard !name.isEmpty else { throw Problem.noName }
        let who = arguments["person"] ?? ""
        guard let person = profiles.resolve(who) else { throw Problem.noPerson(who) }
        owner = person
        var seen = Set<Set<String>>()
        var room = Self.maxItems
        func things(_ key: String) -> [String] {
            let list = Self.lines(arguments[key] ?? "").filter { seen.insert(Self.key($0)).inserted }.prefix(room)
            room -= list.count
            return Array(list)
        }
        has = things("text")
        wants = things("wants")
        needs = things("needs")
        guard !has.isEmpty || !wants.isEmpty || !needs.isEmpty else { throw Problem.nothing }
    }

    /// The words that tell one thing from another, so "the Orchid" and "orchid" are one.
    private static func key(_ name: String) -> Set<String> {
        let words = CollectionWords.core(name)
        return words.isEmpty ? [ProfileText.folded(name)] : words
    }

    /// One thing on each line, or separated by commas when it is all on one. A product code a brain
    /// gives is left out: a wrong one would answer "has she got this?" wrongly in a shop.
    static func lines(_ text: String) -> [String] {
        let rows = text.split(whereSeparator: { $0.isNewline || $0 == ";" }).map(String.init)
        let parts = rows.count == 1 ? rows[0].split(separator: ",").map(String.init) : rows
        return parts.compactMap { part in
            let name = ProfileText.oneLine(part)
                .replacingOccurrences(of: #"^(?:[-•*]|\d{1,3}[.)])\s+"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"\s*[(\[]\s*#?\d{3,13}\s*[)\]]"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: CharacterSet(charactersIn: " ,."))
            guard name.contains(where: { $0.isLetter || $0.isNumber }) else { return nil }
            return String(name.prefix(CollectionItem.maxNameLength))
        }
    }

    /// The card: "Build Ella's Lego Botanical. Has: Orchid. Wants: Bonsai. Still needs 12, such as ..."
    public var sentence: String {
        func list(_ names: [String]) -> String {
            let shown = names.prefix(5).map(ProposalSentence.clean)
            return names.count > 5 ? shown.joined(separator: ", ") + " and \(names.count - 5) more" : Recipients.list(Array(shown))
        }
        var parts = ["Build \(ProposalSentence.clean(owner.name))'s collection: \(ProposalSentence.clean(name))"]
        if !has.isEmpty { parts.append("Has \(list(has))") }
        if !wants.isEmpty { parts.append("Wants \(list(wants))") }
        if !needs.isEmpty { parts.append("Still needs \(list(needs)). The AI wrote that list from memory, so check it") }
        return parts.joined(separator: ". ")
    }

    /// Adds it to the book: to the collection of that name, if they have one, or as a new one.
    /// Something already on the list only changes from still needed, never away from had or wanted.
    /// Returns the collection's id and how it was before, for Undo.
    public func apply(to book: inout CollectionBook) throws -> (id: ItemCollection.ID, before: ItemCollection?) {
        let known = book.collections.first {
            ProfileText.folded($0.name) == ProfileText.folded(name)
                && ($0.profileID == owner.id || ($0.profileID == nil && ProfileText.folded($0.owner) == ProfileText.folded(owner.name)))
        }
        var collection = known ?? ItemCollection(name: name, owner: owner.name, profileID: owner.id)
        for (names, state) in [(has, CollectionItem.State.have), (wants, .want), (needs, .missing)] {
            for name in names {
                if let index = collection.items.firstIndex(where: { Self.key($0.name) == Self.key(name) }) {
                    if collection.items[index].state == .missing { collection.items[index].state = state }
                } else {
                    guard collection.items.count < ItemCollection.maxItems else { throw Problem.full }
                    collection.items.append(CollectionItem(name: name, state: state))
                }
            }
        }
        if known != nil {
            book.update(collection)
        } else if book.add(collection) == nil {
            throw Problem.full
        }
        return (collection.id, known)
    }
}

/// What "Ask AI to build it" asks, from the few words typed or said on a screen. Each is a question put
/// through Ask in the user's name, and each answer is a proposal that waits for a tap.
public enum AskToBuild: Sendable, Hashable {
    case collection(owner: String, named: String?)
    case recipe
    case mealWeek(days: [String])
    /// One person's profile, or several people when nil.
    case person(named: String?)
    case chores

    public static let maxWords = 500

    /// The source whose grant decides (rule 4).
    public var connector: ConnectorID {
        switch self {
        case .collection: .profiles
        case .recipe, .mealWeek: .meals
        case .person: .profiles
        case .chores: .reminders
        }
    }

    public var title: String {
        // A profile's page has the collections' one lower down, so this one says what it does.
        if case .person(.some) = self { return "Ask AI to fill it in" }
        return "Ask AI to build it"
    }

    public var placeholder: String {
        switch self {
        case .collection(_, nil): "Such as: Lego Botanical, has the orchid, wants the bonsai"
        case .collection: "Such as: add the rest of the set"
        case .recipe: "Such as: a quick veggie chilli for four"
        case .mealWeek: "Such as: easy dinners, fish on Friday, pasta for the children"
        case .person(nil): "Such as: Ella is 6, loves climbing and can't have nuts"
        case .person: "Such as: loves dinosaurs, vegetarian, National Trust member"
        case .chores: "Such as: Pip feeds the cat every day and tidies his room on Saturdays"
        }
    }

    /// Nil when nothing was typed.
    public func prompt(_ words: String) -> String? {
        let words = String(ProfileText.oneLine(words).prefix(Self.maxWords))
        guard !words.isEmpty else { return nil }
        switch self {
        case .collection(let owner, let named):
            let which = named.map { "\(owner)'s collection called \($0)" } ?? "a collection for \(owner)"
            return "Build \(which) from this: \(words). Propose one \(CollectionBuild.tool) action with every thing on its own line. "
                + "Things I said they have go in text and things I said they want go in wants. If it is a known range or set, "
                + "put the others in that range in needs from what you know, leaving out any you aren't sure exist."
        case .recipe:
            return "Write a recipe from this: \(words). Propose it as one \(MealProposal.recipeTool) action, with an amount for every "
                + "ingredient and short steps, and leave out anything the family is allergic to."
        case .mealWeek(let days):
            guard let first = days.first, let last = days.last else { return nil }
            return "Plan our meals from \(first) to \(last) from this: \(words). Propose each dish as its own \(MealProposal.planTool) action. "
                + "When some of us need something different at the same meal, propose a dish for each and name who it is for. "
                + "Use recipes from the book where they fit."
        case .person(let named):
            let who = named.map { "Fill in \($0)'s profile from this: \(words). Propose one \(ProfileBuild.tool) action. " }
                ?? "Add the people in this to our family: \(words). Propose one \(ProfileBuild.tool) action for each person. "
            return who + "Put in every allergy I named, in my words, and only what I said. Never add or guess an allergy, an age or a like."
        case .chores:
            return "Set up chores from this: \(words). Propose one \(ChoresBuild.tool) action for each person, with every chore on its own line. "
                + "Use the days and how often I said, and say once for anything I didn't say repeats."
        }
    }
}
