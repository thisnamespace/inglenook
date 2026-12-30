import Foundation

/// One of the family's own features, as Today's "Around the house" lists them (design pass,
/// 26 Dec 2026). They used to be found only under Settings.
public enum HouseFeature: String, CaseIterable, Sendable, Hashable, Identifiable {
    case meals, shopping, bills, money, chores, daysOut, collections, gifts

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .meals: "Meals"
        case .shopping: "Shopping list"
        case .bills: "Bills and renewals"
        case .money: "Money"
        case .chores: "Chores and stars"
        case .daysOut: "Days out"
        case .collections: "Collections"
        case .gifts: "Gift ideas"
        }
    }

    /// What it is for, on one line, under More.
    public var line: String {
        switch self {
        case .meals: "Plan the week's dinners, and see tonight's here."
        case .shopping: "One list for what the meals need and what anyone adds."
        case .bills: "What is due and when, with a nudge before it renews."
        case .money: "What goes out each month, your budgets, and where you could save."
        case .chores: "Stars for ticked chores, traded for rewards you choose."
        case .daysOut: "Ideas that suit who is going, with the drive there and back."
        case .collections: "What someone has, wants and still needs."
        case .gifts: "Ideas for each person, seen only by you."
        }
    }
}

/// Which features Today shows under "Around the house", and the value beside each. Plain code on
/// what Inglenook already holds. A row shows once its feature is on or has something in it, so a
/// new family sees one row, More, and not eight empty ones. More always ends the list.
///
/// Gift ideas never carry a value: no count, no name and no title on Today. Nor does Money. A bill's
/// value is its name and when, never its amount.
public struct AroundTheHouse: Equatable, Sendable {
    /// What each feature holds, read from the vault and the live sources.
    public struct State: Equatable, Sendable {
        /// Any meal planned, on any day.
        public var mealsPlanned: Bool
        public var recipes: Int
        /// Tonight's dinner, its first dish.
        public var tonight: String?
        /// Lines on the shopping list, bought or not.
        public var shoppingItems: Int
        /// Lines not yet bought.
        public var shoppingToBuy: Int
        /// Lists from elsewhere joined to the shopping list.
        public var outsideLists: Int
        /// Open bills and renewals.
        public var bills: Int
        /// The next one's name, and when it is due. Never its amount.
        public var nextBill: NextBill?
        public var starsOn: Bool
        public var daysOutOn: Bool
        public var outings: Int
        public var collections: Int
        /// Whether any gift idea or gift person is kept. Only ever decides whether the row shows.
        public var hasGiftIdeas: Bool
        /// Whether any month's totals or a budget is kept, or may be behind the money lock. No figure, ever.
        public var hasMoney: Bool

        public init(mealsPlanned: Bool = false, recipes: Int = 0, tonight: String? = nil, shoppingItems: Int = 0,
                    shoppingToBuy: Int = 0, outsideLists: Int = 0, bills: Int = 0, nextBill: NextBill? = nil,
                    starsOn: Bool = false, daysOutOn: Bool = false, outings: Int = 0, collections: Int = 0,
                    hasGiftIdeas: Bool = false, hasMoney: Bool = false) {
            self.mealsPlanned = mealsPlanned
            self.recipes = recipes
            self.tonight = tonight
            self.shoppingItems = shoppingItems
            self.shoppingToBuy = shoppingToBuy
            self.outsideLists = outsideLists
            self.bills = bills
            self.nextBill = nextBill
            self.starsOn = starsOn
            self.daysOutOn = daysOutOn
            self.outings = outings
            self.collections = collections
            self.hasGiftIdeas = hasGiftIdeas
            self.hasMoney = hasMoney
        }
    }

    /// A bill's name and when it is due. No amount.
    public struct NextBill: Equatable, Sendable {
        public var title: String
        public var due: Date

        public init(title: String, due: Date) {
            self.title = title
            self.due = due
        }
    }

    public struct Row: Equatable, Sendable, Identifiable {
        public let feature: HouseFeature
        public let value: String?
        public var id: HouseFeature { feature }
    }

    /// The features shown, in the order of `HouseFeature`.
    public let rows: [Row]
    /// What More opens: the features not shown, or all of them once every one is.
    public let more: [HouseFeature]

    public init(_ state: State, now: Date, calendar: Calendar) {
        let shown = HouseFeature.allCases.filter { AroundTheHouse.shows($0, in: state) }
        rows = shown.map { Row(feature: $0, value: AroundTheHouse.value(of: $0, in: state, now: now, calendar: calendar)) }
        let rest = HouseFeature.allCases.filter { !shown.contains($0) }
        more = rest.isEmpty ? HouseFeature.allCases : rest
    }

    /// Whether a feature is on, or has something in it.
    public static func shows(_ feature: HouseFeature, in state: State) -> Bool {
        switch feature {
        case .meals: state.mealsPlanned || state.recipes > 0
        case .shopping: state.shoppingItems > 0 || state.outsideLists > 0
        case .bills: state.bills > 0
        case .money: state.hasMoney
        case .chores: state.starsOn
        case .daysOut: state.daysOutOn || state.outings > 0
        case .collections: state.collections > 0
        case .gifts: state.hasGiftIdeas
        }
    }

    /// The value beside a row. Gift ideas and money have none, ever.
    static func value(of feature: HouseFeature, in state: State, now: Date, calendar: Calendar) -> String? {
        switch feature {
        case .meals: state.tonight
        case .shopping: state.shoppingItems == 0 ? nil : state.shoppingToBuy == 0 ? "All bought" : "\(state.shoppingToBuy) to buy"
        case .bills: state.nextBill.map { "\($0.title), \(soon($0.due, now: now, calendar: calendar))" }
        case .money: nil
        case .chores: nil
        case .daysOut: nil
        case .collections: "\(state.collections)"
        case .gifts: nil
        }
    }

    /// "today", "tomorrow", "2 days" or "overdue": short, for the value beside a row.
    public static func soon(_ due: Date, now: Date, calendar: Calendar) -> String {
        let days = DueRules.daysBetween(now, due, calendar)
        switch days {
        case ..<0: return "overdue"
        case 0: return "today"
        case 1: return "tomorrow"
        default: return "\(days) days"
        }
    }
}
