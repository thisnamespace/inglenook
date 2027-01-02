import Foundation

// What the person chose for Home (Michael, 29 and 30 Dec 2026): more of a card, less of it, always there or never.
// Everything else about Home is judged from the day (`HomeJudge`). Plain code, with no brain (rule 12), kept in the
// vault for this device only.

/// A part of the house and the day that can be asked for on Home, whether or not it has something to say.
public enum HomePart: String, CaseIterable, Sendable, Hashable, Identifiable {
    // In the order What Home shows lists them.
    case toDos, checkIns, visitors, house, aims, movement
    // Named as `HouseFeature` is.
    case meals, shopping, bills, money, chores, daysOut, collections, gifts
    case support

    public var id: String { rawValue }

    /// The feature it is the way in to. Nil for the rest.
    public var feature: HouseFeature? { HouseFeature(rawValue: rawValue) }

    public init(_ feature: HouseFeature) {
        switch feature {
        case .meals: self = .meals
        case .shopping: self = .shopping
        case .bills: self = .bills
        case .money: self = .money
        case .chores: self = .chores
        case .daysOut: self = .daysOut
        case .collections: self = .collections
        case .gifts: self = .gifts
        }
    }

    public var title: String {
        switch self {
        case .toDos: "To do"
        case .checkIns: "Check-ins"
        case .visitors: "Visitors"
        case .house: "The house"
        case .aims: "Family aims"
        case .movement: "Steps and standing"
        case .support: "Sit with me, Rough day and Now"
        case .meals: "Tonight's dinner"
        case .shopping, .bills, .money, .chores, .daysOut, .collections, .gifts: feature?.title ?? rawValue
        }
    }

    /// When it is on Home with nothing chosen for it.
    public var usually: String {
        switch self {
        case .toDos: "When something is due"
        case .checkIns: "On days you have one"
        case .visitors: "In the days before a visit"
        case .house: "When something is low or due"
        case .aims: "While you have an aim"
        case .movement: "With steps or standing on"
        case .support: "With Extra support on"
        case .meals: "In the day, once it is planned"
        case .shopping: "When there is something to buy"
        case .bills: "When one is due soon"
        case .money, .chores, .daysOut, .collections, .gifts: "On its own page, unless you ask for it here"
        }
    }

    /// What can be chosen for it. Dinner is a line in the day, so it is there or it isn't.
    public var choices: [HomeChoice] { self == .meals ? [.never] : HomeChoice.allCases }
}

extension HouseFeature {
    /// What a tap does, on a card asked for with nothing in it yet.
    public var firstTap: String {
        switch self {
        case .meals: "Plan a dinner"
        case .shopping: "Add something to buy"
        case .bills: "Add a bill or renewal"
        case .money: "Read a bank statement"
        case .chores: "Set up stars"
        case .daysOut: "Find somewhere to go"
        case .collections: "Start a collection"
        case .gifts: "Add an idea"
        }
    }
}

/// What a person may choose for a card, by holding it.
public enum HomeChoice: String, CaseIterable, Sendable, Hashable, Identifiable {
    case more, less, always, never

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .more: "More of this"
        case .less: "Less of this"
        case .always: "Always show it"
        case .never: "Never on Home"
        }
    }

    /// Beside its name in What Home shows.
    public var value: String {
        switch self {
        case .more: "More of it"
        case .less: "Less of it"
        case .always: "Always"
        case .never: "Never"
        }
    }

    /// What a tap did, for the line with Undo.
    public func done(_ title: String) -> String {
        switch self {
        case .more: "More of \(title) on Home"
        case .less: "Less of \(title) on Home"
        case .always: "\(title) always shows"
        case .never: "\(title) is off Home"
        }
    }
}

/// What was chosen for each card. Kept as names, so a choice made in a newer version keeps through an older one.
public struct HomeLayout: Codable, Sendable, Equatable {
    /// Each card's kept name.
    private var chosen: [String: HomeChoice]
    /// What matters most, as names, in order.
    private var picked: [String] = []

    /// Home as it starts: nothing chosen.
    public static let standard = HomeLayout()

    /// Said at the foot of What Home shows.
    public static let alwaysShown = "These always show: the date, your day, anything that couldn't be saved, a change waiting for your tap, a clash today, an allergy warning, a medicine nobody marked, and a check-in that is asking now."

    /// The most to-dos listed on Home.
    public static let mostToDos = 3

    public init() { chosen = [:] }

    /// `hidden` and `pinned` are the names from when a part could only be taken off or kept there.
    enum CodingKeys: String, CodingKey { case hidden, pinned, more, less, first }

    private static func key(_ choice: HomeChoice) -> CodingKeys {
        switch choice {
        case .never: .hidden
        case .always: .pinned
        case .more: .more
        case .less: .less
        }
    }

