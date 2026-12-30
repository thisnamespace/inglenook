import Foundation

// The washing: a light plan, not a chore chart. The person says which days they usually wash, where it dries and
// which of those places a guest sleeps in. Plain code then says one useful thing at the right time. Visitors are
// shown to no brain, so neither is anything here, and none of it shows outside the lock.

/// Somewhere washing dries, such as the spare room.
public struct DryingPlace: Codable, Sendable, Hashable, Identifiable {
    public static let loadsRange = 1...6
    public static let maxNameLength = 40

    public var id: UUID
    public var name: String
    /// How many loads can dry there at once.
    public var loads: Int
    /// A guest who stays the night needs it.
    public var guestsUse: Bool
    /// It is outside, so the weather matters.
    public var isOutside: Bool

    public init(id: UUID = UUID(), name: String, loads: Int = 1, guestsUse: Bool = false, isOutside: Bool = false) {
        self.id = id
        self.name = String(MealText.oneLine(name).prefix(Self.maxNameLength))
        self.loads = min(max(loads, Self.loadsRange.lowerBound), Self.loadsRange.upperBound)
        self.guestsUse = guestsUse
        self.isOutside = isOutside
    }

    enum CodingKeys: String, CodingKey { case id, name, loads, guestsUse, isOutside }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(UUID.self, forKey: .id), name: try c.decode(String.self, forKey: .name),
                  loads: try c.decodeIfPresent(Int.self, forKey: .loads) ?? 1, guestsUse: try c.decodeIfPresent(Bool.self, forKey: .guestsUse) ?? false,
                  isOutside: try c.decodeIfPresent(Bool.self, forKey: .isOutside) ?? false)
    }

    /// One just named, with what the name says of it already ticked, to change.
    public static func named(_ name: String) -> DryingPlace {
        let words = " " + MealText.folded(name) + " "
        func says(_ any: [String]) -> Bool { any.contains { words.contains($0) } }
        return DryingPlace(name: name, guestsUse: says([" spare ", " guest "]), isOutside: says([" garden ", " outside ", " washing line ", " balcony "]))
    }

    /// "Spare room, 2 loads".
    public var line: String { "\(name), \(loads == 1 ? "1 load" : "\(loads) loads")" }
}

public struct LaundryPlan: Codable, Sendable, Hashable {
    public static let mostPlaces = 6

    /// Calendar weekdays: 1 is Sunday, 7 is Saturday.
    public var weekdays: Set<Int>
    public var places: [DryingPlace]

    public init(weekdays: Set<Int> = [], places: [DryingPlace] = []) {
        self.weekdays = weekdays.filter { (1...7).contains($0) }
        self.places = Array(places.prefix(Self.mostPlaces))
    }

    /// Not set up, as a fresh install is.
    public static let none = LaundryPlan()

    enum CodingKeys: String, CodingKey { case weekdays, places }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(weekdays: (try? c.decodeIfPresent(Set<Int>.self, forKey: .weekdays)) ?? [],
                  places: ((try? c.decodeIfPresent([Lenient<DryingPlace>].self, forKey: .places)) ?? []).compactMap(\.value))
    }

    /// In one order, so the same plan is always the same bytes.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(weekdays.sorted(), forKey: .weekdays)
        try c.encode(places, forKey: .places)
    }

    /// Nothing is said until there is a wash day and somewhere to dry.
    public var isSetUp: Bool { !weekdays.isEmpty && !places.isEmpty }

    public var loads: Int { places.reduce(0) { $0 + $1.loads } }

    /// "Monday and Wednesday", Monday first.
    public var daysLine: String {
        let names = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
        return Recipients.list([2, 3, 4, 5, 6, 7, 1].filter(weekdays.contains).map { names[$0 - 1] })
    }

    /// The places someone staying needs: those marked, or only the one in their own room when that is noted.
    func places(neededBy room: String) -> [DryingPlace] {
        let marked = places.filter(\.guestsUse), room = MealText.folded(room)
        let theirs = room.isEmpty ? [] : marked.filter { MealText.folded($0.name).contains(room) }
        return theirs.isEmpty ? marked : theirs
    }

    /// "the spare room", but "Ella's room" and "the airer" as they are.
    static func named(_ place: DryingPlace) -> String {
        let folded = place.name.lowercased()
        if folded.contains("'s ") || folded.contains("\u{2019}s ") { return place.name }
        return folded.hasPrefix("the ") || folded.hasPrefix("our ") ? inSentence(place.name) : "the \(inSentence(place.name))"
    }

    /// Without its capital, for the middle of a sentence. Words all in capitals stay.
    static func inSentence(_ text: String) -> String {
        guard let second = text.dropFirst().first, !second.isUppercase else { return text }
        return text.prefix(1).lowercased() + text.dropFirst()
    }
}

