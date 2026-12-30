import Foundation

// One month to look into (Michael, 29 Dec 2026: "I want food, tech, subscriptions so I can actually see where money
// is going and then I can drill in and analyse planned vs unplanned"). Kinds of spending, then places, then each
// payment. Plain code on the payments kept.

/// Categories brought together as people think of them. Food is the shop and eating out.
public enum MoneyGroup: String, Sendable, Hashable, CaseIterable, Identifiable {
    case food, home, subscriptions, tech, gettingAbout, shopping, health, children, leisure, cash, other

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .food: "Food"
        case .home: "Home and bills"
        case .subscriptions: "Subscriptions"
        case .tech: "Tech"
        case .gettingAbout: "Getting about"
        case .shopping: "Shopping"
        case .health: "Health"
        case .children: "Children"
        case .leisure: "Days out and holidays"
        case .cash: "Cash and fees"
        case .other: "Not sorted"
        }
    }

    public init?(_ category: MoneyCategory) {
        switch category {
        case .groceries, .eatingOut: self = .food
        case .household: self = .home
        case .subscriptions: self = .subscriptions
        case .technology: self = .tech
        case .transport: self = .gettingAbout
        case .shopping: self = .shopping
        case .health: self = .health
        case .children: self = .children
        case .leisure, .holidays: self = .leisure
        case .cash, .fees: self = .cash
        case .other: self = .other
        case .transfers, .moneyIn: return nil
        }
    }
}

/// Planned is what is in Bills, and what stays within a budget. The rest is unplanned (Michael, 29 Dec 2026).
public struct PlannedSplit: Sendable, Hashable {
    public var planned: Int
    public var unplanned: Int
    public var total: Int { planned + unplanned }

    /// How much of it was planned, from 0 to 1.
    public var share: Double { total > 0 ? Double(planned) / Double(total) : 0 }

    /// "£1,241 planned, £312 not."
    public var text: String {
        if total == 0 { return "Nothing spent." }
        if unplanned == 0 { return "\(MoneyText.pounds(planned)), all planned." }
        if planned == 0 { return "\(MoneyText.pounds(unplanned)), none of it planned." }
        return "\(MoneyText.pounds(planned)) planned, \(MoneyText.pounds(unplanned)) not."
    }

    /// `bills` is what went on bills in the category, `spent` all of it, and `budget` what was set for it.
    static func of(spent: Int, bills: Int, budget: Int?) -> PlannedSplit {
        let spent = max(spent, 0), planned = min(spent, max(bills, budget ?? 0))
        return PlannedSplit(planned: planned, unplanned: spent - planned)
    }
}

public struct SpendingMonth: Sendable {
    public struct Kind: Sendable, Hashable, Identifiable {
        public let category: MoneyCategory
        public let pence: Int
        public let split: PlannedSplit
        /// The same category the month before, when anything is kept for it.
        public let before: Int?
        /// The most first.
        public let places: [PlaceTotal]
        public var id: String { category.rawValue }
    }

    public struct Group: Sendable, Hashable, Identifiable {
        public let group: MoneyGroup
        public let pence: Int
        public let split: PlannedSplit
        public let before: Int?
        public let kinds: [Kind]
        public var id: String { group.rawValue }
    }

    public let month: MoneyMonth
    /// The most first.
    public let groups: [Group]
    public let split: PlannedSplit
    /// Direct Debits and standing orders that aren't in Bills, so they count as unplanned until they are named.
    public let unnamedRegulars: Int
    /// The dearest unplanned places, for a first look.
    public let unplannedPlaces: [PlaceTotal]
    /// The month's payments out and refunds, newest first.
    public let payments: [Payment]
    /// The category of each place, by `PaymentKey.payee`.
    public let categories: [String: MoneyCategory]

    public var spent: Int { groups.reduce(0) { $0 + $1.pence } }