    /// A list that can't be read is as Home starts, and the rest is kept.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        // A name in two lists, as an older version could leave it, is the last of these.
        for choice in [HomeChoice.more, .less, .always, .never] {
            let names = ((try? c.decodeIfPresent([String].self, forKey: Self.key(choice))) ?? nil) ?? []
            for name in names { chosen[name] = choice }
        }
        picked = ((try? c.decodeIfPresent([String].self, forKey: .first)) ?? nil) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        for choice in HomeChoice.allCases {
            // In one order, so the same Home is always the same bytes.
            try c.encode(chosen.filter { $0.value == choice }.keys.sorted(), forKey: Self.key(choice))
        }
        if !picked.isEmpty { try c.encode(picked, forKey: .first) }
    }

    // MARK: What matters most

    /// The most that can be picked.
    public static let mostPicks = 3

    /// What this person said matters most (agreed 1 Jan 2027), in their order. It comes straight after the day on Home, and
    /// counts for more than anything Home has learned. Only what must be seen goes above it.
    public var picks: [FeaturePlace] { Array(picked.compactMap(FeaturePlace.init(rawValue:)).prefix(Self.mostPicks)) }

    /// Picks it, last, or takes it out. Nothing happens once there are as many as there can be.
    public mutating func togglePick(_ place: FeaturePlace) {
        var now = picks
        if let at = now.firstIndex(of: place) { now.remove(at: at) } else if now.count < Self.mostPicks { now.append(place) }
        picked = now.map(\.rawValue)
    }

    /// Home as it starts, with what matters most left as it is.
    public var withoutChoices: HomeLayout {
        var layout = HomeLayout()
        layout.picked = picked
        return layout
    }

    /// Whether a card only says again what a pick says, in its own place. What must be seen is never taken out.
    public func isSaidByAPick(_ card: HomeCard) -> Bool {
        guard !card.mustShow, let part = card.id.homePart else { return false }
        return picks.contains { $0.homePart == part }
    }

    public func choice(for id: HomeCardID) -> HomeChoice? { chosen[id.kept] }

    /// Nil is back to how it starts: judged by what helps.
    public mutating func choose(_ choice: HomeChoice?, for id: HomeCardID) { chosen[id.kept] = choice }

    public func isNever(_ part: HomePart) -> Bool { choice(for: .part(part)) == .never }

    /// Whether it was asked for, so it is a card with nothing to say too.
    public func asksFor(_ part: HomePart) -> Bool {
        let choice = choice(for: .part(part))
        return choice == .always || choice == .more
    }

    /// Everything with a choice, the parts first and in order.
    public var all: [HomeCardID] {
        let known = HomePart.allCases.map(HomeCardID.part) + HomeAside.allCases.map(HomeCardID.aside)
        return known.filter { choice(for: $0) != nil }
    }

    /// The to-dos with a row on Home. A change waiting on any other goes to the top, never out of sight.
    public func toDoRows(_ toDos: [FamilyReminder]) -> [FamilyReminder] {
        isNever(.toDos) && !picks.contains(.toDo) ? [] : Array(toDos.prefix(Self.mostToDos))
    }

    /// What Settings, Privacy, What Inglenook knows says of it. Empty for Home as it starts.
    public var listings: [String] {
        let first = picks.isEmpty ? [] : ["What matters most: \(picks.map(\.title).joined(separator: ", "))"]
        return first + HomeChoice.allCases.compactMap { choice in
            let titles = all.filter { self.choice(for: $0) == choice }.map(\.title)
            return titles.isEmpty ? nil : "\(choice.label): \(titles.joined(separator: ", "))"
        }
    }
}

// MARK: What shows whatever is chosen

extension CheckInLog {
    /// Whether a check-in is asking now: its first ask has come, its last hasn't gone, and it has had no
    /// answer or the time it was put off to has passed.
    /// - Parameter lastEventEnd: when today's last timed event ends, for one that waits for it.
    public func isAsking(_ checkIn: CheckIn, lastEventEnd: Date?, now: Date, calendar: Calendar) -> Bool {
        guard case .waiting(let later) = state(of: checkIn, on: now, now: now, calendar: calendar),
              let first = checkIn.firstAsk(on: now, lastEventEnd: lastEventEnd, calendar: calendar) else { return false }
        return now >= first && later.map { now >= $0 } ?? true
    }

    /// A medicine whose last ask today has gone with no answer.
    public func isMissedMedicine(_ checkIn: CheckIn, now: Date, calendar: Calendar) -> Bool {
        checkIn.isMedication && state(of: checkIn, on: now, now: now, calendar: calendar) == .notMarked
    }
}

extension VisitPlan {
    /// They have an allergy, or a dish planned while they are here may hold what they can't have.
    public var hasAllergyWarning: Bool { visitor.allergyLine != nil || !serious.isEmpty }
}
