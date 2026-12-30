import Foundation

// Meals and groceries, step 1 (docs/plans/meals.md, section 8): which shop each item comes from.
// Rules are plain data in the vault, applied by plain code, most specific first. A rule's answer is
// a shop, or "cheapest of" a set of shops, which needs prices a brain's web search has seen.

/// A shop the family uses. The known ones have fixed ids; a butcher or a market is `custom`.
public struct ShopID: RawRepresentable, Codable, CodingKeyRepresentable, Sendable, Hashable, Identifiable {
    public var rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public var id: String { rawValue }

    public static let tesco = ShopID(rawValue: "tesco")
    public static let sainsburys = ShopID(rawValue: "sainsburys")
    public static let asda = ShopID(rawValue: "asda")
    public static let morrisons = ShopID(rawValue: "morrisons")
    public static let waitrose = ShopID(rawValue: "waitrose")
    public static let ocado = ShopID(rawValue: "ocado")
    public static let coop = ShopID(rawValue: "coop")
    public static let iceland = ShopID(rawValue: "iceland")
    public static let marksAndSpencer = ShopID(rawValue: "mands")
    public static let aldi = ShopID(rawValue: "aldi")
    public static let lidl = ShopID(rawValue: "lidl")
    public static let amazonFresh = ShopID(rawValue: "amazonfresh")

    /// Every shop Inglenook knows by name, in the order Settings lists them.
    public static let known: [ShopID] = [.tesco, .sainsburys, .asda, .morrisons, .waitrose, .ocado, .coop, .iceland,
                                         .marksAndSpencer, .aldi, .lidl, .amazonFresh]

    private static let customPrefix = "custom:"
    public static let maxCustomNameLength = 30

    /// Somewhere else the family shops, named by them: "Butcher", "Saturday market".
    public static func custom(_ name: String) -> ShopID {
        ShopID(rawValue: customPrefix + String(MealText.oneLine(name).prefix(maxCustomNameLength)))
    }

    public var isCustom: Bool { rawValue.hasPrefix(Self.customPrefix) }

    public var name: String {
        if isCustom { return String(rawValue.dropFirst(Self.customPrefix.count)) }
        switch self {
        case .tesco: return "Tesco"
        case .sainsburys: return "Sainsbury's"
        case .asda: return "Asda"
        case .morrisons: return "Morrisons"
        case .waitrose: return "Waitrose"
        case .ocado: return "Ocado"
        case .coop: return "Co-op"
        case .iceland: return "Iceland"
        case .marksAndSpencer: return "M&S Food"
        case .aldi: return "Aldi"
        case .lidl: return "Lidl"
        case .amazonFresh: return "Amazon Fresh"
        default: return rawValue
        }
    }
}

/// One rule: a kind of item, and where it comes from.
public struct ShopRule: Codable, Sendable, Hashable, Identifiable {
    /// What a rule is about, most specific first.
    public enum Subject: String, Codable, Sendable, CaseIterable, Hashable, Comparable {
        /// One item by name: "oat milk".
        case item
        /// One brand by name: "Heinz".
        case brand
        /// Every name-brand item, whichever brand.
        case nameBrands
        /// A whole aisle: "Fresh fruit and veg".
        case aisle
        /// Everything no other rule covers.
        case everythingElse

        private var rank: Int { Self.allCases.firstIndex(of: self) ?? 0 }

        public static func < (lhs: Subject, rhs: Subject) -> Bool { lhs.rank < rhs.rank }
    }

    public var id: UUID
    public var subject: Subject
    /// The item's name, the brand's name or the aisle's raw value. Empty for the other subjects.
    public var value: String
    /// One shop, or the set to compare when `cheapest` is true. The first is the fallback when no
    /// prices have been seen.
    public var shops: [ShopID]
    public var cheapest: Bool

    public init(id: UUID = UUID(), subject: Subject, value: String = "", shops: [ShopID], cheapest: Bool = false) {
        self.id = id
        self.subject = subject
        self.value = value
        self.shops = shops
        self.cheapest = cheapest
    }

    public static func item(_ name: String, at shop: ShopID) -> ShopRule {
        ShopRule(subject: .item, value: name, shops: [shop])
    }

    public static func aisle(_ aisle: Aisle, at shop: ShopID) -> ShopRule {
        ShopRule(subject: .aisle, value: aisle.rawValue, shops: [shop])
    }

    public static func everythingElse(at shop: ShopID) -> ShopRule {
        ShopRule(subject: .everythingElse, shops: [shop])
    }

