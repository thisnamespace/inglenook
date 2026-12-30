import Foundation

// Meals that use what we have (Michael, 29 Dec 2026: "Meals should take advantage of leftovers and what we have
// to optimise use and spend"). What is in the kitchen, as far as anyone has said: never a stock count. Something
// ticked off the shopping list is probably in, cooking a planned dinner takes its ingredients off, and the rest is
// said in a sentence. It all fades to "not sure" with time, and what isn't sure is bought. Off until switched on,
// in the vault, listed in What Inglenook knows (rule 6), and all plain code (rule 12).

/// One food in the kitchen.
public struct PantryItem: Codable, Sendable, Hashable, Identifiable {
    /// How sure Inglenook is that it is there.
    public enum Sure: Int, Sendable, CaseIterable, Hashable {
        case isIn, probably, notSure

        public var label: String {
            switch self {
            case .isIn: "In"
            case .probably: "Probably in"
            case .notSure: "Not sure"
            }
        }
    }

    /// How Inglenook came to know of it.
    public enum Origin: String, Codable, Sendable, Hashable {
        /// Someone said so.
        case said
        /// It was ticked off the shopping list.
        case bought
        /// It was named from a photo and someone confirmed it (`FridgeFinds`).
        case photo
    }

    public var id: UUID
    public var name: String
    /// Empty when nobody said how much.
    public var amount: GroceryAmount
    public var origin: Origin
    /// The day it was last said or bought, as "2027-01-04".
    public var seenOn: String
    /// The day it was bought. Nil when nobody said, so its age isn't known.
    public var boughtOn: String?
    /// The packet's "use by": never eaten after it.
    public var useBy: String?
    /// The packet's "best before", which is only about quality.
    public var bestBefore: String?
    public var isFrozen: Bool
    /// Someone said it needs using up.
    public var needsUsing: Bool
    /// Some of it was used and nobody can say how much, or it was marked as not sure by hand.
    public var isDoubtful: Bool
    /// The line on the shopping list it was ticked off as, so putting that back takes this off again.
    public var listItem: UUID?

    public init(id: UUID = UUID(), name: String, amount: GroceryAmount = GroceryAmount(), origin: Origin = .said, seenOn: String,
                boughtOn: String? = nil, useBy: String? = nil, bestBefore: String? = nil, isFrozen: Bool = false,
                needsUsing: Bool = false, isDoubtful: Bool = false, listItem: UUID? = nil) {
        let clean = String(MealText.oneLine(name).prefix(GroceryItem.maxNameLength))
        self.id = id
        self.name = String(clean.prefix(1).uppercased() + clean.dropFirst())
        self.amount = amount
        self.origin = origin
        self.seenOn = seenOn
        self.boughtOn = boughtOn
        self.useBy = useBy
        self.bestBefore = bestBefore
        self.isFrozen = isFrozen
        self.needsUsing = needsUsing
        self.isDoubtful = isDoubtful
        self.listItem = listItem
    }

    enum CodingKeys: String, CodingKey {
        case id, name, amount, origin, seenOn, boughtOn, useBy, bestBefore, isFrozen, needsUsing, isDoubtful, listItem
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decode(String.self, forKey: .name)
        amount = (try? c.decodeIfPresent(GroceryAmount.self, forKey: .amount)) ?? GroceryAmount()
        origin = (try? c.decodeIfPresent(Origin.self, forKey: .origin)) ?? .said
        seenOn = try c.decode(String.self, forKey: .seenOn)
        boughtOn = try c.decodeIfPresent(String.self, forKey: .boughtOn)
        useBy = try c.decodeIfPresent(String.self, forKey: .useBy)
        bestBefore = try c.decodeIfPresent(String.self, forKey: .bestBefore)
        isFrozen = try c.decodeIfPresent(Bool.self, forKey: .isFrozen) ?? false
        needsUsing = try c.decodeIfPresent(Bool.self, forKey: .needsUsing) ?? false
        isDoubtful = try c.decodeIfPresent(Bool.self, forKey: .isDoubtful) ?? false
        listItem = try c.decodeIfPresent(UUID.self, forKey: .listItem)
    }

