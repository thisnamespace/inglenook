import Foundation

// Things the family usually buys, such as milk and bananas: a list they make themselves, offered when a
// shopping list is made and never put on it without a tap. Not learned from what is bought, so it needs no
// learning switch (rule 6). A staple in the cupboard is the other way round: that one is left off the list.

extension MealBook {
    public static let maxUsuals = 100

    /// Whether the family said they usually buy this.
    public func isUsual(_ name: String) -> Bool {
        let key = GroceryBuilder.key(for: name)
        return usuals.contains { GroceryBuilder.key(for: $0) == key }
    }

    /// Adds something they usually buy, once. Returns false when there is nothing to add or no room.
    @discardableResult
    public mutating func addUsual(_ name: String) -> Bool {
        let clean = String(MealText.oneLine(name).prefix(GroceryItem.maxNameLength))
        guard !GroceryBuilder.key(for: clean).isEmpty, usuals.count < Self.maxUsuals, !isUsual(clean) else { return false }
        usuals.append(clean)
        usuals.sort { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        return true
    }

    public mutating func removeUsual(_ name: String) {
        let key = GroceryBuilder.key(for: name)
        usuals.removeAll { GroceryBuilder.key(for: $0) == key }
    }

    /// What to offer now: what they usually buy that isn't on the list, to buy or just bought.
    public var usualsToOffer: [String] {
        let onList = Set(list.items.map(\.key))
        return usuals.filter { !onList.contains(GroceryBuilder.key(for: $0)) }
    }
}