/// One line about the washing, put away with OK.
public struct LaundryTip: Sendable, Hashable, Identifiable {
    /// What it is about, so it isn't said again: a visit's random id, or a day. Never a name.
    public let key: String
    public let text: String
    public var id: String { key }
}

public enum LaundryAdvice {
    /// How many days before someone arrives it is said, and how far ahead a question looks.
    static let daysAhead = 5
    static let askedAhead = 14
    /// Washing needs a clear day to dry before a guest has the room.
    static let clearDays = 2

    /// Someone staying at least a night.
    struct Stay { let id: UUID, name: String, from: String, until: String, room: String }

    static func stays(_ visitors: VisitorBook, today: String) -> [Stay] {
        visitors.visits.filter { $0.until > $0.day && $0.until >= today }.compactMap { visit in
            visitors.visitor(visit.visitorID).map { Stay(id: visit.id, name: $0.name, from: visit.day, until: visit.until, room: $0.room) }
        }.sorted { ($0.from, $0.name) < ($1.from, $1.name) }
    }

    // MARK: The one line for home

    /// The line for now, or nil. A guest comes before the weather, and one put away isn't said again.
    /// - Parameter weather: the days Apple Weather gave, or none with Weather off.
    public static func tip(_ book: HouseBook, visitors: VisitorBook, weather: [WeatherDay], now: Date, calendar: Calendar) -> LaundryTip? {
        let plan = book.laundry
        guard plan.isSetUp else { return nil }
        let today = MealDay.stamp(now, calendar: calendar)
        var tips: [LaundryTip] = []
        for stay in stays(visitors, today: today) {
            let isHere = stay.from <= today
            guard isHere ? washesSoon(plan, now: now, calendar: calendar) : stay.from <= HouseBook.day(daysAhead, after: today, calendar: calendar),
                  let said = words(about: stay, plan: plan, now: now, calendar: calendar) else { continue }
            tips.append(LaundryTip(key: "\(isHere ? "here" : "coming")|\(stay.id.uuidString)|\(stay.from)", text: said))
        }
        if let dry = dryTomorrow(plan, weather: weather, now: now, calendar: calendar) { tips.append(dry) }
        return tips.first { !book.putAway.contains($0.key) }
    }

    /// "Gran arrives Friday and needs the spare room. Last wash there is Wednesday."
    private static func words(about stay: Stay, plan: LaundryPlan, now: Date, calendar: Calendar) -> String? {
        let taken = plan.places(neededBy: stay.room)
        guard !taken.isEmpty else { return nil }
        let today = MealDay.stamp(now, calendar: calendar)
        let other = plan.places.first { place in !taken.contains(place) && !place.isOutside } ?? plan.places.first { !taken.contains($0) }
        let room = Recipients.list(taken.map(LaundryPlan.named)), until = day(stay.until, now: now, calendar: calendar)
        if stay.from > today {
            let arrives = "\(stay.name) arrives \(day(stay.from, now: now, calendar: calendar)) and needs \(room)."
            let lastDry = HouseBook.day(-clearDays, after: stay.from, calendar: calendar)
            if let last = washDays(plan, from: today, to: lastDry, calendar: calendar).last {
                return "\(arrives) Last wash there is \(day(last, now: now, calendar: calendar))."
            }
            return "\(arrives) Clear the washing first." + (other.map { " Until \(until), dry in \(LaundryPlan.named($0))." } ?? "")
        }
        if let other { return "\(stay.name) is here until \(until). Dry in \(LaundryPlan.named(other)) for now, \(other.loads == 1 ? "1 load" : "\(other.loads) loads") at a time." }
        let after = HouseBook.day(1, after: stay.until, calendar: calendar)
        guard let next = washDays(plan, from: after, to: HouseBook.day(7, after: after, calendar: calendar), calendar: calendar).first else { return nil }
        return "\(stay.name) is here until \(until). The next wash to dry in \(room) is \(day(next, now: now, calendar: calendar))."
    }

