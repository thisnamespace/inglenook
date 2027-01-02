import Foundation

// The guides for everyday things (agreed 1 Jan 2027): a few questions answered by tapping, and a list of what the answers
// come to. Each thing on the list can be left out, and some have a day or a time to change, before Use this puts the
// rest in place. Plain code and fixed words: no AI is asked or told anything (rule 12).

public enum EverydayGuide: String, CaseIterable, Sendable, Hashable, Identifiable {
    case meals, checkIns, house, bills, children, daysOut, mornings

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .meals: "Dinners this week"
        case .checkIns: "Check-ins"
        case .house: "The house"
        case .bills: "Bills and budgets"
        case .children: "Chores for children"
        case .daysOut: "Days out"
        case .mornings: "Mornings and evenings"
        }
    }

    /// Where it all went, once it is used.
    public var endWords: String {
        switch self {
        case .meals: "Your dinners are in Everyday, Meals. From there, one tap puts what they need on the shopping list."
        case .checkIns: "They are in Everyday, To do. Change any of them there."
        case .house: "It is all in Everyday, The house. Home says when something is due."
        case .bills: "They are in Everyday, Bills. Home says when one is coming up. Add what each costs when you know it."
        case .children: "The chores are in Everyday, To do, under each child's name. In Family, Chore stars, you can add something to save up for."
        case .daysOut: "Days out uses these from now on. Change any of them as you plan one."
        case .mornings: "Change any of it in Settings, Notifications."
        }
    }
}

/// What a guide puts in place for one line of its list.
public enum GuideAct: Sendable, Hashable {
    /// A dinner from `StarterDinners`, on a day as `MealDay` keeps them, for these people.
    case dinner(StarterDinner, day: String, eaters: [UUID])
    case favourite(StarterDinner)
    case checkIn(CheckIn)
    case support(Set<ExtraSupportFeature>)
    /// Something to replace or look at, next due on the line's day.
    case replace(HouseEvery)
    case bins(BinDays)
    /// Next due on the line's day.
    case bill(DueExtras, repeats: ReminderRepeat)
    case budget(MoneyCategory, pence: Int)
    case collectStars(String)
    case chore(person: String, repeats: ReminderRepeat, stars: Int)
    case travelBy(TravelMode)
    case travel(TravelLimit)
    case spend(Budget, keepUnderPence: Int?)
    /// Home by the line's time. With none, it doesn't matter.
    case homeForTea
    /// At the line's time.
    case morning(BriefingLevel)
    case quiet
    case tomorrow
    case nudge(NudgeKind)
}

/// One line of what the answers come to.
public struct GuideItem: Sendable, Hashable, Identifiable {
    public let id: String
    /// The heading it is under.
    public let group: String
    public let title: String
    public let value: String
    public let why: String
    public var isOn: Bool
    /// The day it is next due, to change. Nil where it has none, or nobody has said yet (`needsDay`).
    public var day: Date?
    public let needsDay: Bool
    /// Minutes after midnight, to change. Nil where it has none.
    public var time: Int?
    public let act: GuideAct

    init(_ id: String, in group: String, _ title: String, value: String = "", why: String = "", day: Date? = nil, needsDay: Bool = false,
         time: Int? = nil, _ act: GuideAct) {
        self.id = id
        self.group = group
        self.title = title
        self.value = value
        self.why = why
        isOn = true
        self.day = day
        self.needsDay = needsDay
        self.time = time
        self.act = act
    }

    /// What it comes to and why, on one line under its title.
    public var line: String {
        guard !value.isEmpty, !why.isEmpty else { return value + why }
        return value + (value.hasSuffix(".") ? " " : ". ") + why
    }

    /// Ticked, and still waiting to be told when.
    public var isMissingDay: Bool { isOn && needsDay && day == nil }
}

/// What a guide may look at on this device, so that it asks for nothing Inglenook already knows.
public struct GuideWorld: Sendable {
    public var vault: Vault
    /// Nil while money is locked. Nothing about a budget is then asked or shown.
    public var months: MoneyMonths?
    /// The titles of bills and chores there already, so none is added twice.
    public var titles: [String]
    public var now: Date
    public var calendar: Calendar

    public init(vault: Vault, months: MoneyMonths?, titles: [String], now: Date, calendar: Calendar) {
        self.vault = vault
        self.months = months
        self.titles = titles
        self.now = now
        self.calendar = calendar
    }

    var today: Date { calendar.startOfDay(for: now) }
    func day(after days: Int) -> Date { calendar.date(byAdding: .day, value: days, to: today) ?? today }
    var people: [FamilyProfile] { vault.profiles.people.filter { !ProfileBook.isUntouchedPlaceholder($0) } }
    var children: [FamilyProfile] { people.filter { $0.stage == .child } }

