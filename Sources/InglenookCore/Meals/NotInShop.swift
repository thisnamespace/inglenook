import Foundation

// "Didn't have it": a shop was out of something on the list (docs/plans/meals.md, section 8). It is either
// kept for the next shop, out of the way of what is left to find today, or bought at another shop this
// time. Neither changes a shop rule: moving an item for good is "Buy at" on the item.

/// When and where an item couldn't be had. Goes with the item.
public struct MissedItem: Codable, Sendable, Hashable {
    /// The shop, or nil when the family has none set up.
    public var shop: ShopID?
    public var at: Date

    public init(shop: ShopID?, at: Date) {
        self.shop = shop
        self.at = at
    }
}

extension GroceryItem {
    /// Set aside for the next shop. It comes back to the list by itself the day after, or once what was
    /// bought is cleared.
    public func isForNextShop(at now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard !ticked, buyAt == nil, let missed else { return false }
        return calendar.isDate(missed.at, inSameDayAs: now)
    }

    /// "Tesco didn't have it, so it's for the next shop." Nil when it hasn't been missed.
    public func missedNote(at now: Date = Date(), calendar: Calendar = .current) -> String? {
        guard !ticked, let missed else { return nil }
        let what = missed.shop.map { "\($0.name) didn't have it" } ?? "It wasn't in the shop"
        if let buyAt { return "\(what), so it's at \(buyAt.name) this time." }
        return isForNextShop(at: now, calendar: calendar) ? "\(what), so it's for the next shop."
            : "\(what) on \(PriceCheck.dayText(missed.at, calendar: calendar))."
    }
}

extension GroceryList {
    /// Keeps an item for the next shop, on the user's tap.
    public mutating func keepForNextShop(_ id: UUID, missedAt shop: ShopID?, at now: Date = Date()) {
        guard let index = items.firstIndex(where: { $0.id == id && !$0.ticked }) else { return }
        items[index].missed = MissedItem(shop: shop, at: now)
        items[index].buyAt = nil
    }

    /// Buys an item at another shop this time.
    public mutating func buy(_ id: UUID, at other: ShopID, missedAt shop: ShopID?, at now: Date = Date()) {
        guard other != shop, let index = items.firstIndex(where: { $0.id == id && !$0.ticked }) else { return }
        items[index].missed = MissedItem(shop: shop, at: now)
        items[index].buyAt = other
    }

    /// Puts it back as it was before a shop was out of it.
    public mutating func forgetMissed(_ id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].missed = nil
        items[index].buyAt = nil
    }

    /// Clears what has been bought, after a shop. What was kept for the next one is back on the list.
    public mutating func finishShop() {
        removeTicked()
        for index in items.indices where items[index].buyAt == nil { items[index].missed = nil }
    }

    /// What is left to find today, by aisle, without what is kept for the next shop.
    public func toFindByAisle(at now: Date = Date(), calendar: Calendar = .current) -> [(aisle: Aisle, items: [GroceryItem])] {
        toBuyByAisle.compactMap { group in
            let items = group.items.filter { !$0.isForNextShop(at: now, calendar: calendar) }
            return items.isEmpty ? nil : (aisle: group.aisle, items: items)
        }
    }

    /// What is kept for the next shop, by name.
    public func forNextShop(at now: Date = Date(), calendar: Calendar = .current) -> [GroceryItem] {
        items.filter { $0.isForNextShop(at: now, calendar: calendar) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}
