import Foundation

// How two devices' changes to one part of the vault become one (Michael, 28 Dec 2026: the devices
// work it out between them). It compares what this device holds and what arrived with what the two
// last had in common, so it knows who changed what:
// - something added on either device is on both;
// - something changed on one device is changed on both, down to a single detail of it;
// - something deleted on one device is deleted on both, unless the other changed it meanwhile;
// - the same detail changed on both keeps the later one.
// It works on plain JSON, so a new part of the vault needs nothing here.

/// Combines what two devices did to the same piece of JSON.
struct OwnDeviceCombine {
    /// The same detail was changed on both: true keeps this device's.
    var mineWins: Bool
    /// The first time this device meets the others. Nothing is known to be shared yet, so nothing
    /// counts as deleted, and totals aren't added to each other: this device may have started from a copy.
    var joining = false
    /// Settles each entry whole and not detail by detail, for when the details don't fit together.
    var whole = false
    /// Something entered on both devices, such as the same person, is one thing: this device's
    /// identifier for it, and the one that stays.
    private(set) var twins: [String: String] = [:]

    init(mineWins: Bool, joining: Bool = false, whole: Bool = false) {
        self.mineWins = mineWins
        self.joining = joining
        self.whole = whole
    }

    /// Totals that both devices add to, kept by person. What each added is added together.
    static let totals: Set<String> = ["spent", "carried"]

    /// Nil stands for something that isn't there.
    mutating func combine(base: JSONValue?, mine: JSONValue?, theirs: JSONValue?, under name: String = "") -> JSONValue? {
        if mine == theirs { return mine }
        if mine == base { return theirs }
        if theirs == base { return mine }
        // Deleted on one and changed on the other: the change stays, since it can be deleted again.
        guard let mine else { return theirs }
        guard let theirs else { return mine }
        switch (mine, theirs) {
        case (.object(let left), .object(let right)):
            return .object(objects(base: base?.fields ?? [:], left, right, under: name))
        case (.array(let left), .array(let right)):
            return .array(lists(base: base?.items ?? [], left, right))
        case (.int(let left), .int(let right)) where Self.totals.contains(name):
            if joining { return .int(max(left, right)) }
            guard case .int(let before) = base ?? .int(0) else { return pick(mine, theirs) }
            let (added, tooFar) = right.subtractingReportingOverflow(before)
            let (sum, over) = left.addingReportingOverflow(added)
            return tooFar || over ? pick(mine, theirs) : .int(sum)
        default:
            return pick(mine, theirs)
        }
    }

    private func pick(_ mine: JSONValue, _ theirs: JSONValue) -> JSONValue { mineWins ? mine : theirs }

    private mutating func objects(base: [String: JSONValue], _ mine: [String: JSONValue], _ theirs: [String: JSONValue],
                                  under name: String) -> [String: JSONValue] {
        if whole {
            let isEntry = mine["id"] != nil || theirs["id"] != nil
            // A choice with its details is written as one key, and two of them are two different choices.
            let isChoice = mine.count == 1 && theirs.count == 1 && mine.keys.first != theirs.keys.first
            if isEntry || isChoice { return mineWins ? mine : theirs }
        }
        // A price seen is one thing: the amount from one device is never put with the other's day.
        if Self.shopSeen(mine) != nil, let here = mine["seenAt"]?.number, let there = theirs["seenAt"]?.number {
            return here == there ? (mineWins ? mine : theirs) : here > there ? mine : theirs
        }
        var out: [String: JSONValue] = [:]
        for key in Set(mine.keys).union(theirs.keys) {
            // The people's totals sit one level down, each under a name.
            let under = Self.totals.contains(name) ? name : key
            if let value = combine(base: base[key], mine: mine[key], theirs: theirs[key], under: under) { out[key] = value }
        }
        if let answer = Self.answer(base: base, mine, theirs) {
            for key in Self.answerKeys { out[key] = answer[key] }
        }
        return out
    }

