import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Meals and groceries, step 9 (docs/plans/meals.md, section 6): what is on a packet, by its barcode,
// from Open Food Facts. A source of its own, off by default, with one host. Only the barcode goes.
// Each label looked up is kept in the vault, so the same product is never asked for twice, and can
// stand for an ingredient or a shopping item by name: then its allergens are checked and its
// figures counted in place of a guess from the name.

/// A product barcode: EAN-8, UPC-A, EAN-13 or GTIN-14.
public enum Barcode {
    /// The digits, if they make a barcode with a correct check digit. Spaces and dashes are dropped.
    public static func clean(_ text: String) -> String? {
        let digits = text.filter { !$0.isWhitespace && $0 != "-" }
        guard [8, 12, 13, 14].contains(digits.count), digits.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        let numbers = digits.compactMap(\.wholeNumberValue)
        // From the right, the digits before the check digit weigh 3, 1, 3, 1 and so on.
        let sum = numbers.dropLast().reversed().enumerated().reduce(0) { $0 + $1.element * ($1.offset % 2 == 0 ? 3 : 1) }
        guard (10 - sum % 10) % 10 == numbers.last else { return nil }
        return digits
    }
}

/// The figures a packet gives for 100 g or 100 ml. Any may be missing.
public struct LabelFigures: Codable, Sendable, Hashable {
    public var kcal: Double?
    public var protein: Double?
    public var fat: Double?
    public var carbohydrate: Double?
    public var sugars: Double?
    public var fibre: Double?
    public var saturates: Double?
    public var salt: Double?

    public init(kcal: Double? = nil, protein: Double? = nil, fat: Double? = nil, carbohydrate: Double? = nil,
                sugars: Double? = nil, fibre: Double? = nil, saturates: Double? = nil, salt: Double? = nil) {
        self.kcal = kcal
        self.protein = protein
        self.fat = fat
        self.carbohydrate = carbohydrate
        self.sugars = sugars
        self.fibre = fibre
        self.saturates = saturates
        self.salt = salt
    }

    /// True when the packet gave its energy, which is the least a count needs.
    public var hasEnergy: Bool { kcal != nil }

    public var nutrition: Nutrition {
        var result = Nutrition()
        result.kcal = kcal ?? 0
        result.protein = protein ?? 0
        result.fat = fat ?? 0
        result.carbohydrate = carbohydrate ?? 0
        result.sugars = sugars ?? 0
        result.fibre = fibre ?? 0
        result.saturates = saturates ?? 0
        result.salt = salt ?? 0
        return result
    }

    /// "539 kcal, protein 6.3 g, fat 31 g", for the things the packet gave.
    public var line: String {
        let parts: [(TrackPick, Double?)] = [(.calories, kcal), (.protein, protein), (.carbohydrate, carbohydrate), (.sugars, sugars),
                                             (.fat, fat), (.saturates, saturates), (.fibre, fibre), (.salt, salt)]
        return parts.compactMap { pick, amount in
            amount.map { pick == .calories ? pick.text($0) : "\(pick.label.lowercased()) \(pick.text($0))" }
        }.joined(separator: ", ")
    }
}

/// One product's label, as Open Food Facts gave it.
public struct FoodLabel: Codable, Sendable, Hashable, Identifiable {
    public static let maxNameLength = 80

    public var barcode: String
    public var name: String
    public var brand: String
    /// The pack size as written: "400 g".
    public var quantity: String
    public var figures: LabelFigures
    public var allergens: [Allergen]
    /// Allergens the packet says it may contain traces of.
    public var traces: [Allergen]
    /// The ingredient or shopping item this product is, by name: "baked beans". Empty until set.
    public var standsFor: String
    public var seenAt: Date

    public var id: String { barcode }

    public init(barcode: String, name: String, brand: String = "", quantity: String = "", figures: LabelFigures = LabelFigures(),
                allergens: [Allergen] = [], traces: [Allergen] = [], standsFor: String = "", seenAt: Date) {
        self.barcode = barcode
        self.name = name
        self.brand = brand
        self.quantity = quantity
        self.figures = figures
        self.allergens = allergens
        self.traces = traces
        self.standsFor = standsFor
        self.seenAt = seenAt
    }

    /// "Heinz Beanz, 415 g".
    public var title: String {
        let shown = name.isEmpty ? "Product \(barcode)" : name
        let branded = brand.isEmpty || MealText.folded(shown).contains(MealText.folded(brand)) ? shown : "\(brand) \(shown)"
        return quantity.isEmpty ? branded : "\(branded), \(quantity)"
    }

    /// "Contains milk, soya. May contain tree nuts." or that the packet lists none.
    public var allergenLine: String {
        var parts: [String] = []
        if !allergens.isEmpty { parts.append("Contains \(allergens.map(\.label).joined(separator: ", ")).") }
        if !traces.isEmpty { parts.append("May contain \(traces.map(\.label).joined(separator: ", ")).") }
        return parts.isEmpty ? "No allergens listed for it. That isn't the same as none: read the pack." : parts.joined(separator: " ")
    }
}

public enum FoodLabels {
    public static let host = "world.openfoodfacts.org"
    public static let maxLabels = 300