    /// The food it is, as a recipe's ingredient is matched to it.
    public var food: String { PantryFood.key(for: name) }

    /// Where it is kept, which says how long it lasts. A tin of tuna is a tin before it is a fish.
    public var aisle: Aisle {
        if isFrozen { return .frozen }
        let words = Set(food.split(separator: " ").map(String.init))
        if amount.counts["tin"] != nil || amount.counts["jar"] != nil || !words.isDisjoint(with: ["tin", "tinned", "dried", "canned"]) { return .tinsAndDry }
        return Aisle.guess(for: name)
    }

    /// Fresh food, whose age matters. A tin, something frozen and a bag of rice don't go off in a week.
    public var goesOff: Bool {
        switch aisle {
        case .fruitAndVeg, .meatAndFish, .dairyAndEggs, .bakery, .other: true
        case .tinsAndDry, .frozen, .drinks, .household: false
        }
    }

    /// False for fresh food nobody has said the age of, and for anything from a photo until someone gives it a date:
    /// a jar in the fridge may have been open for weeks. It is never planned for a child, but for `FreshProduce`.
    public var isAgeKnown: Bool {
        if boughtOn != nil || useBy != nil { return true }
        return !goesOff && (origin != .photo || bestBefore != nil)
    }

    /// Whether someone has to say how old it is before it is planned for a child. Whole fresh vegetables and fruit are
    /// the exception (Michael's answer, 30 Dec 2026).
    public var needsAgeForAChild: Bool { !isAgeKnown && !FreshProduce.isWhole(self) }

    /// Whether what is known of its age is good enough for a child. "We've still got the mince" ten days on
    /// doesn't make it fresh.
    private func isFreshEnough(on day: String) -> Bool {
        guard isAgeKnown else { return !needsAgeForAChild }
        guard goesOff, useBy == nil, let boughtOn, let age = MealDay.days(from: boughtOn, to: day) else { return true }
        return age <= fades.likely
    }

    /// How long it is taken to be in after someone says so, and how long after that it probably is, in days.
    private var fades: (firm: Int, likely: Int) {
        switch aisle {
        case .meatAndFish: (2, 3)
        case .bakery: (3, 5)
        case .dairyAndEggs: (4, 9)
        case .fruitAndVeg, .other: (4, 8)
        case .drinks: (21, 60)
        case .frozen: (45, 120)
        case .tinsAndDry, .household: (45, 120)
        }
    }

    public func isPastUseBy(on day: String) -> Bool { useBy.map { $0 < day } ?? false }

    /// How sure it is to be there on a day.
    public func sure(on day: String) -> Sure {
        guard !isDoubtful, !isPastUseBy(on: day), let gone = MealDay.days(from: seenOn, to: day) else { return .notSure }
        let fades = fades
        if origin != .bought, gone <= fades.firm { return .isIn }
        // With a date on the packet, that says how long it is good for.
        return gone <= fades.likely || useBy != nil ? .probably : .notSure
    }

    /// Whether a meal on this day may count on it. Nothing past its use by, nothing that isn't sure, and for a
    /// child nothing whose age isn't known but whole fresh vegetables and fruit.
    public func mayBeUsed(on day: String, byChild: Bool) -> Bool {
        sure(on: day) != .notSure && (!byChild || isFreshEnough(on: day))
    }

    /// Whether it should go into a meal soon: someone said so, or its use by is near.
    public func wantsUsing(on day: String) -> Bool {
        guard !isPastUseBy(on: day), !isDoubtful else { return false }
        return needsUsing || useBy.flatMap { MealDay.days(from: day, to: $0) }.map { $0 <= PantryFood.soon } ?? false
    }

    // MARK: Words

    /// An amount typed on its own beside a food: "500 g", "2 tins", "half a pack". Empty for nothing typed, and nil for
    /// words that aren't one.
    public static func amount(typed text: String, of name: String) -> GroceryAmount? {
        var words = MealText.oneLine(text).lowercased()
        guard !words.isEmpty else { return GroceryAmount() }
        for half in ["half a ", "half an "] where words.hasPrefix(half) { words = "half " + words.dropFirst(half.count) }
        guard let read = IngredientParser.ingredient(from: "\(words) \(name)"), let size = read.amount,
              PantryFood.key(for: read.name) == PantryFood.key(for: name) else { return nil }
        var amount = GroceryAmount()
        amount.add(size, read.unit)
        return amount
    }

