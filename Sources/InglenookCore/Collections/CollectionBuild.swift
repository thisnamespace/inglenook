import Foundation

/// "Ask AI to build it" for a collection (Michael, 26 Dec 2026): a sentence, such as "Lego Botanical,
/// she has the orchid and wants the bonsai", becomes the whole list, and the brain is shown only that
/// sentence. Fix, on a collection's own page, needs no words: the brain is shown that one collection's name
/// and each thing's name and number, and works out what to put right and what is missing (Michael, 28 Dec
/// 2026). Never a price, a note or what was bought. What it drafts waits for a tap (rule 4).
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
    /// Names in the collection to put right. Each changes a name and nothing else about the thing.
    public var fixes: [Fix]

    /// One name put right: "Orkid" to "Orchid".
    public struct Fix: Sendable, Hashable {
        public let was: String
        public let now: String
        /// As it is shown, and how it is told apart from the rest of the draft.
        public var words: String { "\(was) to \(now)" }
    }

    /// Between the two names in a line of `fixes`.
    static let arrow = "=>"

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
        var fixed = Set<String>()
        fixes = Array((arguments["fixes"] ?? "").replacingOccurrences(of: "\u{2192}", with: Self.arrow)
            .split(whereSeparator: \.isNewline).compactMap { line -> Fix? in
                let sides = String(line).components(separatedBy: Self.arrow)
                guard sides.count == 2, let was = Self.lines(sides[0] + Self.wholeLines).first,
                      let now = Self.lines(sides[1] + Self.wholeLines).first, was != now,
                      fixed.insert(ProfileText.folded(was)).inserted else { return nil }
                return Fix(was: was, now: now)
            }.prefix(Self.maxItems))
        // A name put right is in the collection already, so it isn't added as well.
        fixes.forEach { seen.insert(Self.key($0.now)) }
        has = things("text")
        wants = things("wants")
        needs = things("needs")
        guard !has.isEmpty || !wants.isEmpty || !needs.isEmpty || !fixes.isEmpty else { throw Problem.nothing }
    }

    static let wholeLines = "\n;"

    /// Everything it would add, each once.
    public var all: [String] { has + wants + needs }

    /// The proposal's arguments without the things the user switched off.
    public func arguments(leavingOut names: Set<String>, from arguments: [String: String]) -> [String: String] {
        var kept = arguments
        for (key, list) in [("text", has), ("wants", wants), ("needs", needs)] {
            let rest = list.filter { !names.contains($0) }
            kept[key] = rest.isEmpty ? nil : rest.joined(separator: "\n") + Self.wholeLines
        }
        let left = fixes.filter { !names.contains($0.words) }
        kept["fixes"] = left.isEmpty ? nil : left.map { "\($0.was) \(Self.arrow) \($0.now)" }.joined(separator: "\n")
        return kept
    }

    /// What Fix asks: the collection as it is, and to put it right and complete it without being told how.
    public static func fixPrompt(_ collection: ItemCollection) -> String {
        let whose = "\(ProfileText.oneLine(collection.owner))'s collection called \(ProfileText.oneLine(collection.name))"
        let rest = "Work out which range or set it is from its name\(collection.items.isEmpty ? "" : " and what is in it"), and put everything else in that range "
            + "in needs, one on each line, from what you know. Leave out any you aren't sure exist. Leave text and wants out: only the family says what they have or want. "
            + "In your reply, say in a sentence or two what you did, and which range you took it to be."
        guard let things = shown(collection.items) else {
            return "Fill in \(whose), which is empty. Propose one \(tool) action. " + rest
        }
        return "Put right and complete \(whose). Propose one \(tool) action. Look at each thing in it, below, with its maker's number when there is one. "
            + "Where a name is misspelt, vague, shortened or not the real product's name, and you are sure which it is, put it right in fixes: the name exactly as it is below, "
            + "without the number, then \(arrow), then the full right name, one on each line. Don't change one that is already right, and never guess. "
            + rest + " Don't add anything that is below already.\nIn the collection now:\n" + things
    }

    /// What is in a collection already, to go with a sentence about it: the same as Fix sends, and no more.
    static func alreadyThere(_ items: [CollectionItem]) -> String {
        guard let things = shown(items) else { return " There is nothing in it yet." }
        return " Don't add anything that is below already. Where I ask for a name to be put right, put it in fixes: the name exactly as it is below, "
            + "without the number, then \(arrow), then the right name, one on each line. "
            + "In the collection now, in the order they were added:\n" + things
    }

    /// Each thing's name, with its maker's number, up to `mostShown` characters, saying so when some are left
    /// out. A price, a note, a barcode and what was bought never are.
    static func shown(_ items: [CollectionItem]) -> String? {
        var room = mostShown, shown: [String] = []
        for item in items {
            let line = ProfileText.oneLine(item.name) + (item.code.map { " (\($0.value))" } ?? "")
            guard line.count + 1 <= room else { break }
            room -= line.count + 1
            shown.append(line)
        }
        guard !shown.isEmpty else { return nil }
        let left = items.count - shown.count
        return shown.joined(separator: "\n") + (left > 0 ? "\n(and \(left) more that aren't listed here)" : "")
    }

    static let mostShown = 4000

    /// The words that tell one thing from another, so "the Orchid" and "orchid" are one.
    private static func key(_ name: String) -> Set<String> {
        let words = CollectionWords.core(name)
        return words.isEmpty ? [ProfileText.folded(name)] : words
    }

    /// One thing on each line, or separated by commas when it is all on one. A product code a brain
    /// gives is left out: a wrong one would answer "has she got this?" wrongly in a shop.
    /// - Note: a list Inglenook wrote itself ends in `wholeLines`, so a single name with a comma in it
    ///   isn't split.
    static func lines(_ text: String) -> [String] {
        let rows = text.split(whereSeparator: { $0.isNewline || $0 == ";" }).map(String.init)
        let parts = rows.count == 1 && !text.hasSuffix(wholeLines) ? rows[0].split(separator: ",").map(String.init) : rows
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
        if !fixes.isEmpty { parts.append("Changes \(list(fixes.map(\.words)))") }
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
        for fix in fixes {
            // Only a thing that is there, by its name as it was, and never to a name something else has.
            guard let index = collection.items.firstIndex(where: { ProfileText.folded($0.name) == ProfileText.folded(fix.was) }),
                  !collection.items.indices.contains(where: { $0 != index && ProfileText.folded(collection.items[$0].name) == ProfileText.folded(fix.now) })
            else { continue }
            collection.items[index].name = fix.now
        }
        for (names, state) in [(has, CollectionItem.State.have), (wants, .want), (needs, .missing)] {
            for name in names {
                // By its name, or by what those words were said to mean before.
                let meant = collection.remembered(name)?.id
                if let index = collection.items.firstIndex(where: { Self.key($0.name) == Self.key(name) || $0.id == meant }) {
                    if collection.items[index].state == .missing { collection.items[index].state = state }
                } else {
                    guard collection.items.count < ItemCollection.maxItems else { throw Problem.full }
                    collection.items.append(CollectionItem(name: name, state: state))
                }
            }
        }
        // Nothing it named is there, so there is nothing to change or to start.
        guard !collection.items.isEmpty else { throw Problem.nothing }
        if known != nil {
            book.update(collection)
        } else if book.add(collection) == nil {
            throw Problem.full
        }
        return (collection.id, known)
    }
}