    /// As Settings shows it: "Fruit and veg: Waitrose", "Name brands: cheapest of Tesco, Asda".
    public var line: String {
        let what: String
        switch subject {
        case .item, .brand: what = value
        case .nameBrands: what = "Name brands"
        case .aisle: what = Aisle(rawValue: value)?.label ?? value
        case .everythingElse: what = "Everything else"
        }
        let names = shops.map(\.name).joined(separator: ", ")
        return cheapest && shops.count > 1 ? "\(what): cheapest of \(names)" : "\(what): \(shops.first?.name ?? "no shop")"
    }

    func matches(_ item: GroceryItem) -> Bool {
        switch subject {
        case .item: GroceryBuilder.key(for: value) == item.key
        case .brand: item.brand.map { MealText.folded($0) == MealText.folded(value) } ?? false
        case .nameBrands: !(item.brand ?? "").isEmpty
        case .aisle: value == item.aisle.rawValue
        case .everythingElse: true
        }
    }
}

/// A price a brain's web search found for an item at a shop. Kept in the vault as a price seen
/// (rule 6), and listed in What Inglenook knows.
public struct PriceSeen: Codable, Sendable, Hashable {
    /// How long a price is trusted before it is checked again.
    public static let freshFor: TimeInterval = 7 * 24 * 60 * 60

    /// The item's key, as `GroceryBuilder.key(for:)` makes it.
    public var itemKey: String
    public var shop: ShopID
    /// The price of the pack, in pence.
    public var pence: Int
    /// Pence for each 100 g, 100 ml or single item, so packs of different sizes compare fairly.
    /// Nil when the size wasn't known, when the pack price is compared instead.
    public var unitPence: Double?
    public var seenAt: Date

    public init(itemKey: String, shop: ShopID, pence: Int, unitPence: Double? = nil, seenAt: Date) {
        self.itemKey = itemKey
        self.shop = shop
        self.pence = pence
        self.unitPence = unitPence
        self.seenAt = seenAt
    }

    public func isFresh(at now: Date) -> Bool {
        let age = now.timeIntervalSince(seenAt)
        return age >= 0 && age <= Self.freshFor
    }

    /// "£3.00" or "85p".
    public var text: String { Self.pounds(pence) }

    public static func pounds(_ pence: Int) -> String {
        guard pence >= 100 else { return "\(max(pence, 0))p" }
        let rest = pence % 100
        return "£\(pence / 100).\(rest < 10 ? "0" : "")\(rest)"
    }
}

/// Where one item landed, and why.
public struct ShopPlacement: Sendable, Hashable {
    /// Nil when no rule gives a shop: the item stays on the everything list only.
    public var shop: ShopID?
    /// The rule that decided it.
    public var ruleID: UUID?
    /// True when a "cheapest of" rule had no fresh prices and fell back to its first shop.
    public var pricesNotChecked: Bool
    /// The fresh prices compared, cheapest first.
    public var compared: [PriceSeen]

    /// "Asda £3.00 (Tesco £3.50)" for a cheapest rule with prices; nil otherwise.
    public var why: String? {
        guard let best = compared.first else { return nil }
        let others = compared.dropFirst().map { "\($0.shop.name) \($0.text)" }
        return "\(best.shop.name) \(best.text)" + (others.isEmpty ? "" : " (\(others.joined(separator: ", ")))")
    }
}

/// One shop's list: a view of the everything list.
public struct ShopList: Sendable, Hashable, Identifiable {
    /// Nil for items no rule places.
    public var shop: ShopID?
    /// In aisle order, then by name.
    public var items: [GroceryItem]
    /// The pack prices of the items with a fresh price here, added up. Nil when none has one.
    public var roughTotalPence: Int?

    public var id: String { shop?.rawValue ?? "" }

    /// "Waitrose (6)", counting what is still to buy.
    public var title: String {
        "\(shop?.name ?? "No shop yet") (\(items.filter { !$0.ticked }.count))"
    }
}

/// The family's shops and the rules that place items in them.
public struct ShopRules: Codable, Sendable, Hashable {
    public static let maxRules = 100

    /// The shops the family uses. Only these appear in rules and comparisons.
    public var shops: [ShopID]
    public var rules: [ShopRule]

    public init(shops: [ShopID] = [], rules: [ShopRule] = []) {
        self.shops = shops
        self.rules = rules
    }

