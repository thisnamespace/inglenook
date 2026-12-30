import Foundation

// Food photos, month by month (Michael's decision, 30 Dec 2026). A meal's name and day go after 35 days. As
// each one goes it is added to its month's counts: how many meals were logged, and how many were marked as a
// takeaway or a snack. No name, day or figure. Adding each meal as it goes, and never again, is what counts
// a month once however often Inglenook opens and however long it was closed.

/// One month's counts, for one adult.
public struct FoodMonth: Codable, Sendable, Hashable, Identifiable {
    /// The adult whose meals they were.
    public let person: UUID
    /// "2026-12".
    public let month: String
    public private(set) var meals = 0
    public private(set) var takeaways = 0
    public private(set) var snacks = 0
    /// Which quarters of the month have a meal in them, 0 to 3, while some of its meals are still to go. Only
    /// to say whether the month was logged all the way through, and taken out once that is known.
    private var quarters: [Int]?
    /// Known to be part of the month, whatever is still to go.
    private var partOnly = false

    public var id: String { month + " " + person.uuidString }

    init(person: UUID, month: String) {
        self.person = person
        self.month = month
        quarters = []
    }

    /// Logged for part of the month only: at least a week of it has nothing in it.
    public var isPart: Bool { partOnly || (quarters?.count ?? 4) < 4 }

    mutating func add(_ meal: PhotoMeal) {
        meals += 1
        if meal.mark == .takeaway { takeaways += 1 }
        if meal.mark == .snack { snacks += 1 }
        guard let quarter = Self.quarter(of: meal.day), let known = quarters, !known.contains(quarter) else { return }
        quarters = (known + [quarter]).sorted()
    }

    /// One of its meals went without being counted, with Food photos off.
    mutating func missOne() { partOnly = true }

    /// Nothing is left to come, so only whether it is part of a month stays.
    mutating func close() {
        partOnly = isPart
        quarters = nil
    }

    /// The month a meal belongs to, or nil for a day that can't be read.
    static func id(of meal: PhotoMeal) -> ID? { month(of: meal.day).map { FoodMonth(person: meal.person, month: $0).id } }

    static func month(of day: String) -> String? {
        let parts = day.split(separator: "-")
        guard day.count == 10, parts.count == 3, let number = Int(parts[1]), (1...12).contains(number), Int(parts[0]) != nil else { return nil }
        return String(day.prefix(7))
    }

    /// The 1st to the 7th is 0, and the 22nd to the end is 3.
    private static func quarter(of day: String) -> Int? {
        Int(day.suffix(2)).flatMap { (1...31).contains($0) ? min(($0 - 1) / 7, 3) : nil }
    }

    // MARK: In words

    /// "December", or "December 2025" for one a year ago or more.
    public func name(now: Date, calendar: Calendar) -> String {
        let parts = month.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 2, (1...12).contains(parts[1]) else { return month }
        let today = calendar.dateComponents([.year, .month], from: now)
        let ago = ((today.year ?? 0) - parts[0]) * 12 + (today.month ?? 0) - parts[1]
        let name = Dates.months[parts[1] - 1].capitalized
        return ago < 12 ? name : "\(name) \(parts[0])"
    }

    /// "December: 6 takeaways, 9 snacks, from 31 meals you logged". Counts only, and only of what was logged,
    /// with no word on whether that is a lot or a little.
    public func line(now: Date, calendar: Calendar) -> String {
        let marks = [takeaways > 0 ? PhotoMealMark.takeaway.count(takeaways) : nil, snacks > 0 ? PhotoMealMark.snack.count(snacks) : nil].compactMap { $0 }
        let logged = (meals == 1 ? "1 meal" : "\(meals) meals") + " you logged"
        return name(now: now, calendar: calendar) + (isPart ? ", part of the month: " : ": ")
            + (marks.isEmpty ? logged : marks.joined(separator: ", ") + ", from " + logged)
    }

    // MARK: Kept