    /// Said the day before a good one, when it is a change or a wash day, so a dry week isn't said each day.
    private static func dryTomorrow(_ plan: LaundryPlan, weather: [WeatherDay], now: Date, calendar: Calendar) -> LaundryTip? {
        guard plan.places.contains(where: \.isOutside), let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)),
              let ahead = WeatherRules.day(tomorrow, in: weather, calendar: calendar), isGood(ahead) else { return nil }
        let today = WeatherRules.day(now, in: weather, calendar: calendar).map(isGood) ?? false
        guard !today || plan.weekdays.contains(calendar.component(.weekday, from: tomorrow)) else { return nil }
        return LaundryTip(key: "dry|\(MealDay.stamp(tomorrow, calendar: calendar))",
                          text: isBreezy(ahead) ? "Dry and breezy tomorrow, good for bedding." : "Dry tomorrow, good for bedding.")
    }

    // MARK: "When should I do the washing?"

    public static let notSetUp = "Tell me your wash days and where it dries first, in Settings, The house. It takes under a minute."

    public static func answer(_ plan: LaundryPlan, visitors: VisitorBook, weather: [WeatherDay], now: Date, calendar: Calendar) -> String {
        guard plan.isSetUp else { return notSetUp }
        let today = MealDay.stamp(now, calendar: calendar)
        var parts: [String] = []
        // Today counts only while there is a morning left to dry in.
        let first = calendar.component(.hour, from: now) < 12 ? 0 : 1
        let days = (first...3).compactMap { calendar.date(byAdding: .day, value: $0, to: calendar.startOfDay(for: now)) }
            .compactMap { WeatherRules.day($0, in: weather, calendar: calendar) }
        let dry: WeatherDay? = plan.places.contains { $0.isOutside } ? days.first { isGood($0) } : nil
        if let dry {
            let name = HouseBook.capitalised(day(MealDay.stamp(dry.date, calendar: calendar), now: now, calendar: calendar))
            parts.append("\(name) looks dry\(isBreezy(dry) ? " and breezy" : ""), so it can go outside.")
        } else if let next = washDays(plan, from: HouseBook.day(first, after: today, calendar: calendar), to: HouseBook.day(7, after: today, calendar: calendar),
                                      calendar: calendar).first {
            parts.append("\(HouseBook.capitalised(day(next, now: now, calendar: calendar))), your next wash day.")
        }
        let soon = stays(visitors, today: today).first { $0.from <= HouseBook.day(askedAhead, after: today, calendar: calendar) }
        if let said = soon.flatMap({ words(about: $0, plan: plan, now: now, calendar: calendar) }) {
            parts.append(said)
        } else if dry == nil {
            parts.append("There's room to dry \(plan.loads == 1 ? "1 load" : "\(plan.loads) loads").")
        }
        return parts.joined(separator: " ")
    }

    // MARK: Helpers

    /// The wash days from one day to another, both included.
    static func washDays(_ plan: LaundryPlan, from: String, to: String, calendar: Calendar) -> [String] {
        var found: [String] = [], day = from
        while day <= to, found.count < 31 {
            if let date = MealDay.date(day, calendar: calendar), plan.weekdays.contains(calendar.component(.weekday, from: date)) { found.append(day) }
            let next = HouseBook.day(1, after: day, calendar: calendar)
            guard next > day else { break }
            day = next
        }
        return found
    }

    private static func washesSoon(_ plan: LaundryPlan, now: Date, calendar: Calendar) -> Bool {
        let today = MealDay.stamp(now, calendar: calendar)
        return !washDays(plan, from: today, to: HouseBook.day(1, after: today, calendar: calendar), calendar: calendar).isEmpty
    }

    private static func day(_ stamp: String, now: Date, calendar: Calendar) -> String {
        MealDay.date(stamp, calendar: calendar).map { DiaryAnswer.dayName($0, now: now, calendar: calendar) } ?? stamp
    }

    private static let wetWords = ["rain", "drizzle", "shower", "snow", "sleet", "hail", "fog", "thunder", "storm", "flurr", "wintry", "blizzard"]

    /// Dry enough and warm enough to hang washing out.
    static func isGood(_ day: WeatherDay) -> Bool {
        let words = (day.words + " " + day.symbol).lowercased()
        return day.rainChance < 30 && day.high >= 8 && !wetWords.contains { words.contains($0) }
    }

    static func isBreezy(_ day: WeatherDay) -> Bool {
        let words = (day.words + " " + day.symbol).lowercased()
        return words.contains("breez") || words.contains("wind")
    }
}