    /// How a check-in's day ended is one thing, never half of each device's.
    private static let answerKeys = ["outcome", "at", "addedLater", "asks", "putOffs"]

    /// One day of a check-in recorded differently on two devices: an answer beats Not marked, which only
    /// says that one device never heard it, and of two answers the first stands. A day corrected by hand
    /// is the person's own word, and beats both. Nil when it isn't one, or there is nothing to settle.
    private static func answer(base: [String: JSONValue], _ mine: [String: JSONValue], _ theirs: [String: JSONValue]) -> [String: JSONValue]? {
        guard mine["checkInID"] != nil, mine["day"] != nil, let left = mine["outcome"], let right = theirs["outcome"] else { return nil }
        func same(_ one: [String: JSONValue], _ other: [String: JSONValue]) -> Bool { answerKeys.allSatisfy { one[$0] == other[$0] } }
        // Changed on one device only since they were last in step: that change stands.
        if !base.isEmpty {
            if same(mine, base) { return theirs }
            if same(theirs, base) { return mine }
        }
        let corrected = JSONValue.bool(true)
        if (mine["addedLater"] == corrected) != (theirs["addedLater"] == corrected) { return mine["addedLater"] == corrected ? mine : theirs }
        let unanswered = JSONValue.string(CheckInOutcome.notMarked.rawValue)
        if (left == unanswered) != (right == unanswered) { return left == unanswered ? theirs : mine }
        guard let here = mine["at"]?.number, let there = theirs["at"]?.number else { return mine["at"] != nil ? mine : theirs }
        return here <= there ? mine : theirs
    }

    // MARK: Lists

    private mutating func lists(base: [JSONValue], _ mine: [JSONValue], _ theirs: [JSONValue]) -> [JSONValue] {
        guard let baseBy = Self.byIdentity(base), var mineBy = Self.byIdentity(mine), let theirsBy = Self.byIdentity(theirs) else {
            return mineWins ? mine : theirs
        }
        var mineOrder = mine.map(Self.identity)
        let theirsOrder = theirs.map(Self.identity)

        // New on both and the same thing: one entry, under the identifier that arrived.
        var spare: [String: [JSONValue]] = [:]
        for key in theirsOrder where baseBy[key] == nil && mineBy[key] == nil {
            if let twin = Self.twinKey(theirsBy[key]) { spare[twin, default: []].append(key) }
        }
        var mineTwins: [String: Int] = [:]
        for key in mineOrder where baseBy[key] == nil && theirsBy[key] == nil {
            if let twin = Self.twinKey(mineBy[key]) { mineTwins[twin, default: 0] += 1 }
        }
        for (index, key) in mineOrder.enumerated() where baseBy[key] == nil && theirsBy[key] == nil {
            guard let twin = Self.twinKey(mineBy[key]), mineTwins[twin] == 1, let found = spare[twin], found.count == 1,
                  let other = theirsBy[found[0]] else { continue }
            mineBy[found[0]] = mineBy[key]
            mineBy[key] = nil
            mineOrder[index] = found[0]
            // Lined up here, so its own identifier isn't one of the details that differ.
            if case .string(let old)? = mineBy[found[0]]?.fields?["id"], case .string(let new)? = other.fields?["id"], old != new {
                twins[old] = new
                if var fields = mineBy[found[0]]?.fields {
                    fields["id"] = .string(new)
                    mineBy[found[0]] = .object(fields)
                }
            }
        }

        var kept: [JSONValue: JSONValue] = [:]
        for key in Set(mineOrder).union(theirsOrder) {
            // While joining nothing counts as deleted, whatever a new install starts with.
            let before = joining && (mineBy[key] == nil || theirsBy[key] == nil) ? nil : baseBy[key]
            if let value = combine(base: before, mine: mineBy[key], theirs: theirsBy[key]) { kept[key] = value }
        }

        // The order of whichever device moved things, and the other's additions beside their neighbours.
        let shared = Set(baseBy.keys).intersection(theirsBy.keys)
        let theirsMoved = theirsOrder.filter(shared.contains) != base.map(Self.identity).filter(shared.contains)
        let (first, second) = theirsMoved || joining ? (theirsOrder, mineOrder) : (mineOrder, theirsOrder)
        var order = first.filter { kept[$0] != nil }
        var placed = Set(order)
        for (index, key) in second.enumerated() where kept[key] != nil && !placed.contains(key) {
            if let before = second[..<index].last(where: placed.contains), let at = order.firstIndex(of: before) {
                order.insert(key, at: at + 1)
            } else if let after = second[(index + 1)...].first(where: placed.contains), let at = order.firstIndex(of: after) {
                order.insert(key, at: at)
            } else {
                order.append(key)
            }
            placed.insert(key)
        }
        return order.compactMap { kept[$0] }
    }