    enum CodingKeys: String, CodingKey { case person, month, meals, takeaways, snacks, quarters, partOnly }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func count(_ key: CodingKeys) -> Int { max((try? c.decodeIfPresent(Int.self, forKey: key)) ?? 0, 0) }
        person = try c.decode(UUID.self, forKey: .person)
        month = try c.decode(String.self, forKey: .month)
        guard Self.month(of: month + "-01") == month else {
            throw DecodingError.dataCorruptedError(forKey: .month, in: c, debugDescription: "Not a month")
        }
        meals = count(.meals)
        takeaways = count(.takeaways)
        snacks = count(.snacks)
        quarters = (try? c.decodeIfPresent([Int].self, forKey: .quarters)).map { Array(Set($0.filter { (0...3).contains($0) })).sorted() }
        partOnly = (try? c.decodeIfPresent(Bool.self, forKey: .partOnly)) ?? false
    }
}

extension FoodPhotoBook {
    /// The months that have ended, newest first: what was kept of the meals that have gone, and the meals
    /// still here. A month deleted is left out.
    public func months(for person: UUID? = nil, now: Date, calendar: Calendar) -> [FoodMonth] {
        let current = Self.current(now, calendar)
        var found = kept
        for meal in meals { Self.put(meal, into: &found, leaving: forgotten) }
        return found.filter { $0.month < current && $0.meals > 0 && (person == nil || $0.person == person) }.sorted { ($0.month, $0.id) > ($1.month, $1.id) }
    }

    /// Deletes one month's counts. Its meals still here keep their own time, and are not counted as they go.
    public mutating func forgetMonth(_ id: FoodMonth.ID) {
        kept.removeAll { $0.id == id }
        if meals.contains(where: { FoodMonth.id(of: $0) == id }) { forgotten.insert(id) }
    }

    public mutating func forgetAllMonths(now: Date, calendar: Calendar) {
        for month in months(now: now, calendar: calendar) { forgetMonth(month.id) }
    }

    /// Adds a meal that is about to go to its month.
    /// - Parameter counting: false with Food photos off: it isn't added, and its month is known to be part of one.
    mutating func countGoing(_ meal: PhotoMeal, counting: Bool = true) {
        Self.put(meal, into: &kept, leaving: forgotten, counting: counting)
    }

    private static func put(_ meal: PhotoMeal, into months: inout [FoodMonth], leaving forgotten: Set<FoodMonth.ID>, counting: Bool = true) {
        guard let month = FoodMonth.month(of: meal.day) else { return }
        var entry = FoodMonth(person: meal.person, month: month)
        guard !forgotten.contains(entry.id) else { return }
        let index = months.firstIndex { $0.id == entry.id }
        if let index { entry = months[index] }
        if counting { entry.add(meal) } else { entry.missOne() }
        if let index { months[index] = entry } else { months.append(entry) }
    }

    /// Once every meal of a month has gone, what was only needed until then goes too.
    mutating func closeMonths(now: Date, calendar: Calendar) {
        let current = Self.current(now, calendar)
        let here = Set(meals.compactMap { FoodMonth.id(of: $0) })
        for index in kept.indices where kept[index].month < current && !here.contains(kept[index].id) { kept[index].close() }
        kept.removeAll { $0.meals == 0 && !here.contains($0.id) }
        forgotten.formIntersection(here)
    }

    /// This month, as a meal's day begins.
    private static func current(_ now: Date, _ calendar: Calendar) -> String { String(MealDay.stamp(now, calendar: calendar).prefix(7)) }
}

extension FoodPhotos {
    public static let monthsFooter = "Counts only, of what you logged here, so it may not be everything you ate. Part of the month means at least a week of it has nothing logged."
}

extension Vault {
    /// Drops the meals past their time, as Inglenook unlocks. They are counted into their month only while
    /// Food photos is on.
    public mutating func dropOldFoodPhotos(now: Date, calendar: Calendar) {
        let counting = foodPhotosOn
        foodLog.dropOld(now: now, calendar: calendar, counting: counting)
    }
}
