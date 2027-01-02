import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Food photos: what is kept, which is little. No picture, no calorie figure and no amount: only that a
// meal was logged, what the person called it, and whether they marked it as a takeaway or a snack, so
// the week can be counted. After 35 days only each month's counts are left (`FoodMonth`). On this device
// only, listed in What Inglenook knows (rule 6).

/// What a logged meal was, if the person says. Neither is better than the other, or than none.
public enum PhotoMealMark: String, Codable, Sendable, CaseIterable, Hashable {
    case takeaway, snack

    public var label: String { self == .takeaway ? "Takeaway" : "Snack" }
    func count(_ number: Int) -> String {
        switch self {
        case .takeaway: number == 1 ? "1 takeaway" : "\(number) takeaways"
        case .snack: number == 1 ? "1 snack" : "\(number) snacks"
        }
    }
}

/// One meal logged. No figure is in it.
public struct PhotoMeal: Codable, Sendable, Hashable, Identifiable {
    public static let maxTitleLength = 80

    /// The dish's own id when it was a planned meal, so there is only ever one entry for it, here and in
    /// Health. Otherwise its own.
    public var id: UUID
    /// The adult it is for: the person whose device it was logged on.
    public var person: UUID
    /// The day, as "2027-01-13".
    public var day: String
    public var title: String
    public var mark: PhotoMealMark?
    /// Whether Inglenook wrote an entry for it in Apple Health.
    public var inHealth: Bool

    public init(id: UUID, person: UUID, day: String, title: String, mark: PhotoMealMark?, inHealth: Bool) {
        self.id = id
        self.person = person
        self.day = day
        self.title = String(MealText.oneLine(title).prefix(Self.maxTitleLength))
        self.mark = mark
        self.inHealth = inHealth
    }

    enum CodingKeys: String, CodingKey { case id, person, day, title, mark, inHealth }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(UUID.self, forKey: .id), person: try c.decode(UUID.self, forKey: .person),
                  day: try c.decode(String.self, forKey: .day), title: try c.decodeIfPresent(String.self, forKey: .title) ?? "",
                  mark: try? c.decodeIfPresent(PhotoMealMark.self, forKey: .mark),
                  inHealth: (try? c.decodeIfPresent(Bool.self, forKey: .inHealth)) ?? false)
    }
}

/// The meals logged, and which Claude model to ask.
public struct FoodPhotoBook: Codable, Sendable, Equatable {
    /// This week and the four before.
    public static let keptDays = 35
    public static let maxMeals = 200
    public static let empty = FoodPhotoBook()

    /// Newest first.
    public private(set) var meals: [PhotoMeal] = []
    /// The Claude model chosen in Settings, AI. Nil for the starting one.
    public private(set) var model: String?
    /// The kinds of photo that have been sent once, with the exact picture on the screen first. Later ones go on one tap.
    public private(set) var sentKinds: Set<SentKind> = []
    /// Each month's counts, from the meals that have gone (`FoodMonths.swift`). Read them with `months`.
    var kept: [FoodMonth] = []
    /// Months deleted while some of their meals were still here, so those aren't counted as they go.
    var forgotten: Set<FoodMonth.ID> = []

    public enum SentKind: String, Codable, Sendable { case food, fridge }

    public init() {}

    public func hasSent(_ kind: SentKind) -> Bool { sentKinds.contains(kind) }
    public mutating func sent(_ kind: SentKind) { sentKinds.insert(kind) }
    /// Its switch has gone off, so the next one is shown first again.
    public mutating func forgetSent(_ kind: SentKind) { sentKinds.remove(kind) }

    enum CodingKeys: String, CodingKey { case meals, model, sentKinds, kept = "months", forgotten = "forgottenMonths" }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        meals = (try? c.decodeIfPresent([Lenient<PhotoMeal>].self, forKey: .meals))?.compactMap(\.value) ?? []
        kept = (try? c.decodeIfPresent([Lenient<FoodMonth>].self, forKey: .kept))?.compactMap(\.value) ?? []
        forgotten = (try? c.decodeIfPresent(Set<FoodMonth.ID>.self, forKey: .forgotten)) ?? []
        sentKinds = (try? c.decodeIfPresent(Set<SentKind>.self, forKey: .sentKinds)) ?? []
        setModel(try? c.decodeIfPresent(String.self, forKey: .model))
    }

    /// Keeps a meal, in place of any with the same id: a planned meal photographed twice is still one.
    public mutating func keep(_ meal: PhotoMeal) {
        meals.removeAll { $0.id == meal.id }
        meals.insert(meal, at: 0)
        guard meals.count > Self.maxMeals else { return }
        for gone in meals.suffix(meals.count - Self.maxMeals) { countGoing(gone) }
        meals.removeLast(meals.count - Self.maxMeals)
    }

    public mutating func remove(_ id: PhotoMeal.ID) { meals.removeAll { $0.id == id } }

    public mutating func removeAllMeals() { meals = [] }

    /// "Remove what Inglenook wrote" took every entry out of Health.
    public mutating func leftHealth() {
        for index in meals.indices { meals[index].inHealth = false }
    }

    public mutating func setModel(_ model: String?) {
        self.model = model.flatMap { FoodPhotos.isClaude($0) && $0 != FoodPhotoAsk.startModel ? $0 : nil }
    }

    /// Drops meals from more than `keptDays` days ago, each added to its month's counts first, and any whose
    /// day can't be read.
    /// - Parameter counting: false with Food photos off, when a meal goes without being counted.
    public mutating func dropOld(now: Date, calendar: Calendar, counting: Bool = true) {
        guard let first = calendar.date(byAdding: .day, value: -Self.keptDays, to: calendar.startOfDay(for: now)) else { return }
        var staying: [PhotoMeal] = []
        for meal in meals {
            guard let day = MealDay.date(meal.day, calendar: calendar) else { continue }
            if day < first { countGoing(meal, counting: counting) } else { staying.append(meal) }
        }
        meals = staying
        closeMonths(now: now, calendar: calendar)
    }

    public func meals(for person: UUID, on days: [String]) -> [PhotoMeal] {
        meals.filter { $0.person == person && days.contains($0.day) }
    }
}

