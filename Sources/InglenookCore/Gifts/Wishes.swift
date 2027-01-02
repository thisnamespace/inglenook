import Foundation

// Wish lists (Michael, 29 Dec 2026): what someone in the family would like, the most they'd pay and the prices
// seen for it. The family's own entries, in the vault and listed in Settings (rule 6). No brain is shown them:
// a price is looked for with web search, from words the person has read first (`DealSearch`), and what comes
// back is kept only on a tap. A wish list is the one of these three that can be handed to someone else, so it
// holds nothing of the other two: a gift idea and what you have bought stay where they are (`GiftBook`,
// `BoughtMark`), and `WishBook` has nowhere to put either.

/// A price seen for something, and where.
public struct WishPrice: Codable, Sendable, Hashable {
    public var pence: Int
    public var shop: String
    public var seenAt: Date

    public init(pence: Int, shop: String, seenAt: Date) {
        self.pence = pence
        self.shop = String(ProfileText.oneLine(shop).prefix(40))
        self.seenAt = seenAt
    }

    /// 2499 for "£24.99", 85 for "85p". Nil for anything that isn't one plain price.
    public static func pence(in text: String) -> Int? {
        let text = text.trimmingCharacters(in: .whitespaces)
        if text.hasSuffix("p"), let pence = Int(text.dropLast()) { return pence > 0 ? pence : nil }
        guard text.filter({ $0 == "£" }).count == 1, let pence = GiftPrice.pence(in: text.replacingOccurrences(of: ",", with: "")) else { return nil }
        return pence > 0 ? pence : nil
    }
}

public struct Wish: Codable, Sendable, Hashable, Identifiable {
    public static let maxLength = 120
    public static let maxPrices = 10

    public var id: UUID
    /// Whose it is: a profile in Settings, People and invites.
    public var person: FamilyProfile.ID
    public var what: String
    /// The most they'd pay, in pence.
    public var targetPence: Int?
    /// Newest last, the last from each shop.
    public private(set) var seen: [WishPrice]
    public var addedAt: Date
    /// Set once they have it. It is off the list then, and off what is shared.
    public var gotAt: Date?

    public init(id: UUID = UUID(), person: FamilyProfile.ID, what: String, targetPence: Int? = nil, seen: [WishPrice] = [],
                addedAt: Date = Date(), gotAt: Date? = nil) {
        self.id = id
        self.person = person
        self.what = String(ProfileText.oneLine(what).prefix(Self.maxLength))
        self.targetPence = targetPence
        self.seen = seen
        self.addedAt = addedAt
        self.gotAt = gotAt
    }

    public mutating func see(_ price: WishPrice) {
        guard price.pence > 0 else { return }
        seen.removeAll { ProfileText.folded($0.shop) == ProfileText.folded(price.shop) }
        seen.append(price)
        // Two devices may each have added some, in any order.
        seen.sort { $0.seenAt < $1.seenAt }
        if seen.count > Self.maxPrices { seen.removeFirst(seen.count - Self.maxPrices) }
    }

    public mutating func forget(_ price: WishPrice) { seen.removeAll { $0 == price } }

    public var pricesNewestFirst: [WishPrice] { seen.sorted { $0.seenAt > $1.seenAt } }

    /// The lowest of the prices seen, and of two the same the newer.
    public var lowest: WishPrice? { seen.min { $0.pence != $1.pence ? $0.pence < $1.pence : $0.seenAt > $1.seenAt } }

    /// True once a price seen is no more than they'd pay.
    public var isAtTarget: Bool {
        guard let targetPence, let lowest else { return false }
        return lowest.pence <= targetPence
    }

    /// "Up to £20. Seen for £24.99 at Meadow Toys on 29 Dec, £4.99 over." Nil with neither.
    public func priceLine(calendar: Calendar = .current) -> String? {
        var parts: [String] = []
        if let targetPence { parts.append("Up to \(GiftPrice.text(targetPence)).") }
        if let lowest {
            var line = "Seen for \(GiftPrice.text(lowest.pence)) at \(lowest.shop) on \(PriceCheck.dayText(lowest.seenAt, calendar: calendar))"
            if let targetPence {
                let over = lowest.pence - targetPence
                line += over > 0 ? ", \(GiftPrice.text(over)) over" : ", which is within it"
            }
            parts.append(line + ".")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    /// Words to start a search for its price from. The person reads and changes them before they go.
    public var searchWords: String { what + " price UK" }
}

/// Everyone's wishes.
public struct WishBook: Codable, Sendable, Equatable {
    public static let most = 500

    public private(set) var wishes: [Wish]

    public init(wishes: [Wish] = []) { self.wishes = wishes }

    public static let empty = WishBook()

    enum CodingKeys: String, CodingKey { case wishes }

    /// One this build can't read is dropped, not the rest.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        wishes = (try? c.decodeIfPresent([Lenient<Wish>].self, forKey: .wishes))?.compactMap(\.value) ?? []
    }

    public func wish(_ id: Wish.ID) -> Wish? { wishes.first { $0.id == id } }

    /// Still wanted, in the order they were added.
    public func open(for person: FamilyProfile.ID) -> [Wish] { wishes.filter { $0.person == person && $0.gotAt == nil } }

    /// Those for someone no longer in People: one device deleted them as another added a wish. Shown, so each
    /// can still be read and deleted (rule 6).
    public func leftBehind(by people: [FamilyProfile]) -> [Wish] {
        let known = Set(people.map(\.id))
        return wishes.filter { !known.contains($0.person) }
    }

    /// What they have now, the newest first.
    public func got(by person: FamilyProfile.ID) -> [Wish] {
        wishes.filter { $0.person == person && $0.gotAt != nil }.sorted { ($0.gotAt ?? .distantPast) > ($1.gotAt ?? .distantPast) }
    }

    /// Adds something they'd like, once. Nil when there is nothing to add, no room, or it is there already.
    @discardableResult
    public mutating func add(_ what: String, for person: FamilyProfile.ID, targetPence: Int? = nil, at now: Date = Date()) -> Wish? {
        let wish = Wish(person: person, what: what, targetPence: targetPence, addedAt: now)
        guard !wish.what.isEmpty, wishes.count < Self.most,
              !open(for: person).contains(where: { ProfileText.folded($0.what) == ProfileText.folded(wish.what) }) else { return nil }
        wishes.append(wish)
        return wish
    }

    public mutating func change(_ id: Wish.ID, _ edit: (inout Wish) -> Void) {
        guard let index = wishes.firstIndex(where: { $0.id == id }) else { return }
        edit(&wishes[index])
    }

    public mutating func delete(_ id: Wish.ID) { wishes.removeAll { $0.id == id } }

    /// Those of someone put back in People.
    mutating func putBack(_ back: [Wish]) {
        let here = Set(wishes.map(\.id))
        wishes += back.filter { !here.contains($0.id) }.prefix(max(0, Self.most - wishes.count))
    }

    /// Forgets someone whose profile was deleted.
    public mutating func forget(_ person: FamilyProfile.ID) { wishes.removeAll { $0.person == person } }

    /// The list as it is handed to someone else, by the person's own tap in the share sheet: what is still
    /// wanted, and about what it costs. Never what they'd pay, and never a gift idea.
    public func shareText(for person: FamilyProfile) -> String {
        let lines = open(for: person.id).map { wish in "- " + wish.what + (wish.lowest.map { ", about \(GiftPrice.text($0.pence))" } ?? "") }
        return ([Possessive.of(person.name) + " wish list"] + lines).joined(separator: "\n")
    }
}
