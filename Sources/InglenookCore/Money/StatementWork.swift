import Foundation

// Everything the statement screen shows, worked out in one go so it can be done off the main thread: years of
// statements are thousands of lines. In memory only, and dropped with the screen.

/// What went to one place.
public struct PlaceTotal: Sendable, Hashable, Identifiable {
    /// Its plain words (`PaymentKey.payee`).
    public let key: String
    /// As the newest statement writes it.
    public let payee: String
    /// Spent, with refunds taken off.
    public let pence: Int
    public let times: Int
    public let category: MoneyCategory
    /// What came back, already off `pence`.
    var refunded = 0
    /// The company's own name, for a well-known place (`KnownPlaces`) with no other of that name in the list.
    var knownAs: String?
    public var id: String { key }

    /// "Tesco" for "TESCO STORES 3021", and what the statement says for the rest (`PlaceName`).
    public var name: String { knownAs ?? PlaceName.shown(payee) }

    /// "£42.60, 7 times", "£14.25, once, after £4.50 refunded" or "£4.50 refunded".
    public var text: String { Self.text(pence: pence, times: times, refunded: refunded, isFee: category == .fees) }

    /// `isFee` for interest paid in, which nobody would call a refund.
    static func text(pence: Int, times: Int, refunded: Int, isFee: Bool) -> String {
        let back = "\(MoneyText.pounds(refunded)) \(isFee ? "paid in" : "refunded")"
        guard times > 0 else { return back }
        return MoneyText.net(pence) + (times == 1 ? ", once" : times == 2 ? ", twice" : ", \(times) times") + (refunded > 0 ? ", after \(back)" : "")
    }
}

public struct StatementWork: Sendable {
    /// Each payment once, with moves between the family's own accounts marked.
    public let payments: [Payment]
    /// Oldest first.
    public let months: [MoneyMonth]
    /// The person's own categories, by `PaymentKey.payee`: what Inglenook remembers, then this sitting's.
    public let categories: [String: MoneyCategory]
    /// The month on screen.
    public let month: MonthBreakdown?
    public let often: [SavingIdea]
    /// Where the month's money went, the most first.
    public let places: [PlaceTotal]
    /// Places in Other the person hasn't sorted, in every month read, the most first.
    public let unsorted: [PlaceTotal]
    public let regular: [RegularPayment]

    public static let empty = StatementWork(statements: [], accounts: [], kept: .empty, corrections: [:], bills: [], month: nil, today: nil)

    public init(statements: [Statement], accounts: [String], kept: MoneyMonths, corrections: [String: MoneyCategory], bills: [DueItem],
                month chosen: MoneyMonth?, today: StatementDay?, calendar: Calendar = .current) {
        let payments = PaymentDedupe.merge(statements.map { MoneyMonths.markingOwn($0, accounts: kept.accounts + accounts) }.flatMap(Payment.from))
        let months = MonthBreakdown.months(in: payments)
        let categories = SpendingMonth.categories(for: payments, bills: bills, kept: kept).merging(corrections) { $1 }
        self.payments = payments
        self.months = months
        self.categories = categories
        regular = RegularPayments.unnamed(in: payments, bills: bills, calendar: calendar, isSettled: kept.isSettled)
        unsorted = Self.places(payments, categories: categories).filter { $0.category == .other && categories[$0.key] == nil && $0.pence > 0 }
        guard let shown = chosen.flatMap({ months.contains($0) ? $0 : nil }) ?? months.last else {
            month = nil
            often = []
            places = []
            return
        }
        // Only the months either side are needed to know a rise or a payment taken twice.
        let near = payments.filter { [shown.previous, shown, shown.next].contains(MoneyMonth($0.day)) }
        month = MonthBreakdown.build(near, month: shown, bills: bills, today: today, corrections: categories, calendar: calendar)
        often = Savings.smallAndOften(near, in: shown)
        places = Self.places(near.filter { shown.contains($0.day) }, categories: categories)
    }

    /// Each place money was spent at, the most first.
    static func places(_ payments: [Payment], categories: [String: MoneyCategory]) -> [PlaceTotal] {
        let all = Dictionary(grouping: payments) { PaymentKey.payee($0.payee) }.compactMap { key, theirs -> PlaceTotal? in
            // Named as a payment out is, where there is one: a refund's line has words of its own.
            guard !key.isEmpty, let newest = theirs.filter({ $0.pence < 0 }).max(by: { $0.day < $1.day }) ?? theirs.max(by: { $0.day < $1.day }) else { return nil }
            // A refund and what it was for are one place, so the category is a purchase's where there is one.
            let category = categories[key] ?? PayeeRules.guess(theirs.last { $0.pence < 0 } ?? newest)
            guard category.isSpending else { return nil }
            return PlaceTotal(key: key, payee: newest.payee, pence: theirs.reduce(0) { $0 - $1.pence }, times: theirs.count { $0.pence < 0 }, category: category,
                              refunded: theirs.reduce(0) { $0 + max($1.pence, 0) })
        }
        .sorted { ($0.pence, $1.key) > ($1.pence, $0.key) }
        // Two of one name would look the same, so each keeps the statement's words to be told apart by.
        let known = all.map { KnownPlaces.find($0.payee)?.name }
        let count = Dictionary(grouping: known.compactMap { $0 }) { $0 }.mapValues(\.count)
        return zip(all, known).map { place, name -> PlaceTotal in
            guard let name, count[name] == 1 else { return place }
            var named = place
            named.knownAs = name
            return named
        }
    }
}