    /// Nil when two entries can't be told apart, and the list is then settled whole.
    private static func byIdentity(_ list: [JSONValue]) -> [JSONValue: JSONValue]? {
        var out: [JSONValue: JSONValue] = [:]
        for item in list where out.updateValue(item, forKey: identity(item)) != nil { return nil }
        return out
    }

    /// The details that say which entry it is, for the kinds that carry no identifier of their own.
    private static let naturalKeys: [[String]] = [
        ["day", "slot"], ["checkInID", "day"], ["checkInID"], ["barcode", "standsFor"], ["kind", "itemID"], ["kind", "listID"], ["itemKey", "shop"],
        ["person", "target"]
    ]

    /// The shop of a price kept on a wish (`WishPrice`), which holds the last from each shop. Nil for
    /// anything else, a price for the shopping list among them.
    private static func shopSeen(_ fields: [String: JSONValue]) -> String? {
        guard fields["itemKey"] == nil, fields["pence"] != nil, fields["seenAt"] != nil, case .string(let shop)? = fields["shop"] else { return nil }
        return ProfileText.folded(shop)
    }

    static func identity(_ item: JSONValue) -> JSONValue {
        guard let fields = item.fields else { return item }
        if let id = fields["id"] { return .array([.string("id"), id]) }
        if let shop = shopSeen(fields) { return .array([.string("shopSeen"), .string(shop)]) }
        for keys in naturalKeys where keys.allSatisfy({ fields[$0] != nil }) {
            // A goal is one for each person, whatever its number is now.
            let naming = keys == ["person", "target"] ? ["person"] : keys
            return .array([.string(keys.joined(separator: "/"))] + naming.compactMap { fields[$0] })
        }
        return item
    }

    /// What makes two entries, each with its own identifier, the same thing entered twice: the name
    /// or the words, and whose or when it is.
    static func twinKey(_ item: JSONValue?) -> String? {
        guard let fields = item?.fields, fields["id"] != nil else { return nil }
        func text(_ value: JSONValue?) -> String? {
            guard case .string(let words)? = value else { return nil }
            let folded = ProfileText.folded(words)
            return folded.isEmpty ? nil : folded
        }
        let named = ["name", "title", "text", "what", "choreID", "event"].compactMap { text(fields[$0]) }.first
            ?? text(fields["draft"]?.fields?["name"])
            ?? text(fields["place"]?.fields?["name"])
            ?? text(fields["subject"]?.fields?["own"]?.fields?["question"])
        guard let named else { return nil }
        let details = ["owner", "person", "personID", "profile", "day", "code", "ticked", "fromPlan", "slot", "stage"].map { key -> String in
            guard let value = fields[key], value != .null else { return "" }
            return text(value) ?? String(describing: value)
        }
        return ([named] + details).joined(separator: "\u{1F}")
    }
}

extension JSONValue {
    var number: Double? {
        switch self {
        case .int(let whole): Double(whole)
        case .double(let value): value
        default: nil
        }
    }

    var items: [JSONValue]? { if case .array(let items) = self { items } else { nil } }

    init?(data: Data?) {
        guard let data, let value = try? JSONDecoder().decode(JSONValue.self, from: data) else { return nil }
        self = value
    }

    var data: Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try? encoder.encode(self)
    }
}
