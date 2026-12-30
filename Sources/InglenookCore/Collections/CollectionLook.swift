import Foundation

// What a collection's page and its shelf say about it (Michael, 27 Dec 2026): how complete it is, what is
// left to find and which pictures stand for it. Plain counting, so it is here and tested on Linux.

/// The filters along the top of a collection.
public enum CollectionFilter: String, CaseIterable, Sendable, Hashable, Identifiable {
    case all, have, want, missing, swaps

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: "All"
        case .have: "Has"
        case .want: "Wanted"
        case .missing: "Still needed"
        case .swaps: "To swap"
        }
    }

    public func takes(_ item: CollectionItem) -> Bool {
        switch self {
        case .all: true
        case .have: item.state == .have
        case .want: item.state == .want
        case .missing: item.state == .missing
        case .swaps: item.spares > 0
        }
    }
}

extension CollectionItem {
    /// How many they could swap or give away: all but one of the ones they have.
    public var spares: Int { state == .have ? max((count ?? 1) - 1, 0) : 0 }

    /// "Has it", "Has 2", "Wanted", "Still needed": the state in words, never by colour alone.
    public var stateWords: String {
        switch state {
        case .have: spares > 0 ? "Has \(spares + 1)" : "Has it"
        case .want: "Wanted"
        case .missing: "Still needed"
        }
    }

    /// What stands in for a picture: its code when that is short enough to read, or its first letter.
    public var standIn: String {
        if let code = code?.value, code.count <= 7 { return code }
        return name.first { $0.isLetter || $0.isNumber }.map { String($0).uppercased() } ?? "?"
    }
}

extension ItemCollection {
    /// How many they have. Two of one thing count once: it is how much of the set is found.
    public var haveCount: Int { items.count { $0.state == .have } }

    /// Whether it is measured against a list: a catalogue's, or one with something still to find. Without
    /// one, "17 of 17" would claim a set is complete that nobody has listed.
    public var hasList: Bool { catalogue != nil || items.contains { $0.state != .have } }

    /// "7 of 12", "17", or "Empty".
    public var shortCount: String {
        if items.isEmpty { return "Empty" }
        return hasList ? "\(haveCount) of \(items.count)" : "\(items.count)"
    }

    /// "Ella has 7 of 12", "Ella has all 12", "Ella has 17".
    public var progressWords: String {
        guard !items.isEmpty else { return "Nothing in it yet" }
        guard hasList else { return "\(owner) has \(items.count)" }
        return haveCount == items.count ? "\(owner) has all \(items.count)" : "\(owner) has \(haveCount) of \(items.count)"
    }

    /// 0 to 1 of the list, or nil without one.
    public var progress: Double? {
        items.isEmpty || !hasList ? nil : Double(haveCount) / Double(items.count)
    }

    /// "£78 to finish", from the prices known, saying so when some aren't. Leaves out what you've bought.
    /// Nil when nothing is left or no price is known.
    public var toFinish: String? {
        let left = missing()
        let prices = left.compactMap(\.knownPence)
        guard !prices.isEmpty else { return nil }
        let total = CollectionWords.price(prices.reduce(0, +))
        return prices.count == left.count ? "\(total) to finish" : "\(total) to finish, \(left.count - prices.count) with no price"
    }

    public func count(_ filter: CollectionFilter) -> Int { items.count(where: filter.takes) }

    /// The filters worth a tap: All, then each that has something in it, once there are two kinds to choose from.
    public var filters: [CollectionFilter] {
        let filled = CollectionFilter.allCases.filter { $0 != .all && count($0) > 0 }
        return filled.count > 1 ? [.all] + filled : []
    }

    /// What is on show, in the list's own order.
    public func items(_ filter: CollectionFilter, searching words: String = "") -> [CollectionItem] {
        items(searching: words).filter(filter.takes)
    }

    /// The things whose pictures stand for it on the shelf: ones they have first, then any other. None
    /// without a picture: first letters in their place ("C, S, L") said nothing (Michael, 29 Dec 2026).
    public func covers(_ limit: Int = 3) -> [CollectionItem] {
        let pictured = items.filter { $0.picture != nil }
        let ordered = pictured.filter { $0.state == .have } + pictured.filter { $0.state != .have }
        return Array(ordered.prefix(limit))
    }

