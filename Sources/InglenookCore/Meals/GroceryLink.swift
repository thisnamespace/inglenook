import Foundation

/// Links that open a search for an item at a shop, on the user's tap. Only the item's name goes,
/// and Inglenook sends nothing itself, so this adds no host (docs/plans/meals.md, section 8): the
/// link is handed to the browser or the shop's own app, as `JourneyLink` hands a journey to a map.
///
/// The addresses were checked on 22 Dec 2026 against one write-up whose author loaded each in a
/// browser. Shops change them, so each should be tried on a phone now and then. The Co-op has no
/// product search to link to, and M&S food is sold online through Ocado.
public enum GroceryLink {
    /// True when "Find at" can be offered for this shop.
    public static func canSearch(_ shop: ShopID) -> Bool {
        url(for: "milk", at: shop) != nil
    }

    /// The shop "Find at" opens, which for M&S is Ocado.
    public static func searchName(for shop: ShopID) -> String {
        shop == .marksAndSpencer ? ShopID.ocado.name : shop.name
    }

    /// A search for the item at the shop. Nil for a shop with no search, a custom shop, or an empty name.
    public static func url(for item: String, at shop: ShopID) -> URL? {
        let term = String(item.split(whereSeparator: { $0.isNewline || $0 == " " }).joined(separator: " ").prefix(GroceryItem.maxNameLength))
        guard !term.isEmpty else { return nil }
        var parts = URLComponents()
        parts.scheme = "https"
        switch shop {
        case .tesco:
            parts.host = "www.tesco.com"
            parts.path = "/shop/en-GB/search"
            parts.queryItems = [URLQueryItem(name: "query", value: term)]
        case .sainsburys:
            parts.host = "www.sainsburys.co.uk"
            parts.path = "/groceries/search"
            parts.queryItems = [URLQueryItem(name: "searchTerm", value: term)]
        case .asda:
            // Asda takes the item in the path, so a slash in a name would split it.
            parts.host = "www.asda.com"
            parts.path = "/groceries/search/" + term.replacingOccurrences(of: "/", with: " ")
        case .morrisons:
            parts.host = "groceries.morrisons.com"
            parts.path = "/search"
            parts.queryItems = [URLQueryItem(name: "q", value: term)]
        case .waitrose:
            parts.host = "www.waitrose.com"
            parts.path = "/ecom/shop/search"
            parts.queryItems = [URLQueryItem(name: "searchTerm", value: term)]
        case .ocado, .marksAndSpencer:
            parts.host = "www.ocado.com"
            parts.path = "/search"
            parts.queryItems = [URLQueryItem(name: "q", value: shop == .marksAndSpencer ? "M&S \(term)" : term)]
        case .iceland:
            parts.host = "www.iceland.co.uk"
            parts.path = "/search"
            parts.queryItems = [URLQueryItem(name: "q", value: term)]
        case .aldi:
            parts.host = "www.aldi.co.uk"
            parts.path = "/results"
            parts.queryItems = [URLQueryItem(name: "q", value: term)]
        case .lidl:
            parts.host = "www.lidl.co.uk"
            parts.path = "/q/search"
            parts.queryItems = [URLQueryItem(name: "q", value: term)]
        case .amazonFresh:
            parts.host = "www.amazon.co.uk"
            parts.path = "/s"
            parts.queryItems = [URLQueryItem(name: "k", value: term)]
        default:
            return nil
        }
        // URLComponents leaves "+" and "&" as they are in a query value, where a shop would read them
        // as a space and a new field.
        if let query = parts.percentEncodedQuery {
            parts.percentEncodedQuery = query.replacingOccurrences(of: "+", with: "%2B")
        }
        return parts.url
    }
}

extension ShopRules {
    /// The rule for a subject and value, if the family has set one.
    public func rule(_ subject: ShopRule.Subject, _ value: String = "") -> ShopRule? {
        rules.last { $0.subject == subject && Self.same($0.subject, $0.value, value) }
    }

    /// Sets where a kind of item comes from, replacing any rule for the same thing. No shops removes the rule.
    public mutating func setRule(_ subject: ShopRule.Subject, _ value: String = "", shops chosen: [ShopID], cheapest: Bool = false) {
        rules.removeAll { $0.subject == subject && Self.same(subject, $0.value, value) }
        let kept = chosen.filter(shops.contains)
        guard !kept.isEmpty, rules.count < Self.maxRules else { return }
        rules.append(ShopRule(subject: subject, value: value, shops: kept, cheapest: cheapest && kept.count > 1))
    }

    /// Adds a shop to the ones the family uses, or takes it away along with the rules that named only it.
    public mutating func setUsed(_ shop: ShopID, _ used: Bool) {
        if used {
            if !shops.contains(shop) { shops.append(shop) }
            return
        }
        shops.removeAll { $0 == shop }
        rules = rules.compactMap { rule in
            var kept = rule
            kept.shops.removeAll { $0 == shop }
            if kept.shops.count < 2 { kept.cheapest = false }
            return kept.shops.isEmpty ? nil : kept
        }
    }

    /// The rules for single items, which moving an item by hand makes, for Settings to list.
    public var itemRules: [ShopRule] {
        rules.filter { $0.subject == .item }
    }

    private static func same(_ subject: ShopRule.Subject, _ first: String, _ second: String) -> Bool {
        switch subject {
        case .item: GroceryBuilder.key(for: first) == GroceryBuilder.key(for: second)
        case .brand: MealText.folded(first) == MealText.folded(second)
        case .aisle: first == second
        case .nameBrands, .everythingElse: true
        }
    }
}

extension GroceryList {
    /// Sets or clears the brand wanted for an item, which makes it a name-brand item for shop rules.
    public mutating func setBrand(_ brand: String?, for id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].brand = MealText.optional(brand, max: Ingredient.maxNameLength)
    }
}