public enum StatementAccounts {
    /// Which statements are one account's, so a year of them is named once. By their columns, their days and,
    /// where they give one, a balance that carries on: two accounts at one bank look alike, so statements that
    /// share days are never put together. Each group is places in `statements`, oldest first.
    public static func grouped(_ statements: [Statement]) -> [[Int]] {
        var groups: [[Int]] = []
        let order = statements.indices.filter { statements[$0].first != nil }.sorted { (statements[$0].first!, $0) < (statements[$1].first!, $1) }
        let paid = statements.map(payees)
        // The places a group's statements were paid at.
        func places(_ group: [Int]) -> Set<String> { group.reduce(into: Set<String>()) { $0.formUnion(paid[$1]) } }
        for index in order {
            let statement = statements[index]
            let fitting = groups.indices.filter { group in
                let last = statements[groups[group][groups[group].count - 1]], before = places(groups[group])
                let sharing = paid[index].intersection(before).count
                // Two that each paid several places and none the same are two accounts, though they look alike.
                if sharing == 0, paid[index].count > samePlaces, before.count > samePlaces { return false }
                return follows(statement, last, sharing: sharing)
            }
            // One whose balance carries on is surer than one that only looks alike.
            let carriesOn = fitting.first { statement.opening != nil && statements[groups[$0][groups[$0].count - 1]].closing == statement.opening }
            // Two cards of the same kind look alike and share days. The one paid at the same places, such as the
            // same subscriptions, is the same card (the test household's Puffin and Sparrow cards, 30 Dec 2026).
            let shared = fitting.map { ($0, paid[index].intersection(places(groups[$0])).count) }.sorted { $0.1 > $1.1 }
            let byPlaces = shared.count > 1 && shared[0].1 >= Self.samePlaces && shared[0].1 > shared[1].1 ? shared[0].0 : nil
            let best = carriesOn ?? (fitting.count == 1 ? fitting[0] : byPlaces)
            if let best { groups[best].append(index) } else { groups.append([index]) }
        }
        return groups.sorted { ($0.min() ?? 0) < ($1.min() ?? 0) }
    }

    /// How many places two statements must share to be thought one account's: enough that a café both
    /// cards were used at doesn't join them.
    static let samePlaces = 2

    private static func payees(_ statement: Statement) -> Set<String> {
        Set(statement.lines.filter(\.isMoneyOut).map { PaymentKey.payee($0.description) }.filter { !$0.isEmpty })
    }

    /// `sharing` is how many places the next statement shares with the account so far. A card's statements
    /// may come as a spreadsheet one month and a PDF the next, so a different layout still follows when the
    /// same places, three or more, are paid on both.
    private static func follows(_ next: Statement, _ last: Statement, sharing: Int = 0) -> Bool {
        guard next.isCard == last.isCard, next.layout == last.layout || sharing >= samePlaces + 1,
              let from = next.first, let to = last.last, from >= to else { return false }
        // Balances that should meet and don't are two accounts.
        guard let closing = last.closing, let opening = next.opening else { return true }
        return closing == opening || to.days(to: from) > 10
    }
}

extension MoneyMonths {
    /// What keeping several statements of one account did.
    public struct KeptMany: Sendable, Equatable {
        public let account: String
        public let months: Int
        /// Statements with nothing new in them.
        public let skipped: Int
        public let text: String
        /// The days kept from each statement, by its place in the list.
        let covered: [Int: [ClosedRange<StatementDay>]]
    }

    /// Keeps each statement in turn. One that is already in is passed over; anything else stops it all, and
    /// nothing is kept.
    @discardableResult
    public mutating func keepAll(_ statements: [Statement], as account: String, beside others: [String] = [],
                                 corrections: [String: MoneyCategory] = [:]) throws -> KeptMany {
        if statements.count == 1 {
            let done = try keep(statements[0], as: account, beside: others, corrections: corrections)
            return KeptMany(account: done.account, months: done.months.count, skipped: 0, text: done.text, covered: [0: done.covered])
        }
        var next = self, months = Set<MoneyMonth>(), skipped = 0, name = account, joins = false
        var refusal: Error?
        var covered: [Int: [ClosedRange<StatementDay>]] = [:]
        for (index, statement) in statements.enumerated() {
            do {
                let done = try next.keep(statement, as: account, beside: others, corrections: corrections)
                months.formUnion(done.months)
                covered[index] = done.covered
                name = done.account
                joins = joins || done.joinsOthers
            } catch let problem as Problem {
                switch problem {
                case .nothingNew, .alreadyIn: skipped += 1
                case .noName, .longName, .numberInName: throw problem
                }
                refusal = problem
            }
        }
        guard let first = months.min(), let last = months.max() else { throw refusal ?? Problem.nothingNew(account) }
        self = next
        var text = "Kept \(months.count) \(months.count == 1 ? "month" : "months") for \(name), \(first.label) to \(last.label)."
        if skipped > 0 { text += " \(skipped) \(skipped == 1 ? "statement was" : "statements were") in already." }
        if joins { text += " If you pay money into it from an account kept earlier, share that account's statements again so the payments aren't counted as spending." }
        return KeptMany(account: name, months: months.count, skipped: skipped, text: text, covered: covered)
    }
}
