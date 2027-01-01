import Foundation

// A photo of the fridge (Michael, 30 Dec 2026: "you confirm each item, and the photo isn't kept"). Apple's model on the
// device names foods in a picture, or Claude if asked (`FridgePhotoAsk`), and those names are untrusted: a picture can hold any words. Each is only a
// suggestion until the person says it is in, changes it or skips it. A use by is never read from a picture. Nothing
// here is `Codable`, so neither a picture nor a suggestion can be written into the vault.

/// Where the photo was taken, which says what a food in it is likely to be. Rice in the fridge has been cooked.
public enum FoodPlace: String, Codable, Sendable, CaseIterable, Hashable {
    case fridge, cupboard, freezer

    public var label: String {
        switch self {
        case .fridge: "Fridge"
        case .cupboard: "Cupboard"
        case .freezer: "Freezer"
        }
    }
}

/// One food named from a photo, waiting to be confirmed.
public struct FridgeFind: Sendable, Hashable, Identifiable {
    public enum State: Sendable, Hashable { case waiting, confirmed, skipped }

    public let id: UUID
    public let place: FoodPlace
    public internal(set) var state = State.waiting
    /// As it stands in the field.
    public var name: String
    /// "500 g" or "half", as typed. Empty when nobody says.
    public var amount = ""
    /// Only ever typed or confirmed by the person, as "2027-01-04".
    public var useBy: String?
    public var boughtOn: String?
    public var needsUsing: Bool
    /// The food whose use by, put down before, was offered here to be confirmed or taken off.
    var offeredFor: String?

    private static let cooked: Set<String> = [
        "leftover", "cooked", "roast", "roasted", "boiled", "fried", "mashed", "mash", "baked", "grilled", "curry", "stew", "casserole", "bolognese",
        "risotto", "soup", "lasagne", "pie", "quiche", "takeaway"
    ]
    /// Bought dry, so in a fridge they have been cooked.
    private static let dry: Set<String> = ["rice", "pasta", "spaghetti", "penne", "noodle", "couscous", "lentil", "quinoa"]

    /// Cooked food, whose days count. It can't be told from a picture when it was cooked, so it takes a date.
    public var isCooked: Bool {
        // A tin of soup in the cupboard is no more cooked than a bag of rice.
        guard place != .cupboard else { return false }
        let words = Set(MealText.folded(name).split { !$0.isLetter }.map { MealText.singular(String($0)) })
        return !words.isDisjoint(with: Self.cooked) || place == .fridge && !words.isDisjoint(with: Self.dry)
    }

    /// Whether children wait for its age, as it stands.
    public var needsAgeForAChild: Bool {
        guard useBy == nil, boughtOn == nil else { return false }
        return PantryItem(name: name, amount: PantryItem.amount(typed: amount, of: name) ?? GroceryAmount(), origin: .photo, seenOn: "",
                          isFrozen: place == .freezer).needsAgeForAChild
    }

    init(name: String, place: FoodPlace, needsUsing: Bool) {
        id = UUID()
        self.name = name
        self.place = place
        self.needsUsing = needsUsing
    }
}

/// The foods found in a few photos, and what the person has said of each.
public struct FridgeFinds: Sendable, Equatable {
    public static let most = 40
    public static let mostPhotos = 4

    public private(set) var finds: [FridgeFind] = []

    public init() {}

    public var waiting: Int { finds.filter { $0.state == .waiting }.count }
    public var confirmed: Int { finds.filter { $0.state == .confirmed }.count }

    /// Takes in the names a model gave. Only something short that reads as a food's name is shown, each food once.
    /// What was noted of it before is put beside it to be confirmed: how much, and a use by the person gave.
    /// - Returns: how many were new.
    @discardableResult
    public mutating func add(_ names: [String], from place: FoodPlace, needUsing: Bool = false, beside pantry: Pantry) -> Int {
        var added = 0
        for words in names where finds.count < Self.most {
            guard let name = PlateFood.name(from: words) else { continue }
            let food = PantryFood.key(for: name)
            guard !food.isEmpty, Aisle.guess(for: name) != .household,
                  !finds.contains(where: { PantryFood.key(for: $0.name) == food && $0.place == place }) else { continue }
            var find = FridgeFind(name: name.prefix(1).uppercased() + name.dropFirst(), place: place, needsUsing: needUsing)
            let before = pantry.items.filter { $0.food == food && $0.isFrozen == (place == .freezer) && !$0.isDoubtful }
            if before.count == 1 { find.amount = before[0].howMuch ?? "" }
            find.useBy = before.compactMap(\.useBy).min()
            find.offeredFor = find.useBy == nil ? nil : food
            finds.append(find)
            added += 1
        }
        return added
    }

    /// Changes one that is waiting.
    public mutating func change(_ find: FridgeFind) {
        guard let index = finds.firstIndex(where: { $0.id == find.id }), finds[index].state == .waiting else { return }
        var find = find
        find.state = .waiting
        find.name = String(find.name.filter { !$0.isNewline }.prefix(GroceryItem.maxNameLength))
        finds[index] = find
    }

    /// The person says it is in. Returns why it can't be taken as it stands, or nil when it was.
    public mutating func confirm(_ id: FridgeFind.ID) -> String? {
        guard let index = finds.firstIndex(where: { $0.id == id }) else { return nil }
        let find = finds[index]
        guard find.name.contains(where: \.isLetter), !PantryFood.key(for: find.name).isEmpty else { return "Say what it is first." }
        guard PantryItem.amount(typed: find.amount, of: find.name) != nil else { return "That amount couldn't be read. Try 500 g, 2 tins or half, or leave it empty." }
        // A frozen one has stopped its clock, and one with a date has its own.
        if find.isCooked, find.place != .freezer, find.useBy == nil {
            return "This looks cooked, and a photo can't say when. Give it a use by, or skip it and add it from the meal it came from."
        }
        finds[index].state = .confirmed
        return nil
    }

    public mutating func skip(_ id: FridgeFind.ID) { set(.skipped, for: id) }

    /// Opens one again, to change it.
    public mutating func reopen(_ id: FridgeFind.ID) { set(.waiting, for: id) }

    private mutating func set(_ state: FridgeFind.State, for id: FridgeFind.ID) {
        guard let index = finds.firstIndex(where: { $0.id == id }) else { return }
        finds[index].state = state
    }

    /// What the person confirmed, and nothing else.
    func confirmedItems(today: String) -> [(find: FridgeFind, item: PantryItem)] {
        finds.filter { $0.state == .confirmed }.compactMap { find in
            guard let amount = PantryItem.amount(typed: find.amount, of: find.name) else { return nil }
            let item = PantryItem(name: find.name, amount: amount, origin: .photo, seenOn: today, boughtOn: find.boughtOn, useBy: find.useBy,
                                  isFrozen: find.place == .freezer, needsUsing: find.needsUsing)
            return (find, item)
        }
    }
}