    public init(_ all: [Payment], month: MoneyMonth, bills: [DueItem], kept: MoneyMonths) {
        self.month = month
        let near = all.filter { month.contains($0.day) || month.previous.contains($0.day) }
        let categories = SpendingMonth.categories(for: near, bills: bills, kept: kept)
        self.categories = categories
        func category(_ payment: Payment) -> MoneyCategory { categories[PaymentKey.payee(payment.payee)] ?? PayeeRules.guess(payment) }
        let these = near.filter { month.contains($0.day) && category($0).isSpending }
        let earlier = near.filter { month.previous.contains($0.day) && category($0).isSpending }
        let hasBefore = near.contains { month.previous.contains($0.day) }
        let billed = Set(these.filter { SpendingMonth.isInBills($0, bills: bills) }.map(\.id))
        payments = these.sorted { ($0.day, $1.payee) > ($1.day, $0.payee) }
        unnamedRegulars = these.filter { [.directDebit, .standingOrder].contains($0.kind) && !billed.contains($0.id) }.reduce(0) { $0 - $1.pence }

        let now = Dictionary(grouping: these, by: category), then = Dictionary(grouping: earlier, by: category)
        func sum(_ payments: [Payment]?) -> Int { (payments ?? []).reduce(0) { $0 - $1.pence } }
        let kinds = MoneyCategory.allCases.filter(\.isSpending).compactMap { kind -> Kind? in
            guard let theirs = now[kind] else { return nil }
            let spent = sum(theirs)
            return Kind(category: kind, pence: spent,
                        split: .of(spent: spent, bills: sum(theirs.filter { billed.contains($0.id) }), budget: kept.budget(kind)),
                        before: hasBefore ? sum(then[kind]) : nil, places: StatementWork.places(theirs, categories: categories))
        }
        groups = MoneyGroup.allCases.compactMap { group -> Group? in
            let theirs = kinds.filter { MoneyGroup($0.category) == group }.sorted { $0.pence > $1.pence }
            guard !theirs.isEmpty else { return nil }
            let before = MoneyCategory.allCases.filter { MoneyGroup($0) == group }.reduce(0) { $0 + sum(then[$1]) }
            return Group(group: group, pence: theirs.reduce(0) { $0 + $1.pence }, split: SpendingMonth.add(theirs.map(\.split)),
                         before: hasBefore ? before : nil, kinds: theirs)
        }
        .sorted { $0.pence > $1.pence }
        split = SpendingMonth.add(kinds.map(\.split))
        // Only from categories with nothing planned for them: within a budget no one place is the one that went over.
        let loose = these.filter { !billed.contains($0.id) && kept.budget(category($0)) == nil }
        unplannedPlaces = Array(StatementWork.places(loose, categories: categories).filter { $0.pence > 0 }.prefix(5))
    }

    private static func add(_ splits: [PlannedSplit]) -> PlannedSplit {
        PlannedSplit(planned: splits.reduce(0) { $0 + $1.planned }, unplanned: splits.reduce(0) { $0 + $1.unplanned })
    }

    /// A place's category: the person's own choice, else a subscription they named in Bills. The rest are guessed.
    static func categories(for payments: [Payment], bills: [DueItem], kept: MoneyMonths) -> [String: MoneyCategory] {
        let named = bills.filter { $0.kind == .subscription }.compactMap(\.extras.onStatement)
        return Dictionary(named.map { ($0, MoneyCategory.subscriptions) }) { first, _ in first }.merging(kept.learned(for: payments)) { $1 }
    }

    /// Whether a payment is one of the family's bills, by the words they gave for it or by its name and price.
    static func isInBills(_ payment: Payment, bills: [DueItem]) -> Bool {
        guard payment.pence < 0 else { return false }
        let key = PaymentKey.payee(payment.payee)
        guard !key.isEmpty else { return false }
        // Several bills with the same words, such as two things from Apple, are told apart by the price.
        let sharing = bills.count { $0.extras.onStatement == key }
        let one = RegularPayment(payee: payment.payee, key: key, pence: -payment.pence, period: .monthly, last: payment.day, times: 1,
                                 isByArrangement: false, isByAmount: sharing > 1)
        return bills.contains { RegularPayments.covers($0, one) }
    }

    /// One place's payments in the month, newest first.
    public func payments(to place: PlaceTotal) -> [Payment] { payments.filter { PaymentKey.payee($0.payee) == place.key } }

    /// What went to one place in one month.
    public struct PlaceMonth: Sendable, Hashable, Identifiable {
        public let month: MoneyMonth
        /// Spent, with refunds taken off.
        public let pence: Int
        /// As `PlaceTotal.text` says it.
        public let text: String
        public var id: MoneyMonth { month }
    }

    /// What went to one place in each month kept, newest first, for as long as there are any.
    public static func history(of place: String, in all: [Payment]) -> [PlaceMonth] {
        Dictionary(grouping: all.filter { PaymentKey.payee($0.payee) == place && $0.kind != .transfer }) { MoneyMonth($0.day) }
            .map { month, theirs in
                let pence = theirs.reduce(0) { $0 - $1.pence }
                return PlaceMonth(month: month, pence: pence, text: PlaceTotal.text(pence: pence, times: theirs.count { $0.pence < 0 },
                                                                                    refunded: theirs.reduce(0) { $0 + max($1.pence, 0) }, isFee: theirs.contains { $0.kind == .fee }))
            }
            .sorted { $0.month > $1.month }
    }
}
