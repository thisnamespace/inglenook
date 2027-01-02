import Foundation

// What the children wear, what they need, and what is put away for later. All of it is said, typed or tapped by an
// adult, kept in the vault with the rest of the house, and shown to no brain. A child's own device shows none of it.

/// A size someone is in, and the day it was noted.
public struct WornSize: Codable, Sendable, Hashable, Identifiable {
    /// "Clothes", "Shoes", "Coat", or whatever was typed.
    public internal(set) var what: String
    public internal(set) var size: String
    public internal(set) var noted: String

    public var id: String { MealText.folded(what) }
    var isShoes: Bool { ClothesKind.of(what) == .shoes }
    /// "Shoes, size 9", "Clothes, age 4 to 5".
    public var line: String { "\(what), \(ClothesSays.size(size, shoes: isShoes))" }

    public static let clothes = "Clothes", shoes = "Shoes", coat = "Coat"
    /// Those with a row of their own, in order.
    public static let usual = [clothes, shoes, coat]
}

/// Something to get, in a size. It says nothing of whose it is once it leaves for the shopping list.
public struct NeededThing: Codable, Sendable, Hashable, Identifiable {
    public internal(set) var id: UUID
    public internal(set) var what: String
    /// Empty when no size is known.
    public internal(set) var size: String

    public var isShoes: Bool { ClothesKind.of(what) == .shoes }
    /// "Pyjamas, age 5 to 6".
    public var line: String { size.isEmpty ? what : "\(what), \(ClothesSays.size(size, shoes: isShoes))" }
}

public enum StillFits: String, Codable, Sendable, CaseIterable, Hashable, Identifiable {
    case fine, small, need

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .fine: "Fine"
        case .small: "Getting small"
        case .need: "Need more"
        }
    }
}

/// One child's sizes, what they need, and the last look through.
public struct ChildClothes: Codable, Sendable, Hashable, Identifiable {
    public static let weeksRange = 2...26

    /// Their profile.
    public let id: FamilyProfile.ID
    public internal(set) var sizes: [WornSize]
    public internal(set) var needed: [NeededThing]
    /// By `ClothesKind`.
    var fits: [String: StillFits]
    /// How often to say their shoes are worth a look. Nil, as it starts, is never.
    public internal(set) var shoeWeeks: Int?
    var shoesLooked: String?

    init(id: FamilyProfile.ID) {
        self.id = id
        sizes = []
        needed = []
        fits = [:]
    }

    enum CodingKeys: String, CodingKey { case id, sizes, needed, fits, shoeWeeks, shoesLooked }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        sizes = (try c.decodeIfPresent([Lenient<WornSize>].self, forKey: .sizes) ?? []).compactMap(\.value)
        needed = (try c.decodeIfPresent([Lenient<NeededThing>].self, forKey: .needed) ?? []).compactMap(\.value)
        fits = (try c.decodeIfPresent([String: Lenient<StillFits>].self, forKey: .fits) ?? [:]).compactMapValues(\.value)
        shoeWeeks = try c.decodeIfPresent(Int.self, forKey: .shoeWeeks)
        shoesLooked = try c.decodeIfPresent(String.self, forKey: .shoesLooked)
    }

    /// Nothing noted yet.
    public static func none(_ id: FamilyProfile.ID) -> ChildClothes { ChildClothes(id: id) }

    public func size(_ what: String) -> WornSize? { sizes.first { $0.id == MealText.folded(what) } }
    public func fit(_ kind: ClothesKind) -> StillFits? { fits[kind.rawValue] }

    /// The size to buy something in: its own if one was noted, their shoes or coat, or else their clothes.
    func size(for what: String) -> WornSize? {
        if let own = size(what) { return own }
        switch ClothesKind.of(what) {
        case .shoes: return size(WornSize.shoes)
        case .coat: return size(WornSize.coat) ?? size(WornSize.clothes)
        default: return size(WornSize.clothes)
        }
    }

    var isEmpty: Bool { sizes.isEmpty && needed.isEmpty && fits.isEmpty && shoeWeeks == nil }
}

