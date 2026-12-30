import Foundation

// Where each person has lunch, which decides what leftovers are safe for it (Michael, 30 Dec 2026: "I think they can be
// used for lunches as well"). Asked once for each person, the first time there is something left for them, and kept
// with what is in (`Pantry`): in the vault, listed under Use what we have to change or take back (rule 6).
//
// The rules are published ones. The Food Standards Agency, in "How to chill, freeze and defrost food safely"
// (gov.uk, read 30 Dec 2026): leftovers within 48 hours, and they may be eaten cold if they were cooked, cooled and
// in the fridge within two hours. Its "Safer food, better business for childminders": food taken out is kept cold in a
// cool bag with ice blocks until it is eaten, and rice is used within 24 hours. The NHS says the same of rice.

/// The answer to "Can lunch be heated there?"
public enum LunchPlace: String, Codable, Sendable, CaseIterable, Hashable {
    case home
    /// Taken with them, to heat there.
    case heated
    /// Taken with them, to eat cold from a fridge or a cool bag.
    case keptCold
    /// Taken with them, with no way to do either.
    case neither
    /// School or nursery gives them lunch, so there is nothing to take.
    case given

    public var answer: String {
        switch self {
        case .home: "Eats at home"
        case .heated: "Yes, it can be heated there"
        case .keptCold: "No, but it can be kept cold"
        case .neither: "No, neither"
        case .given: "Lunch is given there"
        }
    }

    /// As it is listed beside a name.
    public var label: String {
        switch self {
        case .home: "At home"
        case .heated: "Can be heated"
        case .keptCold: "Kept cold"
        case .neither: "Neither"
        case .given: "Given there"
        }
    }

    /// Whether leftovers may be eaten here, and how. Nil when they may not. Rice, and anything from the freezer, is
    /// only ever for heating.
    func way(holdsRice: Bool, isFrozen: Bool) -> LunchWay? {
        switch self {
        case .home, .heated: return LunchWay.hot
        case .keptCold: return holdsRice || isFrozen ? nil : LunchWay.cold
        case .neither, .given: return nil
        }
    }
}

enum LunchWay: Sendable, Hashable { case hot, cold }

/// Lunches from leftovers: whether they are planned, and where each person has theirs.
public struct LunchSettings: Codable, Sendable, Hashable {
    /// On to start with, and nothing at all while Use what we have is off.
    public internal(set) var isOn = true
    /// By profile id.
    private var places: [String: LunchPlace] = [:]
    /// People the question was passed by for. It isn't asked again, and leftovers aren't planned for them.
    private var skipped: Set<String> = []

    public init() {}

    enum CodingKeys: String, CodingKey { case isOn, places, skipped }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        isOn = (try? c.decodeIfPresent(Bool.self, forKey: .isOn)) ?? true
        // An answer only a newer build knows is as if it was never given, and is asked again.
        places = ((try? c.decodeIfPresent([String: Lenient<LunchPlace>].self, forKey: .places)) ?? [:]).compactMapValues(\.value)
        skipped = (try? c.decodeIfPresent(Set<String>.self, forKey: .skipped)) ?? []
    }

    public var knowsSomething: Bool { !places.isEmpty || !skipped.isEmpty }

    public func place(of person: UUID) -> LunchPlace? { places[person.uuidString] }

    func isSkipped(_ person: UUID) -> Bool { skipped.contains(person.uuidString) }

    mutating func set(_ place: LunchPlace?, for person: UUID) {
        places[person.uuidString] = place
        skipped.remove(person.uuidString)
    }

    mutating func skip(_ person: UUID) { skipped.insert(person.uuidString) }

    mutating func forget(_ person: UUID) { set(nil, for: person) }

    mutating func forgetEveryone() {
        places = [:]
        skipped = []
    }
}

extension Pantry {
    public mutating func setPlansLunches(_ on: Bool) { lunches.isOn = on }