    /// The things with no picture yet, for taking them one after another: the ones they have first, since
    /// those are to hand, then the rest. Without the ones passed over.
    public func withoutPicture(skipping passed: Set<CollectionItem.ID> = []) -> [CollectionItem] {
        let bare = items.filter { $0.picture == nil && !passed.contains($0.id) }
        return bare.filter { $0.state == .have } + bare.filter { $0.state != .have }
    }
}

/// "Has she got it?" as it is typed or scanned: the answer in a line, and what it is about.
public struct CollectionLookUp: Sendable, Hashable {
    public struct Match: Sendable, Hashable, Identifiable {
        public let item: CollectionItem
        public let collectionID: ItemCollection.ID
        public let owner: String
        public let collectionName: String
        public var id: CollectionItem.ID { item.id }
    }

    /// "Yes, Ella has it", "No, Ella wants it", "No, Ella still needs it". Nil while there is no one answer.
    public let answer: String?
    /// The one thing it is, or the few it might be, or what is left within a budget.
    public let matches: [Match]
    /// Set when the words were a budget: "under £25".
    public let budgetPence: Int?
    /// Nothing on the list has these words, and `matches` are the nearest to them: "Did you mean ...?"
    public let isGuess: Bool

    public static let maxMatches = 30

    /// - Parameter scanned: true for a barcode the camera read, which is a code and never part of a name.
    public init(_ words: String, in collections: [ItemCollection], scanned: Bool = false) {
        let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
        func match(_ item: CollectionItem, _ collection: ItemCollection) -> Match {
            Match(item: item, collectionID: collection.id, owner: collection.owner, collectionName: collection.name)
        }
        guard !words.isEmpty else {
            answer = nil; matches = []; budgetPence = nil; isGuess = false
            return
        }
        if !scanned, let budget = CollectionAnswers.budget(in: words) {
            answer = nil
            budgetPence = budget
            isGuess = false
            matches = Self.under(budget, in: collections)
            return
        }
        budgetPence = nil
        let exact = collections.compactMap { collection in collection.item(matching: words).map { match($0, collection) } }
        if !exact.isEmpty {
            matches = exact
            isGuess = false
            // The same thing in two people's collections has two answers, one under each.
            answer = exact.count == 1 ? Self.answer(exact[0]) : nil
            return
        }
        answer = nil
        let found = scanned ? [] : Array(collections.flatMap { collection in
            collection.items(searching: words).map { match($0, collection) }
        }.prefix(Self.maxMatches))
        guard found.isEmpty, !scanned else {
            matches = found
            isGuess = false
            return
        }
        matches = Array(collections.flatMap { collection in collection.suggestions(for: words).map { match($0, collection) } }.prefix(6))
        isGuess = !matches.isEmpty
    }

    public static func answer(_ match: Match) -> String {
        switch match.item.state {
        case .have: "Yes, \(match.owner) has it"
        case .want: "No, \(match.owner) wants it"
        case .missing: "No, \(match.owner) still needs it"
        }
    }

    /// What is left to find for no more than this, wanted things first, then the cheapest.
    public static func under(_ pence: Int, in collections: [ItemCollection]) -> [Match] {
        let found = collections.flatMap { collection in
            collection.missing(under: pence).filter { $0.knownPence != nil }
                .map { Match(item: $0, collectionID: collection.id, owner: collection.owner, collectionName: collection.name) }
        }
        let wanted = found.filter { $0.item.state == .want }, rest = found.filter { $0.item.state != .want }
        func cheapest(_ matches: [Match]) -> [Match] { matches.sorted { ($0.item.knownPence ?? 0, $0.item.name) < ($1.item.knownPence ?? 0, $1.item.name) } }
        return Array((cheapest(wanted) + cheapest(rest)).prefix(maxMatches))
    }

    /// Round amounts to offer as one tap, only those that would show something new.
    public static func budgets(in collections: [ItemCollection]) -> [Int] {
        var offered: [Int] = [], seen = 0
        for pence in [500, 1_000, 2_500, 5_000, 10_000] {
            let found = collections.reduce(0) { $0 + $1.missing(under: pence).count { $0.knownPence != nil } }
            if found > seen { offered.append(pence); seen = found }
        }
        return offered
    }
}