/// Hand-me-downs, or something bought ahead: what size, who for and where it is.
public struct StoredClothes: Codable, Sendable, Hashable, Identifiable {
    public static let maxLength = 80

    public internal(set) var id: UUID
    /// "Winter coat". Empty for a box of all sorts.
    public internal(set) var what: String
    public internal(set) var size: String
    public internal(set) var isShoes: Bool
    /// Nil is whoever reaches the size.
    public internal(set) var forWhom: FamilyProfile.ID?
    /// "Box in the loft".
    public internal(set) var place: String
    /// Whom it has been said for, so it is said once.
    var said: [FamilyProfile.ID]

    /// "Winter coat, box in the loft".
    public var words: String {
        let parts = [what, place].filter { !$0.isEmpty }
        return parts.isEmpty ? (isShoes ? "Shoes" : "Clothes") : parts.joined(separator: ", ")
    }
}

/// What a child has just moved on from, until someone says what to do with it.
public struct GrownOutOf: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    public let child: FamilyProfile.ID
    public let size: String
    public let isShoes: Bool

    /// "Pass on or sell the age 3 to 4 clothes": no name, since it goes in Reminders.
    public var toDo: String { "Pass on or sell the \(isShoes ? "size \(size) shoes" : "\(size) clothes")" }
}

/// A moment in the year when a look through helps.
public enum ClothesSeason: String, CaseIterable, Sendable, Hashable {
    case term, cold, summer

    public var words: String {
        switch self {
        case .term: "A new term is coming. Do the school or nursery things still fit?"
        case .cold: "Colder weather is coming. Do the coats and wellies still fit?"
        case .summer: "Summer is coming. Do the sun hats and swim things still fit?"
        }
    }

    /// A few weeks before, as month and day.
    private var window: ClosedRange<Int> {
        switch self {
        case .term: 808...831
        case .cold: 920...1015
        case .summer: 501...525
        }
    }

    static func now(_ now: Date, calendar: Calendar) -> ClothesSeason? {
        let parts = calendar.dateComponents([.month, .day], from: now)
        let day = (parts.month ?? 0) * 100 + (parts.day ?? 0)
        return allCases.first { $0.window.contains(day) }
    }
}

/// The one line about clothes for home, when nothing else about the house is waiting.
public enum ClothesLine: Sendable, Hashable {
    case putAway(StoredClothes, FamilyProfile)
    /// `keepFor` is a younger child, when there is one.
    case grownOutOf(GrownOutOf, FamilyProfile, keepFor: FamilyProfile?)
    case shoes([FamilyProfile])
    case season(ClothesSeason, key: String)
}

/// Everything kept about clothes. Empty, and saying nothing, on a fresh install.
public struct ClothesBook: Codable, Sendable, Equatable {
    static let most = 60

    public internal(set) var children: [ChildClothes]
    public internal(set) var stored: [StoredClothes]
    public internal(set) var outgrown: [GrownOutOf]
    /// A line before a new term, cold weather and summer. Off until switched on.
    public var saysSeasons: Bool
    /// The last few seasons put away, by name and year.
    var seen: [String]

    public init() {
        children = []
        stored = []
        outgrown = []
        saysSeasons = false
        seen = []
    }

    public static let empty = ClothesBook()