    /// Where an item comes from. The most specific matching rule wins, and among equals the one
    /// added last, so moving an item by hand overrides an older rule for it. Shops the family no
    /// longer uses are ignored.
    public func placement(for item: GroceryItem, prices: [PriceSeen] = [], at now: Date = Date()) -> ShopPlacement {
        let used = Set(shops)
        // Moved for this time only, because the usual shop didn't have it.
        if let buyAt = item.buyAt, used.contains(buyAt) {
            return ShopPlacement(shop: buyAt, ruleID: nil, pricesNotChecked: false, compared: [])
        }
        let candidates = rules.enumerated()
            .filter { $0.element.matches(item) && $0.element.shops.contains(where: used.contains) }
            .sorted { first, second in
                first.element.subject != second.element.subject ? first.element.subject < second.element.subject
                                                                : first.offset > second.offset
            }
        guard let rule = candidates.first?.element else {
            return ShopPlacement(shop: nil, ruleID: nil, pricesNotChecked: false, compared: [])
        }
        let choices = rule.shops.filter(used.contains)
        guard rule.cheapest, choices.count > 1 else {
            return ShopPlacement(shop: choices.first, ruleID: rule.id, pricesNotChecked: false, compared: [])
        }

        // The newest fresh price at each shop in the rule.
        var latest: [ShopID: PriceSeen] = [:]
        for price in prices where price.itemKey == item.key && choices.contains(price.shop) && price.isFresh(at: now) {
            if let held = latest[price.shop], held.seenAt >= price.seenAt { continue }
            latest[price.shop] = price
        }
        // Unit prices compare fairly across pack sizes, so they are used only when every shop has one.
        let byUnit = !latest.isEmpty && latest.values.allSatisfy { $0.unitPence != nil }
        let compared = choices.compactMap { latest[$0] }.sorted { first, second in
            let a = byUnit ? first.unitPence ?? 0 : Double(first.pence), b = byUnit ? second.unitPence ?? 0 : Double(second.pence)
            return a < b
        }
        guard let best = compared.first else {
            return ShopPlacement(shop: choices.first, ruleID: rule.id, pricesNotChecked: true, compared: [])
        }
        return ShopPlacement(shop: best.shop, ruleID: rule.id, pricesNotChecked: false, compared: compared)
    }

    /// The everything list as a list for each shop, in the family's shop order, with anything no
    /// rule places at the end. An item sits on exactly one.
    public func shopLists(for list: GroceryList, prices: [PriceSeen] = [], at now: Date = Date()) -> [ShopList] {
        var byShop: [ShopID?: [GroceryItem]] = [:]
        var totals: [ShopID?: Int] = [:]
        for item in list.items {
            let placement = placement(for: item, prices: prices, at: now)
            byShop[placement.shop, default: []].append(item)
            guard let shop = placement.shop, !item.ticked else { continue }
            let price = placement.compared.first { $0.shop == shop }
                ?? prices.filter { $0.itemKey == item.key && $0.shop == shop && $0.isFresh(at: now) }.max { $0.seenAt < $1.seenAt }
            if let price { totals[shop, default: 0] += price.pence }
        }
        let aisles = Aisle.allCases
        func sorted(_ items: [GroceryItem]) -> [GroceryItem] {
            items.sorted { first, second in
                let a = aisles.firstIndex(of: first.aisle) ?? 0, b = aisles.firstIndex(of: second.aisle) ?? 0
                return a != b ? a < b : first.name.localizedCaseInsensitiveCompare(second.name) == .orderedAscending
            }
        }
        let order: [ShopID?] = shops.map { Optional($0) } + [nil]
        return order.compactMap { shop in
            guard let items = byShop[shop], !items.isEmpty else { return nil }
            return ShopList(shop: shop, items: sorted(items), roughTotalPence: totals[shop])
        }
    }

    /// Remembers that an item was moved to a shop by hand, as a rule for that item.
    public mutating func move(_ item: GroceryItem, to shop: ShopID) {
        rules.removeAll { $0.subject == .item && GroceryBuilder.key(for: $0.value) == item.key }
        rules.append(.item(item.name, at: shop))
        if !shops.contains(shop) { shops.append(shop) }
    }

    /// Shops with only a few things still to buy, when there is more than one shop to visit. A
    /// separate trip or delivery charge usually costs more than the saving, so the list offers to
    /// move them.
    public static func smallBaskets(in lists: [ShopList], upTo limit: Int = 2) -> [ShopList] {
        let open = lists.filter { $0.shop != nil && $0.items.contains { !$0.ticked } }
        guard open.count > 1 else { return [] }
        let small = open.filter { $0.items.filter { !$0.ticked }.count <= limit }
        // If every shop is small, none is the odd one out.
        return small.count == open.count ? [] : small
    }
}
