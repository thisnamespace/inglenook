import Foundation

// What to take on a day out (Michael, 30 Dec 2026). Plain code from the kind of place, the weather and the ages of
// the children going, then the family's own: what they added last time for that kind of place is there again, and
// what they took off stays off.

/// The family's own changes for one kind of place. Kept with the days out.
public struct OutingPack: Codable, Sendable, Hashable, Identifiable {
    public var kind: OutingKind
    public var added: [String]
    /// Suggested by Inglenook and not wanted.
    public var leftOut: [String]
    public var id: OutingKind { kind }

    public init(kind: OutingKind, added: [String] = [], leftOut: [String] = []) {
        self.kind = kind
        self.added = added
        self.leftOut = leftOut
    }
}

/// One thing to take on a day that was chosen, ticked as it goes in the bag.
public struct PackItem: Codable, Sendable, Hashable, Identifiable {
    public var name: String
    public var isIn: Bool
    public var id: String { name }

    public init(name: String, isIn: Bool = false) {
        self.name = name
        self.isIn = isIn
    }
}

public enum PackRules {
    public static let maxLength = 40
    public static let mostAdded = 20
    /// The most Inglenook suggests, so it is a list to glance at. The family's own come on top.
    static let mostSuggested = 9

    /// What Inglenook would take, before the family's own changes.
    static func suggested(for kind: OutingKind, going: [FamilyProfile], weather: WeatherDay?, on date: Date, picnic: Bool, calendar: Calendar) -> [String] {
        let children = going.filter { $0.stage == .child }
        let ages = children.compactMap { $0.age(on: date, calendar: calendar) }
        let month = calendar.component(.month, from: date)
        let swims = kind == .beach || kind == .swimming
        var list: [String] = []
        if ages.contains(where: { $0 < 3 }) { list.append(swims ? "Nappies, swim nappies and wipes" : "Nappies and wipes") }
        if ages.contains(where: { $0 < 5 }) { list.append("Spare clothes") }
        switch kind {
        case .beach:
            list += ["Swimming things", "Towels"]
            if ages.contains(where: { $0 < 11 }) { list.append("Buckets and spades") }
        case .swimming: list += ["Swimming things", "Towels"]
        case .softPlay, .trampolines: list.append("Socks")
        case .climbing: list.append("Clothes to climb in")
        case .library: list.append("Library cards and books to take back")
        default: break
        }
        if kind.outdoors {
            let isWet = (weather?.rainChance ?? 0) >= 40
            if isWet { list.append("Waterproofs") }
            if [.woodland, .farm, .park].contains(kind), isWet || month >= 10 || month <= 3 { list.append("Wellies") }
            if weather.map({ $0.high >= 20 && !isWet }) ?? (5...9).contains(month) { list.append("Sun cream and hats") }
            if let weather, weather.high < 15 { list.append(weather.high < 8 ? "Coats, hats and gloves" : "A warm layer") }
        }
        if going.contains(where: { $0.access.contains { !Set(EventNeeds.words($0.text)).isDisjoint(with: ["buggy", "pushchair", "pram"]) } }) { list.append("The buggy") }
        if picnic { list.append("The picnic and a blanket") }
        if !kind.usuallyFree, going.contains(where: { !$0.memberships.isEmpty }) { list.append("Membership cards") }
        list.append(children.isEmpty ? "Water" : "Water and snacks")
        return Array(list.prefix(mostSuggested))
    }

    /// The list for a day out: Inglenook's, without what the family took off, then what they added.
    public static func list(for kind: OutingKind, going: [FamilyProfile], weather: WeatherDay?, on date: Date, picnic: Bool = false, own: OutingPack?,
                            calendar: Calendar) -> [String] {
        let out = Set((own?.leftOut ?? []).map(ProfileText.folded))
        var seen = Set<String>()
        return (suggested(for: kind, going: going, weather: weather, on: date, picnic: picnic, calendar: calendar).filter { !out.contains(ProfileText.folded($0)) }
            + (own?.added ?? [])).filter { seen.insert(ProfileText.folded($0)).inserted }
    }