public enum FoodPhotos {
    /// Whose meals can be photographed: this device's person, and only an adult, as for Apple Health.
    /// A child's food is never given a figure, so there is no way in for a child's profile.
    public static func person(in book: ProfileBook) -> FamilyProfile? { HealthNutrition.person(in: book) }

    /// Why it can't be used yet, or nil when it can.
    public static func problem(in book: ProfileBook) -> String? {
        guard let person = book.ownerProfile else { return "Say which one is you: this is for an adult's own meals." }
        if person.stage == .child { return "Food photos are for an adult's own meals, so there are none for a child's profile." }
        return person.mayBeChild ? "Say whether \(person.name) is an adult or a child first: food photos are for an adult's own meals." : nil
    }

    static func isClaude(_ model: String) -> Bool {
        model.hasPrefix("claude-") && model.count <= 80 && model.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == ".") }
    }

    /// A dish on the plan the photo may be of.
    public struct PlannedDish: Sendable, Hashable, Identifiable {
        public var id: UUID
        public var slot: MealSlot
        public var title: String
    }

    /// What this person has on the plan for a day.
    public static func planned(on day: String, for person: UUID, in book: MealBook) -> [PlannedDish] {
        book.plan.meals(on: day).flatMap { meal in
            meal.dishes.filter { $0.eaters.contains(person) }.map { PlannedDish(id: $0.id, slot: meal.slot, title: $0.title(for: person)) }
        }
    }

    /// What Apple Health would be given: the one figure the person agreed to, and nothing else. Nil until
    /// the foods and the figure are confirmed. For a planned dish the entry has the dish's own id and time,
    /// so it takes the place of any written for it before and never adds a second.
    public static func entry(for draft: PhotoMealDraft, planned: PlannedDish?, id: UUID, now: Date, calendar: Calendar) -> HealthEntry? {
        guard let figure = draft.figure else { return nil }
        var date = now
        if let planned {
            date = calendar.date(bySettingHour: HealthNutrition.hour(for: planned.slot), minute: 0, second: 0, of: now) ?? now
        }
        return HealthEntry(id: planned?.id ?? id, title: planned?.title ?? draft.title, date: date, amounts: [.energy: Double(figure)])
    }

    /// "2 takeaways and 1 snack, from 5 meals logged here this week." Counts only, with no word on whether
    /// that is a lot or a little, and it says what it leaves out.
    public static func weekLine(_ meals: [PhotoMeal]) -> String {
        guard !meals.isEmpty else { return "Nothing logged here this week." }
        let logged = meals.count == 1 ? "1 meal" : "\(meals.count) meals"
        let marks = PhotoMealMark.allCases.compactMap { mark -> String? in
            let number = meals.filter { $0.mark == mark }.count
            return number == 0 ? nil : mark.count(number)
        }
        guard !marks.isEmpty else { return "\(logged) logged here this week." }
        return "\(marks.joined(separator: " and ")), from \(logged) logged here this week."
    }

    public static let weekFooter = "This covers only what you logged here, so it may not be everything you ate."
}

extension Vault {
    /// Switched on in Settings, and there is an adult for it to be for.
    public var foodPhotosOn: Bool { policy.allows(.read, on: .foodPhotos) && FoodPhotos.person(in: profiles) != nil }

    /// The guard for a food photo: Anthropic's host, while Food photos is on and there is a Claude key, and
    /// nothing that any other source or brain declares.
    public var foodPhotoGuard: NetworkGuard {
        NetworkGuard(allowing: foodPhotosOn && brainKey(for: .claude) != nil ? [FoodPhotoAsk.host] : [])
    }

    /// The Claude model a food photo goes to.
    public var foodPhotoModel: String { foodLog.model ?? FoodPhotoAsk.startModel }

    /// The models to offer: the starting one, then every Claude model already in use or listed at the last key check.
    public var foodPhotoModels: [String] {
        var models = [FoodPhotoAsk.startModel]
        for model in [foodPhotoModel] + BrainRouting.models(for: .claude, in: self) where FoodPhotos.isClaude(model) && !models.contains(model) {
            models.append(model)
        }
        return models
    }

    /// The request for this picture as things stand now, or why there is none.
    public func foodPhotoRequest(_ picture: CheckedPicture) throws -> URLRequest {
        guard foodPhotosOn else { throw FoodPhotoAsk.Refusal.off }
        return try FoodPhotoAsk.request(picture, model: foodPhotoModel, apiKey: brainKey(for: .claude))
    }
}