    /// "500 g", "2 tins", "half", or nil when nobody said.
    public var howMuch: String? {
        var parts: [String] = []
        for name in amount.counts.keys.sorted() {
            guard let count = amount.counts[name], count > 0 else { continue }
            if abs(count - 0.5) < 0.01 {
                parts.append(name.isEmpty ? "half" : "half a \(name)")
            } else {
                let label = IngredientUnit(rawValue: name).label(for: count)
                parts.append(label.isEmpty ? MealText.amount(count) : "\(MealText.amount(count)) \(label)")
            }
        }
        let weighed = GroceryAmount(grams: amount.grams, millilitres: amount.millilitres).text
        if !weighed.isEmpty { parts.append(weighed) }
        return parts.isEmpty ? nil : parts.joined(separator: " and ")
    }

    /// In a sentence: "half a cabbage", "2 tins of tomatoes", "3 carrots", "mince".
    public var phrase: String {
        let lower = PantryFood.inSentence(name)
        guard let howMuch else { return lower }
        guard amount.grams <= 0, amount.millilitres <= 0, amount.counts.count == 1, let one = amount.counts.first, one.key.isEmpty else {
            return "\(howMuch) of \(lower)"
        }
        if abs(one.value - 0.5) < 0.01 { return "half \("aeiou".contains(lower.first ?? " ") ? "an" : "a") \(lower)" }
        return "\(howMuch) \(one.value > 1 ? MealText.plural(lower) : lower)"
    }

    /// Its name alone in a sentence, "leeks" when there is more than one: "Uses the leeks".
    var nameInSentence: String {
        let lower = PantryFood.inSentence(name)
        guard amount.grams <= 0, amount.millilitres <= 0, amount.counts.count == 1, let one = amount.counts.first, one.key.isEmpty, one.value > 1 else { return lower }
        return MealText.plural(lower)
    }
}

/// How foods in the kitchen are named and matched.
public enum PantryFood {
    /// A use by this many days off, or fewer, is soon.
    static let soon = 2

    private static let plainWords: Set<String> = ["fresh", "large", "small", "medium", "chopped", "grated", "of"]
    private static let same = ["beef mince": "mince", "minced beef": "mince", "steak mince": "mince", "spud": "potato", "yogurt": "yoghurt"]

    /// The name two ways of writing one food share. Only spellings: oat milk is never milk.
    public static func key(for name: String) -> String {
        let key = GroceryBuilder.key(for: name).split(separator: " ").filter { !plainWords.contains(String($0)) }.joined(separator: " ")
        return same[key] ?? key
    }

    /// Taken to be in every kitchen, so they are never asked about.
    static let assumed: Set<String> = [
        "salt", "sea salt", "table salt", "salt and pepper", "black pepper", "ground black pepper", "white pepper", "oil", "olive oil",
        "vegetable oil", "sunflower oil", "rapeseed oil", "cooking oil", "water", "cold water", "boiling water", "hot water"
    ]

    /// A name as it goes in a sentence: "Mince" is "mince".
    static func inSentence(_ name: String) -> String { name.prefix(1).lowercased() + name.dropFirst() }

    /// Whether a line on the shopping list is something to eat, and not loo roll or a birthday card.
    static func isFood(_ item: GroceryItem) -> Bool {
        guard item.aisle != .household else { return false }
        return item.fromPlan || item.aisle != .other || FoodTables.shared.food(for: item.name) != nil
    }
}

/// What is in the kitchen, the leftovers in the fridge and freezer, and what has been asked about them.
public struct Pantry: Codable, Sendable, Hashable {
    public static let maxItems = 300
    public static let maxLeftovers = 100
    /// How long the marks for dinners asked about and taken off are kept, in days.
    static let marksKept = 14
    public static let leftoverChoices = 0...7

