import Foundation

// One new thing at a time (Pip, 1 Jan 2027: "should be able to onboard different functionality at different points"). Home
// offers something when what the person has done makes it useful, and never more than one. Plain code decides, with no brain
// (rule 12). It is only ever on Home: never a notification, never late at night, and never again after "No thanks".

/// Something Home may offer.
public enum NextThing: Sendable, Hashable, Identifiable {
    /// Something they said matters most, and haven't started.
    case picked(FeaturePlace)
    case checkIn, dinners, gifts, workoutReminders, budget, daysOut, pastConversations, outside

    /// What matters most comes first, in their own order. The rest go by how soon they stop being of use.
    static let others: [NextThing] = [.gifts, .daysOut, .checkIn, .workoutReminders, .budget, .dinners, .pastConversations, .outside]

    /// What it is kept under.
    public var id: String {
        switch self {
        case .picked(let place): "place-\(place.rawValue)"
        case .checkIn: "checkIn"
        case .dinners: "dinners"
        case .gifts: "gifts"
        case .workoutReminders: "workoutReminders"
        case .budget: "budget"
        case .daysOut: "daysOut"
        case .pastConversations: "pastConversations"
        case .outside: "outside"
        }
    }

    public init?(id: String) {
        if id.hasPrefix("place-"), let place = FeaturePlace(rawValue: String(id.dropFirst(6))) {
            self = .picked(place)
        } else if let one = Self.others.first(where: { $0.id == id }) {
            self = one
        } else {
            return nil
        }
    }

    /// The feature it is about. Nil for the two that aren't one.
    public var place: FeaturePlace? {
        switch self {
        case .picked(let place): place
        case .checkIn: .toDo
        case .dinners: .meals
        case .gifts: .gifts
        case .workoutReminders: .workouts
        case .budget: .money
        case .daysOut: .daysOut
        case .pastConversations, .outside: nil
        }
    }

    public var title: String {
        switch self {
        case .picked(let place): place.title
        case .checkIn: "A check-in for what keeps waiting"
        case .dinners: "Plan the week's dinners"
        case .gifts: "A birthday next month"
        case .workoutReminders: "Reminders for workout days"
        case .budget: "A budget for the month"
        case .daysOut: "Nothing on this weekend"
        case .pastConversations: "Look back at what you asked"
        case .outside: "Widgets, buttons and Siri"
        }
    }

    /// Why now, and what it does.
    public var line: String {
        switch self {
        case .picked(let place): "You said this matters to you. \(place.line)"
        case .checkIn: "A to-do that repeats has been left a few times. A check-in asks until it is done."
        case .dinners: "You have been adding to the shopping list by hand. What the dinners need can go on it with a tap."
        case .gifts: "One of the children has a birthday next month. Write ideas down now, and they are there when you need them."
        case .workoutReminders: "That is two workouts done. A reminder can say when it is time for the next."
        case .budget: "You have a few bills here now. A budget shows how each month is going."
        case .daysOut: "Inglenook can find somewhere to go, and put the day together."
        case .pastConversations: "What you asked before is kept in one place. You can search it, and carry on from it."
        case .outside: "See what can go on your Home Screen and Lock Screen, and what to say to Siri."
        }
    }

    /// Whether the guide opens, for what has one. A reminder or a present is set on its own page.
    public var opensGuide: Bool {
        switch self {
        case .picked, .checkIn, .dinners, .budget, .daysOut: true
        case .gifts, .workoutReminders, .pastConversations, .outside: false
        }
    }
}

extension FeaturePlace {
    /// What it is for, so that nothing is offered from what somebody left out.
    public var areas: Set<HelpArea> {
        switch self {
        case .toDo: [.remembering, .days]
        case .shopping, .meals, .recipes: [.meals]
        case .house: [.house]
        case .bills, .money: [.money]
        case .tidyUp: []
        case .workouts, .healthPlan, .steps, .books: [.myself]
        case .food: [.meals, .myself]
        case .daysOut: [.daysOut]
        case .crafts: [.children, .daysOut]
        case .stars: [.children, .house]
        case .aims: [.days, .myself]
        case .storyFriends, .collections, .firsts: [.children]
        case .stories: [.children, .remembering]
        case .gifts: [.remembering]
        }
    }
}

// MARK: What would be of use