    func has(_ title: String, for person: String? = nil) -> Bool {
        let key = Self.key(title, for: person)
        return titles.contains { MealText.folded($0) == key }
    }

    /// How a title is given in `titles`: a child's chore carries whose it is, since two may have the same one.
    public static func key(_ title: String, for person: String? = nil) -> String { MealText.folded(person.map { "\($0): \(title)" } ?? title) }
}

extension EverydayGuide {
    public func questions(_ answers: GuideAnswers, in world: GuideWorld) -> [GuideQuestion] {
        switch self {
        case .meals: DinnerGuide.questions(answers, in: world)
        case .checkIns: CheckInGuide.questions(answers, in: world)
        case .house: HouseGuide.questions(answers, in: world)
        case .bills: BillGuide.questions(answers, in: world)
        case .children: ChoreGuide.questions(answers, in: world)
        case .daysOut: DayOutGuide.questions
        case .mornings: MorningGuide.questions(answers, in: world)
        }
    }

    /// What there is already, when the guide is opened.
    public func start(in world: GuideWorld) -> GuideAnswers {
        switch self {
        case .daysOut: DayOutGuide.start(in: world)
        case .mornings: MorningGuide.start(in: world)
        case .meals, .checkIns, .house, .bills, .children: GuideAnswers()
        }
    }

    public func items(_ answers: GuideAnswers, in world: GuideWorld) -> [GuideItem] {
        switch self {
        case .meals: DinnerGuide.items(answers, in: world)
        case .checkIns: CheckInGuide.items(answers, in: world)
        case .house: HouseGuide.items(answers, in: world)
        case .bills: BillGuide.items(answers, in: world)
        case .children: ChoreGuide.items(answers, in: world)
        case .daysOut: DayOutGuide.items(answers)
        case .mornings: MorningGuide.items(answers, in: world)
        }
    }

    /// Whether anything ticked is kept in Apple's Reminders, which Inglenook then has to be let write to.
    public static func needsReminders(_ items: [GuideItem]) -> Bool {
        items.contains { item in
            guard item.isOn else { return false }
            switch item.act {
            case .bins, .bill, .chore: return true
            default: return false
            }
        }
    }

    /// Said on the last page, above the list.
    public func note(_ items: [GuideItem], in world: GuideWorld) -> String? {
        switch self {
        case .meals: items.isEmpty ? "Every night you picked has a dinner already, or none of these suits everyone." : MealCheck.caution
        case .checkIns where items.contains(where: { if case .checkIn(let one) = $0.act { one.isMedication } else { false } }):
            "Inglenook only asks and keeps the answer. It never says what to take."
        case .bills where !items.isEmpty: "Inglenook reminds you. It never pays anything."
        case .children where world.children.isEmpty: "Add your children in People first, with when they were born. Then come back here."
        case .children where !items.isEmpty: "Each child's chores go in a list of their own in Apple's Reminders."
        default: items.isEmpty ? "There is nothing to add. Go back and pick something, or close this." : nil
        }
    }
}

extension Vault {
    /// Puts in place the part of a guide that is only Inglenook's own: dinners, favourites, things to replace, how you
    /// like a day out, and who collects stars. The rest goes through the app, which has Reminders and notifications to
    /// ask. Returns what it took care of.
    public mutating func use(_ items: [GuideItem], now: Date, calendar: Calendar) -> Set<GuideItem.ID> {
        var done = Set<GuideItem.ID>()
        for item in items where item.isOn {
            switch item.act {
            case .dinner(let dinner, let day, let eaters):
                // Planned by someone else meanwhile, it is theirs.
                guard meals.plan.meal(on: day, at: .dinner) == nil, let recipe = meals.keep(dinner, now: now) else { continue }
                meals.plan.add(Dish(recipeID: recipe.id, title: recipe.title, eaters: eaters), on: day, at: .dinner)
            case .favourite(let dinner):
                guard let recipe = meals.keep(dinner, now: now) else { continue }
                meals.addFavourite(recipe.title, recipe: recipe.id, at: now)
            case .replace(let every):
                let by = item.day.map { MealDay.stamp($0, calendar: calendar) }
                guard (try? house.keep(name: item.title, every: every, by: by, lastDone: nil, now: now, calendar: calendar)) != nil else { continue }
            case .collectStars(let person):
                var book = stars
                book.on = true
                if !book.people.contains(person) { book.people.append(person) }
                setStars(book, at: now)
            case .travelBy(let mode): outings.wishes.mode = mode
            case .travel(let limit): profiles.travel = limit
            case .spend(let budget, let under):
                profiles.budget = budget
                outings.wishes.keepUnderPence = under
            case .homeForTea: outings.wishes.teaAt = item.time
            case .checkIn, .support, .bins, .bill, .budget, .chore, .morning, .quiet, .tomorrow, .nudge: continue
            }
            done.insert(item.id)
        }
        return done
    }
}