    /// "Use what we have" in Meals, Recipes and choices. Off to start with, and nothing is noted or asked while it is.
    public private(set) var isOn = false
    /// The day it was switched on. Dinners before it are left alone.
    public private(set) var since: String?
    public private(set) var items: [PantryItem] = []
    /// What was left of a dinner, in the fridge or the freezer.
    public private(set) var leftovers: [KeptLeftover] = []
    /// The most dinners of leftovers planned in a week. Lunches don't count towards it.
    public private(set) var leftoversAWeek = 2
    /// Lunches from leftovers, and where each person has theirs. Change it with `setPlansLunches` and `setLunchPlace`.
    public internal(set) var lunches = LunchSettings()
    /// Dinners asked "Any left?", by the dish and its day.
    private var asked: [String: String] = [:]
    /// Dinners whose ingredients have been taken off, by the dish and its day.
    private var cooked: [String: String] = [:]
    /// The first day of the week "Anything that needs using up?" was last answered or skipped for.
    public private(set) var askedToUseUp: String?

    public init() {}

    enum CodingKeys: String, CodingKey { case isOn, since, items, leftovers, leftoversAWeek, lunches, asked, cooked, askedToUseUp }

    /// Each piece is read on its own, so one this build can't read doesn't lose the rest.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        isOn = (try? c.decodeIfPresent(Bool.self, forKey: .isOn)) ?? false
        since = (try? c.decodeIfPresent(String.self, forKey: .since)) ?? nil
        items = (try? c.decodeIfPresent([Lenient<PantryItem>].self, forKey: .items))?.compactMap(\.value) ?? []
        leftovers = (try? c.decodeIfPresent([Lenient<KeptLeftover>].self, forKey: .leftovers))?.compactMap(\.value) ?? []
        setLeftoversAWeek((try? c.decodeIfPresent(Int.self, forKey: .leftoversAWeek)) ?? 2)
        lunches = (try? c.decodeIfPresent(LunchSettings.self, forKey: .lunches)) ?? LunchSettings()
        asked = (try? c.decodeIfPresent([String: String].self, forKey: .asked)) ?? [:]
        cooked = (try? c.decodeIfPresent([String: String].self, forKey: .cooked)) ?? [:]
        askedToUseUp = (try? c.decodeIfPresent(String.self, forKey: .askedToUseUp)) ?? nil
    }

    /// True once there is anything to go by. Until then the shopping list and the plan are as they always were.
    public var knowsSomething: Bool { !items.isEmpty || !leftovers.isEmpty }

    public func leftover(of dish: UUID?) -> KeptLeftover? { dish.flatMap { id in leftovers.first { $0.id == id } } }

    /// The foods as they are listed: what needs using, then by how sure, then by name.
    public func listed(on day: String) -> [PantryItem] {
        items.sorted { first, second in
            let a = (first.wantsUsing(on: day) ? 0 : 1, first.sure(on: day).rawValue), b = (second.wantsUsing(on: day) ? 0 : 1, second.sure(on: day).rawValue)
            return a != b ? a < b : first.name.localizedCaseInsensitiveCompare(second.name) == .orderedAscending
        }
    }

    // MARK: Changing it by hand

    mutating func switchOn(today: String) {
        guard !isOn else { return }
        isOn = true
        since = today
    }

    /// Switches it off. What was noted stays to look at or delete, and isn't used.
    public mutating func switchOff() { isOn = false }

    public mutating func setLeftoversAWeek(_ most: Int) {
        leftoversAWeek = min(max(most, Self.leftoverChoices.lowerBound), Self.leftoverChoices.upperBound)
    }

    /// Takes what someone just said about a food as how it is now, in place of what was known of it. Its dates
    /// stay when nothing newer was said, the earliest of them, since it may be the same pack: a use by is never
    /// lost by saying a food is there.
    public mutating func say(_ item: PantryItem) {
        guard !item.food.isEmpty else { return }
        var item = item
        let before = items.filter { $0.food == item.food && $0.isFrozen == item.isFrozen }
        // What was found by photo has the dates that were on the screen as it was confirmed, and no others.
        if item.boughtOn == nil, item.useBy == nil, item.origin != .photo {
            item.useBy = before.compactMap(\.useBy).min()
            if before.allSatisfy(\.isAgeKnown) { item.boughtOn = before.compactMap(\.boughtOn).min() }
        }
        items.removeAll { old in before.contains { $0.id == old.id } }
        add(item)
    }

    /// Takes in what the person confirmed from photos. One renamed to a food with a use by already put down keeps
    /// that date, since it was never on the screen to be taken off.
    /// - Returns: what went in.
    public mutating func take(in finds: FridgeFinds, today: String) -> [PantryItem] {
        var taken: [PantryItem] = []
        for (find, found) in finds.confirmedItems(today: today) {
            var item = found
            if item.useBy == nil, item.boughtOn == nil, find.offeredFor != item.food {
                item.useBy = items.filter { $0.food == item.food && $0.isFrozen == item.isFrozen }.compactMap(\.useBy).min()
            }
            say(item)
            taken.append(item)
        }
        return taken
    }

    /// Saves a change to one, made on its own screen.
    public mutating func change(_ item: PantryItem) {
        guard let index = items.firstIndex(where: { $0.id == item.id }), !item.food.isEmpty else { return }
        items[index] = item
    }

    public mutating func remove(_ id: PantryItem.ID) { items.removeAll { $0.id == id } }

    /// Takes a food off altogether. Returns whether there was any.
    @discardableResult
    public mutating func remove(food name: String) -> Bool {
        let food = PantryFood.key(for: name), before = items.count
        items.removeAll { $0.food == food }
        return items.count < before
    }

    public func holds(_ name: String) -> Bool {
        let food = PantryFood.key(for: name)
        return items.contains { $0.food == food }
    }

    /// Deletes every food, leftover and mark, and where each lunch is eaten. The switches stay as they are.
    public mutating func clear() {
        lunches.forgetEveryone()
        items = []
        leftovers = []
        asked = [:]
        cooked = [:]
        askedToUseUp = nil
    }

    public mutating func answeredUseUp(week: String) { askedToUseUp = week }

    private mutating func add(_ item: PantryItem) {
        if items.count >= Self.maxItems, let oldest = items.min(by: { $0.seenOn < $1.seenOn }) { remove(oldest.id) }
        items.append(item)
    }

    // MARK: The shopping list

    /// A thing bought is probably in, with its age known. One put back on the list wasn't bought.
    mutating func noticeBought(from before: GroceryList, to after: GroceryList, today: String) {
        guard isOn else { return }
        let ticked = Set(before.items.filter(\.ticked).map(\.id))
        for item in after.items {
            if !item.ticked {
                if ticked.contains(item.id) { items.removeAll { $0.listItem == item.id } }
            } else if !ticked.contains(item.id) {
                takeIn(item, today: today)
            }
        }
    }

    mutating func takeIn(_ item: GroceryItem, today: String) {
        guard PantryFood.isFood(item), !items.contains(where: { $0.listItem == item.id }) else { return }
        add(PantryItem(name: item.name, amount: item.amount.isEmpty ? item.amount : item.amount.rounded, origin: .bought, seenOn: today, boughtOn: today,
                       isFrozen: item.aisle == .frozen, listItem: item.id))
    }

    // MARK: Cooking

    /// Takes what a meal used off, the first to go off first. When it can't be told how much is left, fresh food is
    /// marked as not sure, so it is bought again rather than counted on. A bag of rice nobody measured stays.
    mutating func take(_ amount: GroceryAmount, of food: String, on day: String) {
        // "Cheese to serve" says nothing to take off.
        guard !amount.isEmpty else { return }
        var left = amount
        let order = items.filter { $0.food == food && $0.seenOn <= day && !$0.isDoubtful }
            .sorted { ($0.useBy ?? "9", $0.boughtOn ?? "0", $0.seenOn) < ($1.useBy ?? "9", $1.boughtOn ?? "0", $1.seenOn) }
        for item in order where !left.isEmpty {
            guard let index = items.firstIndex(where: { $0.id == item.id }) else { continue }
            guard let after = item.amount.taking(left) else {
                if item.goesOff || !item.amount.isEmpty { items[index].isDoubtful = true }
                return
            }
            if after.left.isEmpty { items.remove(at: index) } else { items[index].amount = after.left }
            left = after.short
        }
    }

    func isTakenOff(_ dish: UUID) -> Bool { cooked[dish.uuidString] != nil }

    mutating func markTakenOff(_ dish: UUID, on day: String) { cooked[dish.uuidString] = day }

    // MARK: Leftovers

    func isAsked(_ dish: UUID) -> Bool { asked[dish.uuidString] != nil }

    mutating func markAsked(_ dish: UUID, on day: String) { asked[dish.uuidString] = day }

    mutating func keep(_ leftover: KeptLeftover) {
        leftovers.removeAll { $0.id == leftover.id }
        if leftovers.count >= Self.maxLeftovers { leftovers.removeFirst() }
        leftovers.append(leftover)
    }

    public mutating func removeLeftover(_ dish: UUID) { leftovers.removeAll { $0.id == dish } }

    /// Puts a leftover on the freezer list with the day. Returns false when it has been kept too long to freeze.
    @discardableResult
    public mutating func freeze(_ dish: UUID, today: String) -> Bool {
        guard let index = leftovers.firstIndex(where: { $0.id == dish }), leftovers[index].mayBeFrozen(on: today) else { return false }
        leftovers[index].frozenOn = today
        return true
    }

    /// Drops marks for dinners two weeks gone, and fridge leftovers a week past eating.
    mutating func dropOld(today: String) {
        func isOld(_ day: String) -> Bool { (MealDay.days(from: day, to: today) ?? 0) > Self.marksKept }
        asked = asked.filter { !isOld($0.value) }
        cooked = cooked.filter { !isOld($0.value) }
        leftovers.removeAll { $0.frozenOn == nil && (MealDay.days(from: $0.day, to: today) ?? 0) > 7 }
    }
}

