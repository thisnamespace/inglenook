import Foundation

// Where the money goes and where some might be saved (Michael, 29 Dec 2026). Sums and comparisons in plain
// code, from Bills, the monthly totals and the statements open now. It says what is so, and never what to do
// about it: Inglenook gives no financial advice and cancels nothing. No brain is given any of it.

/// What the person says about a subscription. Only their own answer calls one a waste.
public enum SubscriptionUse: String, Codable, Sendable, CaseIterable, Identifiable {
    case using, unsure, unused

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .using: "Using it"
        case .unsure: "Not sure"
        case .unused: "Not using it"
        }
    }
}

public struct SavingIdea: Sendable, Hashable, Identifiable {
    public enum Kind: String, Sendable { case unused, overlap, rise, fees, often, more }
    public let kind: Kind
    public let text: String
    /// Over a year, only where the person has said it is money they needn't spend.
    public let yearlyPence: Int?
    public var id: String { kind.rawValue + text }

    init(_ kind: Kind, _ text: String, yearlyPence: Int? = nil) {
        self.kind = kind
        self.text = text
        self.yearlyPence = yearlyPence
    }
}

public enum Savings {
    /// Two whole months before it are the fewest that say what is usual.
    static let usualNeeds = 2
    static let usualTakes = 6
    /// A category has to be this much over to be worth a line.
    static let worthSaying = 2_000

    // MARK: From Bills

    /// Subscriptions said to be unused, then two that do the same job, then prices that went up.
    public static func fromBills(_ items: [DueItem]) -> [SavingIdea] {
        let paid = items.filter { [.bill, .subscription, .insurance].contains($0.kind) }
        let unused = paid.filter { $0.extras.use == .unused }.compactMap { item in
            item.extras.price.map { SavingIdea(.unused, "You're not using \(item.title), and it costs \(Price.pounds($0.yearlyPence)) a year.", yearlyPence: $0.yearlyPence) }
        }
        // One already said to be unused is dealt with, so it isn't also half of a pair.
        let overlaps = SubscriptionReview.findings(paid.filter { $0.extras.use != .unused }).map { SavingIdea(.overlap, $0.text) }
        let rises = paid.compactMap { item -> SavingIdea? in
            guard item.extras.use != .unused, let now = item.extras.price?.yearlyPence, let was = item.extras.was?.yearlyPence, now > was else { return nil }
            return SavingIdea(.rise, "\(item.title) costs \(Price.pounds(now - was)) a year more than it did.")
        }
        return unused.sorted { ($0.yearlyPence ?? 0, $1.text) > ($1.yearlyPence ?? 0, $0.text) } + overlaps + rises
    }

    /// "What you're not using comes to £131.88 a year." Nil with nothing marked.
    public static func headline(_ ideas: [SavingIdea]) -> String? {
        let total = ideas.compactMap(\.yearlyPence).reduce(0, +)
        return total > 0 ? "What you're not using comes to \(Price.pounds(total)) a year." : nil
    }

    // MARK: From the monthly totals

    /// The newest month that is over with every account in, and how the whole months before it compare.
    public static func fromMonths(_ kept: MoneyMonths, today: StatementDay) -> [SavingIdea] {
        let pages = wholeMonths(kept, today: today)
        guard let newest = pages.first else { return [] }
        let names = Set(newest.accounts.map { $0.name.lowercased() })
        let before = pages.dropFirst().filter { Set($0.accounts.map { $0.name.lowercased() }) == names }.prefix(usualTakes)
        var ideas: [SavingIdea] = []
        if before.count >= usualNeeds {
            func pence(_ page: MoneyMonthPage, _ category: MoneyCategory) -> Int { page.rows.first { $0.category == category }?.pence ?? 0 }
            let over = MoneyCategory.allCases.filter { $0.isSpending && $0 != .fees }.compactMap { category -> (Int, SavingIdea)? in
                let usual = before.reduce(0) { $0 + pence($1, category) } / before.count, now = pence(newest, category)
                guard now - usual >= worthSaying, now * 5 >= usual * 6 else { return nil }
                return (now - usual, SavingIdea(.more, "\(category.label): \(MoneyText.pounds(now)) in \(newest.month.label), \(MoneyText.pounds(now - usual)) more than your usual \(MoneyText.pounds(usual))."))
            }
            ideas += over.sorted { $0.0 > $1.0 }.map(\.1)
        }
        let months = kept.months.prefix(12)
        let fees = months.reduce(0) { total, month in total + kept.parts(in: month).reduce(0) { $0 + $1.pence(.fees) } }
        if fees >= 100 {
            ideas.append(SavingIdea(.fees, "Fees and interest came to \(MoneyText.pounds(fees)) in the \(months.count == 1 ? "month" : "\(months.count) months") you have in."))
        }
        return ideas
    }

    /// The months that are over with nothing missing, newest first.
    static func wholeMonths(_ kept: MoneyMonths, today: StatementDay) -> [MoneyMonthPage] {
        kept.months.map { MoneyMonthPage(kept, month: $0, today: today) }.filter { !$0.isEmpty && !$0.isSoFar }
    }

    /// "On average £1,971.53 goes out a month and £2,850.00 comes in." From whole months only, two or more.
    public static func average(_ kept: MoneyMonths, today: StatementDay) -> String? {
        let pages = wholeMonths(kept, today: today).prefix(12)
        guard pages.count >= 2 else { return nil }
        let out = pages.reduce(0) { $0 + $1.spent } / pages.count, came = pages.reduce(0) { $0 + $1.moneyIn } / pages.count
        return "Over \(pages.count) whole months, about \(MoneyText.pounds(out)) a month goes out"
            + (came > 0 ? " and \(MoneyText.pounds(came)) comes in." : ".")
    }

    /// Each month's spending for a row of bars, oldest first, the last two years.
    public static func bars(_ kept: MoneyMonths, today: StatementDay) -> [MoneyMonthPage] {
        kept.months.prefix(24).reversed().map { MoneyMonthPage(kept, month: $0, today: today) }
    }

    // MARK: From the statements open now

    static let oftenAtLeast = 5
    static let oftenIsSmall = 1_500

    /// Small amounts to the same place, many times in a month, which no single line shows. The dearest first.
    public static func smallAndOften(_ payments: [Payment], in month: MoneyMonth) -> [SavingIdea] {
        let small = payments.filter { month.contains($0.day) && $0.pence < 0 && -$0.pence <= oftenIsSmall && [.card, .other].contains($0.kind) }
        return Dictionary(grouping: small) { PaymentKey.payee($0.payee) }.filter { !$0.key.isEmpty && $0.value.count >= oftenAtLeast }
            .map { _, theirs in (theirs.reduce(0) { $0 - $1.pence }, theirs) }
            .sorted { ($0.0, $1.1[0].payee) > ($1.0, $0.1[0].payee) }
            .map { total, theirs in SavingIdea(.often, "\(theirs[0].place): \(theirs.count) times in \(month.label), \(MoneyText.pounds(total)) in all.") }
    }
}