    /// Open Food Facts asks every app to say who it is and how to reach its maker, so they can
    /// write about a fault instead of blocking the app. One address for the app, the same on every
    /// install, saying nothing about the user. The repository's issues, where a fault can be
    /// reported in the open (Michael's decision, 22 Dec 2026).
    public static let contact = "https://github.com/thisnamespace/inglenook/issues"
    public static let userAgent = "Inglenook/0.4 (\(contact))"

    public static let credit = "Product details are from Open Food Facts, under the Open Database Licence. Anyone can add to it, so it has gaps and mistakes: the pack is right when the two differ."

    /// The lookup for one barcode. Only the barcode and the app's own name go. Nil for a bad barcode.
    public static func request(for barcode: String) -> URLRequest? {
        guard let code = Barcode.clean(barcode) else { return nil }
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = host
        parts.path = "/api/v2/product/\(code)"
        parts.queryItems = [URLQueryItem(name: "fields", value: "code,product_name,brands,quantity,nutriments,allergens_tags,traces_tags")]
        guard let url = parts.url else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 30
        return request
    }

    public enum Problem: Error, Equatable, Sendable {
        case unreadable
    }

    /// Reads a reply. Nil when Open Food Facts doesn't know the product.
    public static func label(from data: Data, barcode: String, at now: Date = Date()) throws -> FoodLabel? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw Problem.unreadable }
        guard (json["status"] as? Int) == 1, let product = json["product"] as? [String: Any] else { return nil }
        let figures = product["nutriments"] as? [String: Any] ?? [:]
        func amount(_ key: String, upTo limit: Double) -> Double? {
            let value = (figures[key] as? Double) ?? (figures[key] as? String).flatMap(Double.init)
            guard let value, value.isFinite, value >= 0, value <= limit else { return nil }
            return value
        }
        func text(_ key: String, _ length: Int) -> String {
            String(MealText.oneLine(product[key] as? String ?? "").prefix(length))
        }
        // The first brand named: "Ferrero, Nutella" is Ferrero's.
        let brand = text("brands", 120).split(separator: ",").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        return FoodLabel(
            barcode: barcode, name: text("product_name", FoodLabel.maxNameLength), brand: String(brand.prefix(40)),
            quantity: text("quantity", 30),
            // No food has more than 900 kcal or 100 g of anything in 100 g.
            figures: LabelFigures(kcal: amount("energy-kcal_100g", upTo: 900), protein: amount("proteins_100g", upTo: 100),
                                  fat: amount("fat_100g", upTo: 100), carbohydrate: amount("carbohydrates_100g", upTo: 100),
                                  sugars: amount("sugars_100g", upTo: 100), fibre: amount("fiber_100g", upTo: 100),
                                  saturates: amount("saturated-fat_100g", upTo: 100), salt: amount("salt_100g", upTo: 100)),
            allergens: allergens(fromTags: product["allergens_tags"] as? [String] ?? []),
            traces: allergens(fromTags: product["traces_tags"] as? [String] ?? []), seenAt: now)
    }

    private static let tags: [String: Allergen] = [
        "gluten": .cereals, "crustaceans": .crustaceans, "eggs": .eggs, "fish": .fish, "peanuts": .peanuts,
        "soybeans": .soya, "milk": .milk, "nuts": .treeNuts, "celery": .celery, "mustard": .mustard,
        "sesame-seeds": .sesame, "sulphur-dioxide-and-sulphites": .sulphites, "lupin": .lupin, "molluscs": .molluscs
    ]

    /// Open Food Facts' tags, such as "en:milk", as the 14 allergens, in their usual order.
    public static func allergens(fromTags found: [String]) -> [Allergen] {
        let named = Set(found.compactMap { tag in tags[String(tag.split(separator: ":").last ?? "")] })
        return Allergen.allCases.filter(named.contains)
    }
}

extension MealBook {
    /// The label that stands for an ingredient or item of this name, if one does.
    public func label(for name: String) -> FoodLabel? {
        let key = GroceryBuilder.key(for: name)
        guard !key.isEmpty else { return nil }
        return labels.first { !$0.standsFor.isEmpty && GroceryBuilder.key(for: $0.standsFor) == key }
    }

    public func label(barcode: String) -> FoodLabel? {
        labels.first { $0.barcode == barcode }
    }

    /// Keeps a label, in place of an older one for the same barcode. A name stands for one product
    /// at a time, so an older label for the same name lets go of it.
    public mutating func keep(_ label: FoodLabel) {
        var label = label
        label.standsFor = String(MealText.oneLine(label.standsFor).prefix(GroceryItem.maxNameLength))
        labels.removeAll { $0.barcode == label.barcode }
        let key = GroceryBuilder.key(for: label.standsFor)
        if !key.isEmpty {
            for index in labels.indices where GroceryBuilder.key(for: labels[index].standsFor) == key { labels[index].standsFor = "" }
        }
        labels.insert(label, at: 0)
        if labels.count > FoodLabels.maxLabels { labels.removeLast(labels.count - FoodLabels.maxLabels) }
    }

    public mutating func forgetLabel(_ barcode: String) {
        labels.removeAll { $0.barcode == barcode }
    }
}