/// What is known as Home opens, to choose by. Read from what Inglenook holds already, and not kept.
public struct NextThingFacts: Sendable {
    let vault: Vault
    /// The features this device has.
    let places: Set<FeaturePlace>
    let reminders: [FamilyReminder]
    let bills: Int
    /// Nil while money is locked, when nobody can say.
    let hasBudget: Bool?
    /// What the calendar holds for the days ahead. Nil when it isn't read.
    let events: [FamilyEvent]?
    let now: Date
    let calendar: Calendar

    public init(vault: Vault, places: Set<FeaturePlace>, reminders: [FamilyReminder], bills: Int, hasBudget: Bool?, events: [FamilyEvent]?,
                now: Date, calendar: Calendar) {
        self.vault = vault
        self.places = places
        self.reminders = reminders
        self.bills = bills
        self.hasBudget = hasBudget
        self.events = events
        self.now = now
        self.calendar = calendar
    }

    /// Everything that would be of use now, the best first.
    var useful: [NextThing] {
        (vault.homeLayout.picks.map(NextThing.picked) + NextThing.others).filter(isUseful)
    }

    func isUseful(_ thing: NextThing) -> Bool {
        if let place = thing.place, !places.contains(place) { return false }
        // What they picked they asked for, whatever else they left out.
        if case .picked(let place) = thing {
            return vault.homeLayout.picks.contains(place) && !isStarted(place) && !(vault.healthPlan.numbersHidden && Self.hasNumbers.contains(place))
        }
        guard vault.whatIUse.uses(anyOf: thing.place?.areas ?? []) else { return false }
        switch thing {
        case .picked: return false
        case .checkIn: return vault.checkIns.isEmpty && reminders.contains(where: isLeftAgain)
        case .dinners: return !isStarted(.meals) && shopsByHand
        case .gifts: return vault.gifts.people.isEmpty && hasBirthdayNextMonth
        case .workoutReminders: return vault.workouts.isOn && vault.workouts.done.count >= 2 && !vault.workouts.reminders.isOn
        case .budget: return hasBudget == false && bills >= 3
        case .daysOut: return !isStarted(.daysOut) && isFreeThisWeekend
        case .pastConversations: return vault.conversations.listed.reduce(0) { $0 + $1.thread.exchanges.count } >= 5
        case .outside: return vault.nextThings.days(to: now, calendar: calendar) >= 14
        }
    }

    /// Those that show a figure about a body or a meal.
    private static let hasNumbers: Set<FeaturePlace> = [.healthPlan, .food, .steps, .workouts]

    /// Whether there is anything in it. One with nothing to go by counts once it has been opened.
    func isStarted(_ place: FeaturePlace) -> Bool {
        switch place {
        case .toDo: !vault.checkIns.isEmpty || !reminders.isEmpty
        case .shopping: !vault.meals.list.items.isEmpty
        case .meals: !vault.meals.plan.meals.isEmpty
        case .recipes: !vault.meals.recipes.isEmpty
        case .house: !vault.house.running.isEmpty || !vault.house.replacing.isEmpty
        case .bills: bills > 0
        case .money: hasBudget ?? true
        case .workouts: vault.workouts.isOn
        case .healthPlan: vault.healthPlan.isOn
        case .food: vault.meals.tracking != TrackingSettings()
        case .daysOut: vault.policy.allows(.read, on: .daysOut) || !vault.outings.outings.isEmpty
        case .stars: vault.stars.on
        case .aims: !vault.aims.aims.isEmpty
        case .stories: !vault.stories.isEmpty
        case .storyFriends: !vault.storyFriends.friends.isEmpty || !vault.storyFriends.stories.isEmpty
        case .gifts: !vault.gifts.people.isEmpty
        case .collections: !vault.collections.collections.isEmpty
        case .firsts: !vault.firsts.isEmpty
        case .books: !vault.books.books.isEmpty
        case .steps: vault.movement.stepGoal != nil || vault.app.explained.contains(place.rawValue)
        case .tidyUp, .crafts: vault.app.explained.contains(place.rawValue)
        }
    }