    /// Nil takes the answer back, and it is asked again when there is something left for them.
    public mutating func setLunchPlace(_ place: LunchPlace?, for person: UUID) { lunches.set(place, for: person) }

    public mutating func skipLunchQuestion(for person: UUID) { lunches.skip(person) }
}

extension MealBook {
    /// Where someone has lunch on a day. Someone who eats elsewhere on set days is at home on the others. For anyone
    /// else what they said holds every day. Nil when nobody has said.
    public func lunchPlace(of person: UUID, on day: String, calendar: Calendar) -> LunchPlace? {
        let said = pantry.lunches.place(of: person)
        // "At home" was said before it was known they are out that day.
        if elsewhere(on: day, at: .lunch, calendar: calendar).contains(where: { $0.person == person }) { return said == .home ? nil : said }
        if eatsLunchOut(person) { return .home }
        return said
    }

    /// Whether Eats elsewhere has them out for lunch on some days, so "Eats at home" is no answer.
    public func eatsLunchOut(_ person: UUID) -> Bool {
        eatsElsewhere.contains { $0.person == person && $0.isComplete && $0.slots.contains(.lunch) }
    }
}

/// How to eat a leftover safely at lunch, or why someone shouldn't.
public struct LunchNote: Sendable, Hashable, Identifiable {
    public var text: String
    /// It isn't safe for someone as it is planned.
    public var isWarning: Bool
    public var id: String { text }
}

extension MealBook {
    /// What to say of a lunch that is an earlier meal's leftovers, by where each person eats it. Empty for any other
    /// meal, and with Use what we have off.
    public func lunchNotes(for dish: Dish, on day: String, at slot: MealSlot, people: [FamilyProfile], calendar: Calendar) -> [LunchNote] {
        guard pantry.isOn, slot == .lunch, let source = dish.leftoverOf else { return [] }
        let kept = pantry.leftover(of: source), isFrozen = kept?.frozenOn != nil
        let holdsRice = kept?.holdsRice ?? plan.dish(source).map { LeftoverRules.holdsRice(title: $0.title, ingredients: everything(in: $0)) } ?? true
        let eating = people.filter { dish.eaters.contains($0.id) }
        func names(_ place: LunchPlace?) -> String? {
            let found = eating.filter { lunchPlace(of: $0.id, on: day, calendar: calendar) == place }.map(\.name)
            return found.isEmpty ? nil : Recipients.list(found)
        }
        var notes: [LunchNote] = []
        func say(_ text: String, isWarning: Bool = false) { notes.append(LunchNote(text: text, isWarning: isWarning)) }

        if let who = names(.neither) { say("\(who) can't heat it or keep it cold there, so it isn't safe to take.", isWarning: true) }
        if let who = names(.keptCold) {
            if isFrozen {
                say("\(who) can't heat it there, and food from the freezer isn't for eating cold.", isWarning: true)
            } else if holdsRice {
                say("\(who) can't heat it there, and it has rice in it, or may have, so it isn't for eating cold.", isWarning: true)
            } else {
                say("\(who): keep it in a fridge or a cool bag with an ice pack, and eat it cold.")
            }
        }
        if let who = names(.heated) { say("\(who): keep it in a fridge or a cool bag with an ice pack, then heat it until it's steaming hot, once only.") }
        // The day's answer for someone given lunch there is no help with one they take.
        let unsaid = eating.filter { [nil, .given].contains(lunchPlace(of: $0.id, on: day, calendar: calendar)) }.map(\.name)
        if !unsaid.isEmpty { say("\(Recipients.list(unsaid)): check that it can be kept cold or heated there.") }
        if eating.isEmpty || names(.home) != nil { say("Heat it until it's steaming hot all the way through, once only.") }
        say(isFrozen ? "Thaw it in the fridge and eat it within a day." : "Only if it went in the fridge within 2 hours of cooking.")
        if kept?.much == .some { say("There may only be enough for one.") }
        return notes
    }
}
