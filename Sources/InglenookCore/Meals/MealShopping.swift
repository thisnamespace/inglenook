import Foundation

// Meals and groceries, step 5 (docs/plans/meals.md, section 7): building the list from the plan,
// the cupboard, and the list as the app shows it.

/// How much someone eats, as Settings offers it.
public enum PortionChoice: Double, CaseIterable, Sendable, Hashable {
    case half = 0.5, threeQuarters = 0.75, one = 1, oneAndAHalf = 1.5, two = 2

    public var label: String {
        switch self {
        case .half: "Half a portion"
        case .threeQuarters: "Three quarters"
        case .one: "One portion"
        case .oneAndAHalf: "One and a half"
        case .two: "Two portions"
        }
    }

    /// For one dish: "Usual, half a portion".
    public static func usual(_ size: Double) -> String {
        let words = nearest(to: size).label
        return "Usual, " + words.prefix(1).lowercased() + words.dropFirst()
    }

    /// The nearest choice to a size, for showing one that was set some other way.
    public static func nearest(to size: Double) -> PortionChoice {
        allCases.min { abs($0.rawValue - size) < abs($1.rawValue - size) } ?? .one
    }
}

/// What building the list from the plan would do, for the preview.
public struct GroceryProposal: Sendable, Hashable {
    public var days: [String]
    public var needs: GroceryNeeds
    public var diff: GroceryDiff
}

extension MealBook {
    /// Everyone's usual portion: an adult portion each and half for a child, unless Settings says otherwise.
    public func portionSizes(people: [FamilyProfile]) -> PortionSizes {
        var sizes = PortionSizes(profiles: people)
        for (person, size) in portions.sizes { sizes.sizes[person] = size }
        return sizes
    }

    /// What the meals on these days need, and what that would change on the list. Nothing is
    /// changed until `list.apply` is called with the diff, on the user's tap.
    ///
    /// With Use what we have on, what is in is left out, and what was bought is part of that (`Pantry`).
    /// - Parameter visitors: anyone counted in for a meal is bought for too, and stays out of the plan.
    public func proposal(for days: [String], people: [FamilyProfile], visitors: VisitorBook = .empty, now: Date = Date(),
                         calendar: Calendar = .current) -> GroceryProposal {
        let all = GroceryBuilder.needs(for: visitors.countedIn(plan, recipes: recipes), days: days, recipes: recipes, portions: portionSizes(people: people),
                                         cupboard: Set(cupboard))
        let needs = leavingOutWhatIsIn(all, people: people, today: MealDay.stamp(now, calendar: calendar))
        return GroceryProposal(days: days, needs: needs, diff: list.diff(toCover: needs.toBuy, ticksCover: !countsWhatIsIn))
    }

    /// Adds a staple to the cupboard, once. Returns false when there is nothing to add or no room.
    @discardableResult
    public mutating func addToCupboard(_ name: String) -> Bool {
        let clean = String(MealText.oneLine(name).prefix(GroceryItem.maxNameLength))
        let key = GroceryBuilder.key(for: clean)
        guard !key.isEmpty, cupboard.count < Self.maxCupboardItems,
              !cupboard.contains(where: { GroceryBuilder.key(for: $0) == key }) else { return false }
        cupboard.append(clean)
        cupboard.sort { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        return true
    }

    public mutating func removeFromCupboard(_ name: String) {
        let key = GroceryBuilder.key(for: name)
        cupboard.removeAll { GroceryBuilder.key(for: $0) == key }
    }
}

extension GroceryList {
    /// What is still to buy, grouped by aisle in shop order and then by name.
    public var toBuyByAisle: [(aisle: Aisle, items: [GroceryItem])] {
        Aisle.allCases.compactMap { aisle in
            let items = items.filter { !$0.ticked && $0.aisle == aisle }
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            return items.isEmpty ? nil : (aisle, items)
        }
    }

    /// What has been ticked off, by name.
    public var bought: [GroceryItem] {
        items.filter(\.ticked).sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public mutating func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
    }

    /// Undo after a delete: the same item, unless it is on the list again already.
    public mutating func putBack(_ item: GroceryItem) {
        let key = GroceryBuilder.key(for: item.name)
        guard !items.contains(where: { $0.id == item.id || (!$0.ticked && GroceryBuilder.key(for: $0.name) == key) }) else { return }
        items.append(item)
    }

    /// "12 to buy", "1 to buy", or "Empty".
    public var summary: String {
        let open = items.filter { !$0.ticked }.count
        return open == 0 ? (items.isEmpty ? "Empty" : "All bought") : "\(open) to buy"
    }
}

extension GroceryItem {
    /// Why it is on the list, on one line: "For Cottage pie and Bolognese", "Added by Alex".
    public func why(calendar: Calendar) -> String {
        var dishes: [String] = []
        var others: [String] = []
        for reason in reasons {
            switch reason {
            case .meal(_, _, let dish): if !dishes.contains(dish) { dishes.append(dish) }
            default: if !others.contains(reason.text) { others.append(reason.text) }
            }
        }
        var parts: [String] = []
        if !dishes.isEmpty {
            let shown = dishes.prefix(3)
            let list = shown.count == 1 ? shown[0] : shown.dropLast().joined(separator: ", ") + " and " + (shown.last ?? "")
            parts.append("For " + list + (dishes.count > 3 ? " and \(dishes.count - 3) more" : ""))
        }
        parts += others
        return parts.joined(separator: ". ")
    }
}