    /// One that comes round every day or week, and has come round three times since it was last done.
    private func isLeftAgain(_ reminder: FamilyReminder) -> Bool {
        guard !reminder.isDone, let due = reminder.due else { return false }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: due), to: calendar.startOfDay(for: now)).day ?? 0
        return switch reminder.repeats {
        case .daily: days >= 2
        case .weekly: days >= 14
        default: false
        }
    }

    /// For a week, with no dinner planned.
    private var shopsByHand: Bool {
        guard let week = calendar.date(byAdding: .day, value: -7, to: now) else { return false }
        let mine = vault.meals.list.items.filter { !$0.fromPlan }
        return mine.count >= 3 && mine.contains { $0.addedAt <= week }
    }

    private var hasBirthdayNextMonth: Bool {
        let next = calendar.component(.month, from: now) % 12 + 1
        return vault.profiles.people.contains { $0.stage == .child && $0.birthMonth == next }
    }

    /// From Tuesday to Friday, with nothing at all on Saturday or Sunday. A calendar with nothing in it may not have been
    /// read yet, so that isn't called free.
    private var isFreeThisWeekend: Bool {
        let weekday = calendar.component(.weekday, from: now)
        guard let events, !events.isEmpty, (3...6).contains(weekday),
              let saturday = calendar.date(byAdding: .day, value: 7 - weekday, to: calendar.startOfDay(for: now)),
              let monday = calendar.date(byAdding: .day, value: 2, to: saturday) else { return false }
        return !events.contains { $0.start < monday && $0.end > saturday }
    }
}

// MARK: What was offered

/// What Home has offered, when, and what was said. On this device only, and never why: the reason is worked out each time.
public struct NextThingBook: Codable, Sendable, Equatable {
    public enum Answer: String, Codable, Sendable {
        case yes, no
        /// It was left for a week, or stopped being of use.
        case passed
    }

    struct Offer: Codable, Sendable, Equatable {
        var thing: String
        var on: Date
        var answer: Answer?
    }

    public static let none = NextThingBook()
    /// How long one stays if nobody answers.
    static let stays = 7

    /// The first day with Inglenook, or the day this was cleared. Nothing is offered on it.
    private(set) var startedAt: Date?
    private(set) var offers: [Offer] = []

    public init() {}

    public var isEmpty: Bool { offers.isEmpty }

    /// Whole days since the first one.
    func days(to now: Date, calendar: Calendar) -> Int { startedAt.map { Self.days(from: $0, to: now, calendar: calendar) } ?? 0 }

    private static func days(from: Date, to: Date, calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: from), to: calendar.startOfDay(for: to)).day ?? 0
    }

    /// The one waiting for an answer, if it is still of use.
    public func showing(_ facts: NextThingFacts) -> NextThing? { waiting.flatMap { facts.isUseful($0) ? $0 : nil } }

    private var waiting: NextThing? { offers.last.flatMap { $0.answer == nil ? NextThing(id: $0.thing) : nil } }

    /// Home has just opened. One a day at most in the first week, then one a week, and none a second time.
    public mutating func settle(_ facts: NextThingFacts) {
        let now = facts.now, calendar = facts.calendar
        guard let startedAt else { return startedAt = now }
        if let last = offers.indices.last, offers[last].answer == nil {
            let isOver = Self.days(from: offers[last].on, to: now, calendar: calendar) >= Self.stays
            if !isOver, let waiting {
                // With money locked nobody can say whether there is a budget, so it waits.
                if facts.isUseful(waiting) || waiting.place == .money && facts.hasBudget == nil { return }
            }
            offers[last].answer = .passed
        }
        let sinceStart = Self.days(from: startedAt, to: now, calendar: calendar)
        guard sinceStart >= 1 else { return }
        if let last = offers.last, Self.days(from: last.on, to: now, calendar: calendar) < (sinceStart < 7 ? 1 : 7) { return }
        let offered = Set(offers.compactMap { NextThing(id: $0.thing) })
        let places = Set(offered.compactMap(\.place))
        // The same feature isn't offered again for another reason, except reminders for a plan that is under way.
        guard let next = facts.useful.first(where: { one in
            !offered.contains(one) && (one == .workoutReminders || one.place.map { !places.contains($0) } ?? true)
        }) else { return }
        offers.append(Offer(thing: next.id, on: now))
    }

    public mutating func answer(_ answer: Answer) {
        guard let last = offers.indices.last, offers[last].answer == nil else { return }
        offers[last].answer = answer
    }

    /// Starts again from today, as if nothing had been offered.
    public mutating func clear(now: Date) {
        self = .none
        startedAt = now
    }

    /// For What Inglenook knows, the newest first.
    public var listings: [String] {
        offers.reversed().compactMap { offer in
            guard let thing = NextThing(id: offer.thing) else { return nil }
            return switch offer.answer {
            case .yes: "\(thing.title): you opened it"
            case .no: "\(thing.title): no thanks"
            case .passed: "\(thing.title): not answered"
            case nil: "\(thing.title): on Home now"
            }
        }
    }
}