    enum CodingKeys: String, CodingKey { case children, stored, outgrown, saysSeasons, seen }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        children = ((try? c.decodeIfPresent([Lenient<ChildClothes>].self, forKey: .children)) ?? []).compactMap(\.value)
        stored = ((try? c.decodeIfPresent([Lenient<StoredClothes>].self, forKey: .stored)) ?? []).compactMap(\.value)
        outgrown = ((try? c.decodeIfPresent([Lenient<GrownOutOf>].self, forKey: .outgrown)) ?? []).compactMap(\.value)
        saysSeasons = (try? c.decodeIfPresent(Bool.self, forKey: .saysSeasons)) ?? false
        seen = (try? c.decodeIfPresent([String].self, forKey: .seen)) ?? []
    }

    /// The children it is about: none on a device that is a child's own.
    public static func children(in profiles: ProfileBook) -> [FamilyProfile] {
        profiles.ownerProfile?.stage == .child ? [] : profiles.people.filter { $0.stage == .child }
    }

    public func child(_ id: FamilyProfile.ID) -> ChildClothes { children.first { $0.id == id } ?? ChildClothes(id: id) }

    private mutating func change(_ id: FamilyProfile.ID, _ change: (inout ChildClothes) -> Void) {
        var clothes = child(id)
        change(&clothes)
        let place = children.firstIndex { $0.id == id }
        if let place, clothes.isEmpty {
            children.remove(at: place)
        } else if let place {
            children[place] = clothes
        } else if !clothes.isEmpty {
            children.append(clothes)
        }
    }

    // MARK: Sizes

    /// Notes the size someone is in. An empty one is taken off. Moving up a size in clothes or shoes leaves what they
    /// had to be kept or passed on.
    public mutating func note(_ size: String, what: String, for id: FamilyProfile.ID, now: Date, calendar: Calendar) {
        let what = HouseBook.capitalised(String(MealText.oneLine(what).prefix(StoredClothes.maxLength)))
        guard !what.isEmpty else { return }
        let shoes = ClothesKind.of(what) == .shoes, read = ClothesSize(size, shoes: shoes)
        let worn = WornSize(what: what, size: read.words, noted: MealDay.stamp(now, calendar: calendar))
        let before = child(id).size(what)
        change(id) { clothes in
            clothes.sizes.removeAll { $0.id == worn.id }
            if !worn.size.isEmpty { clothes.sizes.append(worn) }
            if worn.what == WornSize.shoes { clothes.shoesLooked = worn.noted }
        }
        guard let before, [WornSize.clothes, WornSize.shoes].contains(worn.what), read.isAfter(ClothesSize(before.size, shoes: shoes)) else { return }
        outgrown.removeAll { $0.child == id && $0.isShoes == shoes }
        outgrown.append(GrownOutOf(id: UUID(), child: id, size: before.size, isShoes: shoes))
    }

    // MARK: Needed

    /// Puts something on what they need, in the size they are in or the next one up. Already there, its size is brought
    /// up to date.
    @discardableResult
    public mutating func need(_ what: String, sizeUp: Bool, for id: FamilyProfile.ID, now: Date = Date(), calendar: Calendar = .current) -> NeededThing? {
        let today = MealDay.stamp(now, calendar: calendar)
        let what = HouseBook.capitalised(String(MealText.oneLine(what).prefix(StoredClothes.maxLength)))
        guard what.contains(where: \.isLetter) else { return nil }
        let shoes = ClothesKind.of(what) == .shoes
        var size = child(id).size(for: what)?.size ?? ""
        if sizeUp { size = ClothesSize(size, shoes: shoes).next?.words ?? "" }
        var thing = NeededThing(id: UUID(), what: what, size: size)
        change(id) { clothes in
            if let index = clothes.needed.firstIndex(where: { MealText.folded($0.what) == MealText.folded(what) }) {
                clothes.needed[index].size = size
                thing = clothes.needed[index]
            } else if clothes.needed.count < Self.most {
                clothes.needed.append(thing)
            }
            if let kind = ClothesKind.of(what) { clothes.fits[kind.rawValue] = .need }
            if shoes { clothes.shoesLooked = today }
        }
        return thing
    }

    /// The next size up for something needed.
    public mutating func sizeUp(_ thing: NeededThing.ID, for id: FamilyProfile.ID) {
        change(id) { clothes in
            guard let index = clothes.needed.firstIndex(where: { $0.id == thing }) else { return }
            let needed = clothes.needed[index]
            if let next = ClothesSize(needed.size, shoes: needed.isShoes).next { clothes.needed[index].size = next.words }
        }
    }

    /// Bought, given up on, or gone to be a gift: it comes off, and its kind is fine again.
    public mutating func got(_ thing: NeededThing.ID, for id: FamilyProfile.ID) {
        change(id) { clothes in
            guard let gone = clothes.needed.first(where: { $0.id == thing }) else { return }
            clothes.needed.removeAll { $0.id == thing }
            guard let kind = ClothesKind.of(gone.what), !clothes.needed.contains(where: { ClothesKind.of($0.what) == kind }) else { return }
            clothes.fits[kind.rawValue] = nil
        }
    }

    /// Takes off what was ticked on the shopping list, by the line it went on as.
    mutating func gotFromList(_ key: String) {
        for clothes in children {
            for thing in clothes.needed where GroceryBuilder.key(for: thing.line) == key { got(thing.id, for: clothes.id) }
        }
    }

    /// One answer in the look through. "Need more" goes on what they need: the next size, when it was getting small.
    public mutating func mark(_ kind: ClothesKind, _ fit: StillFits?, for id: FamilyProfile.ID, now: Date, calendar: Calendar) {
        let wasSmall = child(id).fit(kind) == .small
        change(id) { clothes in
            clothes.fits[kind.rawValue] = fit
            if kind == .shoes { clothes.shoesLooked = MealDay.stamp(now, calendar: calendar) }
            // The kind itself, not something named by hand such as "school shoes".
            if fit != .need { clothes.needed.removeAll { MealText.folded($0.what) == MealText.folded(kind.label) } }
        }
        if fit == .need { need(kind.label, sizeUp: wasSmall, for: id, now: now, calendar: calendar) }
    }

    /// How often to say their shoes are worth a look, counted from today. Nil stops it.
    public mutating func checkShoes(everyWeeks weeks: Int?, for id: FamilyProfile.ID, now: Date, calendar: Calendar) {
        change(id) { clothes in
            clothes.shoeWeeks = weeks.map { min(max($0, ChildClothes.weeksRange.lowerBound), ChildClothes.weeksRange.upperBound) }
            if clothes.shoesLooked == nil { clothes.shoesLooked = MealDay.stamp(now, calendar: calendar) }
        }
    }

    // MARK: Put away

    /// Adds something put away, or changes the one with `id`.
    @discardableResult
    public mutating func keep(_ id: StoredClothes.ID? = nil, what: String, size: String, isShoes: Bool, forWhom: FamilyProfile.ID?, place: String) throws -> StoredClothes {
        let read = ClothesSize(size, shoes: isShoes)
        guard !read.words.isEmpty else { throw HouseProblem.noSize }
        func line(_ text: String) -> String { String(MealText.oneLine(text).prefix(StoredClothes.maxLength)) }
        var kept = StoredClothes(id: id ?? UUID(), what: line(what), size: read.words, isShoes: isShoes, forWhom: forWhom, place: line(place), said: [])
        if let index = stored.firstIndex(where: { $0.id == kept.id }) {
            if stored[index].size == kept.size, stored[index].forWhom == kept.forWhom { kept.said = stored[index].said }
            stored[index] = kept
        } else {
            guard stored.count < Self.most else { throw HouseProblem.full }
            stored.append(kept)
        }
        return kept
    }

    public mutating func deleteStored(_ id: StoredClothes.ID) { stored.removeAll { $0.id == id } }

    /// What is put away in the size this child is in now.
    public func waiting(for id: FamilyProfile.ID) -> [StoredClothes] {
        let clothes = child(id), wears = [WornSize.clothes, WornSize.coat].compactMap { clothes.size($0)?.size }, shoes = clothes.size(WornSize.shoes)?.size
        return stored.filter { thing in
            (thing.forWhom ?? id) == id && (thing.isShoes ? thing.size == shoes : wears.contains(thing.size))
        }
    }

    public mutating func saidWaiting(_ thing: StoredClothes.ID, for id: FamilyProfile.ID) {
        guard let index = stored.firstIndex(where: { $0.id == thing }), !stored[index].said.contains(id) else { return }
        stored[index].said.append(id)
    }

    /// Keeps what one child has grown out of, for another or for whoever needs it. Where it is can be said later.
    @discardableResult
    public mutating func keep(_ old: GrownOutOf, for whom: FamilyProfile.ID?) -> StoredClothes? {
        dealtWith(old)
        return try? keep(what: "", size: old.size, isShoes: old.isShoes, forWhom: whom, place: "")
    }

    /// Passed on, or nothing to be done.
    public mutating func dealtWith(_ old: GrownOutOf) { outgrown.removeAll { $0.id == old.id } }

    /// The next child down by birthday, to keep things for. Nil when birthdays aren't known.
    public static func younger(than child: FamilyProfile, in profiles: ProfileBook) -> FamilyProfile? {
        func born(_ person: FamilyProfile) -> Int? { person.birthYear.map { $0 * 12 + (person.birthMonth ?? 1) } }
        guard let mine = born(child) else { return nil }
        return children(in: profiles).filter { $0.id != child.id && (born($0) ?? 0) > mine }.min { (born($0) ?? 0) < (born($1) ?? 0) }
    }

    // MARK: The line for home

    func line(profiles: ProfileBook, now: Date, calendar: Calendar) -> ClothesLine? {
        let people = Self.children(in: profiles)
        guard !people.isEmpty else { return nil }
        for person in people {
            if let thing = waiting(for: person.id).first(where: { !$0.said.contains(person.id) }) { return .putAway(thing, person) }
        }
        for old in outgrown {
            if let person = people.first(where: { $0.id == old.child }) { return .grownOutOf(old, person, keepFor: Self.younger(than: person, in: profiles)) }
        }
        let today = MealDay.stamp(now, calendar: calendar)
        let shoes = people.filter { person in
            let clothes = child(person.id)
            guard let weeks = clothes.shoeWeeks, let looked = clothes.shoesLooked else { return false }
            return HouseBook.day(weeks * 7, after: looked, calendar: calendar) <= today
        }
        if !shoes.isEmpty { return .shoes(shoes) }
        guard saysSeasons, let season = ClothesSeason.now(now, calendar: calendar) else { return nil }
        let key = "\(season.rawValue) \(calendar.component(.year, from: now))"
        return seen.contains(key) ? nil : .season(season, key: key)
    }

    /// They still fit: said again after the weeks chosen.
    public mutating func shoesFit(_ people: [FamilyProfile.ID], now: Date, calendar: Calendar) {
        for id in people { mark(.shoes, .fine, for: id, now: now, calendar: calendar) }
    }

    public mutating func putAwaySeason(_ key: String) { seen = Array((seen + [key]).suffix(ClothesSeason.allCases.count)) }

    /// Everything about one child goes. What was put away for them stays, for whoever needs it.
    public mutating func forget(_ id: FamilyProfile.ID) {
        children.removeAll { $0.id == id }
        outgrown.removeAll { $0.child == id }
        for index in stored.indices {
            if stored[index].forWhom == id { stored[index].forWhom = nil }
            stored[index].said.removeAll { $0 == id }
        }
    }
}

extension Vault {
    /// Moves something needed to Gift ideas, with its size. Returns whether it went.
    public mutating func makeGift(of thing: NeededThing, for child: FamilyProfile, now: Date) -> Bool {
        guard gifts.ideas.count < GiftBook.maxIdeas else { return false }
        var known = gifts.people.first { $0.profileID == child.id }
        if known == nil { known = gifts.addPerson(named: child.name, profiles: profiles) }
        guard let person = known else { return false }
        gifts.ideas.append(GiftIdea(personID: person.id, what: thing.what, size: thing.size.isEmpty ? nil : thing.size, addedAt: now))
        house.clothes.got(thing.id, for: child.id)
        return true
    }
}

extension Vault {
    /// The size a child wears now, for something to wear as a present, so nobody types it twice. Nil for anything else,
    /// and for anyone with no size noted. The size and nothing more: it is offered, and never filled in by itself.
    public func giftSize(for name: String, what: String) -> String? {
        let wanted = ProfileText.oneLine(name).lowercased()
        guard !wanted.isEmpty, ClothesKind.of(what) != nil,
              let child = profiles.people.first(where: { $0.stage == .child && $0.name.lowercased() == wanted }) else { return nil }
        return house.clothes.child(child.id).size(for: what)?.size
    }
}