    static func clean(_ text: String) -> String { String(ProfileText.oneLine(text).prefix(maxLength)) }
}

extension OutingBook {
    public func pack(for kind: OutingKind) -> OutingPack? { packs.first { $0.kind == kind } }

    /// Something the family adds, there again next time for this kind of place.
    public mutating func take(_ thing: String, to kind: OutingKind) {
        let thing = PackRules.clean(thing), key = ProfileText.folded(thing)
        guard !key.isEmpty else { return }
        changePack(kind) { pack in
            // Back on, where Inglenook had it.
            if pack.leftOut.contains(where: { ProfileText.folded($0) == key }) {
                pack.leftOut.removeAll { ProfileText.folded($0) == key }
            } else if !pack.added.contains(where: { ProfileText.folded($0) == key }), pack.added.count < PackRules.mostAdded {
                pack.added.append(thing)
            }
        }
    }

    /// Something not to say again for this kind of place.
    public mutating func leave(_ thing: String, from kind: OutingKind) {
        let key = ProfileText.folded(thing)
        guard !key.isEmpty else { return }
        changePack(kind) { pack in
            if pack.added.contains(where: { ProfileText.folded($0) == key }) {
                pack.added.removeAll { ProfileText.folded($0) == key }
            } else if !pack.leftOut.contains(where: { ProfileText.folded($0) == key }), pack.leftOut.count < PackRules.mostAdded {
                pack.leftOut.append(PackRules.clean(thing))
            }
        }
    }

    private mutating func changePack(_ kind: OutingKind, _ change: (inout OutingPack) -> Void) {
        var pack = self.pack(for: kind) ?? OutingPack(kind: kind)
        change(&pack)
        packs.removeAll { $0.kind == kind }
        if !pack.added.isEmpty || !pack.leftOut.isEmpty { packs.append(pack) }
    }

    /// Back to Inglenook's own list for this kind of place.
    public mutating func forgetPack(_ kind: OutingKind) { packs.removeAll { $0.kind == kind } }

    /// Whether a thing is in the bag, on a day that was chosen.
    public mutating func pack(_ thing: PackItem.ID, _ isIn: Bool, for id: Outing.ID) {
        guard var outing = outings.first(where: { $0.id == id }), var list = outing.pack, let index = list.firstIndex(where: { $0.id == thing }) else { return }
        list[index].isIn = isIn
        outing.pack = list
        set(outing)
    }

    /// The day out to get ready for: tomorrow's from four in the afternoon, and today's until lunch.
    public func toPack(now: Date, calendar: Calendar) -> Outing? {
        let hour = calendar.component(.hour, from: now)
        let today = MealDay.stamp(now, calendar: calendar)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now).map { MealDay.stamp($0, calendar: calendar) }
        return outings.first { outing in
            guard let pack = outing.pack, !pack.isEmpty else { return false }
            return (outing.day == today && hour < 12) || (outing.day == tomorrow && hour >= 16)
        }
    }
}

// MARK: A picnic

public enum Picnic {
    private static let basket = ["Bread rolls", "Cheese", "Ham", "Cucumber", "Apples", "Crisps", "Flapjacks"]

    /// What to buy for one, without anything an allergy or a diet in profiles plainly rules out. A name can't
    /// say what else is in a packet, so the card still says to check the labels.
    public static func shopping(for going: [FamilyProfile]) -> [String] {
        let allergens = Set(going.flatMap(\.allergies).flatMap { Allergen.named(by: $0.text) })
        let diets = Set(going.flatMap { $0.food + $0.dislikes }.flatMap { Diet.named(by: $0.text) })
        return basket.filter { food in
            allergens.isDisjoint(with: Allergen.found(in: food).keys) && !diets.contains { $0.rulesOut(food) }
        }
    }
}