extension GroceryAmount {
    /// What is left after taking some, and how much of that there wasn't. Nil when the two can't be compared,
    /// such as three carrots and 500 g, or when either isn't known.
    func taking(_ wanted: GroceryAmount) -> (left: GroceryAmount, short: GroceryAmount)? {
        guard !isEmpty, !wanted.isEmpty else { return nil }
        var left = self, short = GroceryAmount()
        func take(_ have: Double, _ want: Double) -> (left: Double, short: Double)? {
            guard want > 0 else { return (have, 0) }
            guard have > 0 else { return nil }
            // A trace left by dividing is none.
            let after = have - want
            return abs(after) < 0.01 ? (0, 0) : after > 0 ? (after, 0) : (0, -after)
        }
        guard let grams = take(grams, wanted.grams), let millilitres = take(millilitres, wanted.millilitres) else { return nil }
        left.grams = grams.left
        short.grams = grams.short
        left.millilitres = millilitres.left
        short.millilitres = millilitres.short
        for (name, count) in wanted.counts where count > 0 {
            guard let counted = take(counts[name] ?? 0, count) else { return nil }
            left.counts[name] = counted.left > 0 ? counted.left : nil
            if counted.short > 0 { short.counts[name] = counted.short }
        }
        return (left, short)
    }
}

extension MealDay {
    /// Days counted from one fixed day, so two stamps can be taken from each other without a calendar or a
    /// time zone. Nil when the text isn't a day.
    static func number(_ stamp: String) -> Int? {
        let parts = stamp.split(separator: "-").compactMap { Int($0) }
        guard stamp.count == 10, parts.count == 3, (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
        // Years start in March here, so a leap day is a year's last.
        let year = parts[1] <= 2 ? parts[0] - 1 : parts[0]
        let month = (parts[1] + 9) % 12
        return year * 365 + year / 4 - year / 100 + year / 400 + (153 * month + 2) / 5 + parts[2] - 1
    }

    /// The days between two stamps: 2 from Monday to Wednesday, and less than nothing the other way.
    public static func days(from first: String, to second: String) -> Int? {
        guard let first = number(first), let second = number(second) else { return nil }
        return second - first
    }

    /// "Monday", for a stamp, or some days after it.
    public static func weekday(_ stamp: String, plus days: Int = 0) -> String? {
        guard let day = number(stamp) else { return nil }
        let names = ["Wednesday", "Thursday", "Friday", "Saturday", "Sunday", "Monday", "Tuesday"]
        return names[((day + days) % 7 + 7) % 7]
    }
}
