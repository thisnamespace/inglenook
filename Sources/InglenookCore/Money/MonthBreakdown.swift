import Foundation

/// A calendar month, for adding up.
public struct MoneyMonth: Sendable, Hashable, Comparable, Identifiable {
    public let year: Int
    public let month: Int

    public init(year: Int, month: Int) {
        self.year = year
        self.month = min(max(month, 1), 12)
    }

    public init(_ day: StatementDay) { self.init(year: day.year, month: day.month) }

    public var id: String { "\(year)-\(month)" }
    public var first: StatementDay { StatementDay(year: year, month: month, day: 1)! }
    public var last: StatementDay { StatementDay(year: year, month: month, day: StatementDay.days(in: month, year: year))! }
    public var days: Int { StatementDay.days(in: month, year: year) }
    public var previous: MoneyMonth { MoneyMonth(first.adding(months: -1)) }
    public var next: MoneyMonth { MoneyMonth(first.adding(months: 1)) }

    /// "December 2026".
    public var label: String { Dates.months[month - 1].capitalized + " \(year)" }

    public static func < (lhs: MoneyMonth, rhs: MoneyMonth) -> Bool { (lhs.year, lhs.month) < (rhs.year, rhs.month) }

    public func contains(_ day: StatementDay) -> Bool { day.year == year && day.month == month }
}

/// What one month of the statements read in this sitting comes to. Plain code on payments held in
/// memory: nothing here is kept, and no brain sees an amount. "Against last month" only uses a month
/// read in the same sitting, since nothing from an earlier one is kept.
public struct MonthBreakdown: Sendable, Hashable {
    public struct CategoryTotal: Sendable, Hashable, Identifiable {
        public let category: MoneyCategory
        /// Spent, above zero, refunds taken off.
        public let pence: Int
        public let count: Int
        /// The same category the month before, when that month was read too.
        public let before: Int?
        public var id: String { category.rawValue }

        /// "Food shopping: £312.40, 14 payments, £20.10 more than November 2026".
        public func text(previous: MoneyMonth) -> String {
            // Only refunds: "0 payments" says nothing.
            var text = "\(category.label): \(MoneyText.net(pence))" + (count == 0 ? "" : ", \(count) \(count == 1 ? "payment" : "payments")")
            if let before {
                let change = pence - before
                text += change == 0 ? ", the same as \(previous.label)"
                    : ", \(Bills.money(abs(change))) \(change > 0 ? "more" : "less") than \(previous.label)"
            }
            return text
        }
    }

    /// A regular payment that went up since an earlier one in the sitting.
    public struct Rise: Sendable, Hashable, Identifiable {
        public let payee: String
        public let before: Int
        public let after: Int
        public let day: StatementDay
        public var id: String { payee + "\(day)" }
        public var text: String { "\(PlaceName.shown(payee)) went up from \(Bills.money(before)) to \(Bills.money(after))." }
    }

    /// The same amount to the same payee twice within a few days: perhaps taken twice.
    public struct Twice: Sendable, Hashable, Identifiable {
        public let payee: String
        public let pence: Int
        public let first: StatementDay
        public let second: StatementDay
        public var id: String { payee + "\(first)\(second)" }
        public var text: String {
            "\(PlaceName.shown(payee)) took \(Bills.money(pence)) twice, \(MonthBreakdown.dayText(first)) and \(MonthBreakdown.dayText(second)). Worth checking it wasn't taken twice by mistake."
        }
    }

    /// How far through the month and what it has come to, when the month isn't over.
    public struct SoFar: Sendable, Hashable {
        public let days: Int
        public let of: Int
        public let pence: Int
        public var text: String { "\(Bills.money(pence)) so far, \(days) of \(of) days in." }
    }

    public let month: MoneyMonth
    public let categories: [CategoryTotal]
    public let spent: Int
    public let moneyIn: Int
    /// The month before's spending, when it was read in the sitting.
    public let spentBefore: Int?
    public let rises: [Rise]
    public let doubles: [Twice]
    /// How the month's statements compare with Bills.
    public let bills: PaymentReconciliation
    /// Payments that look like subscriptions and aren't in Bills.
    public let unlistedSubscriptions: [Payment]
    public let soFar: SoFar?

    /// "£512.30 spent, £2,500 came in."
    public var headline: String {
        (spent < 0 ? "\(MoneyText.pounds(spent)) more came back than was spent" : "\(MoneyText.pounds(spent)) spent")
            + (moneyIn == 0 ? "." : ", \(MoneyText.pounds(moneyIn)) came in.")
    }

    /// Each month the payments touch, oldest first.
    public static func months(in payments: [Payment]) -> [MoneyMonth] {
        Set(payments.map { MoneyMonth($0.day) }).sorted()
    }

    /// One month of the payments, already counted once with `PaymentDedupe.merge`. `today` makes a
    /// month still running say how far in it is. `corrections` are the person's own choices of
    /// category for this sitting, by `PaymentKey.payee`.
    public static func build(_ payments: [Payment], month: MoneyMonth, bills items: [DueItem] = [], today: StatementDay? = nil,
                             corrections: [String: MoneyCategory] = [:], calendar: Calendar = .current) -> MonthBreakdown {
        func category(_ payment: Payment) -> MoneyCategory {
            corrections[PaymentKey.payee(payment.payee)] ?? PayeeRules.guess(payment)
        }
        let these = payments.filter { month.contains($0.day) }
        let earlier = payments.filter { MoneyMonth($0.day) == month.previous }
        let readBefore = !earlier.isEmpty

        func totals(_ list: [Payment]) -> [MoneyCategory: (pence: Int, count: Int)] {
            var sums: [MoneyCategory: (pence: Int, count: Int)] = [:]
            for payment in list {
                let kind = category(payment)
                guard kind.isSpending else { continue }
                let now = sums[kind] ?? (0, 0)
                sums[kind] = (now.pence - payment.pence, now.count + (payment.pence < 0 ? 1 : 0))
            }
            return sums
        }
        let now = totals(these), before = totals(earlier)
        let categories = now.map { kind, sum in
            CategoryTotal(category: kind, pence: sum.pence, count: sum.count, before: readBefore ? (before[kind]?.pence ?? 0) : nil)
        }
        .sorted { $0.pence != $1.pence ? $0.pence > $1.pence : $0.category.label < $1.category.label }

        let spent = categories.reduce(0) { $0 + $1.pence }
        let moneyIn = these.filter { category($0) == .moneyIn }.reduce(0) { $0 + $1.pence }

        // Against Bills: only the days the month's statements cover.
        var reconciliation = PaymentReconciliation()
        if let first = these.map(\.day).min(), let last = these.map(\.day).max(), !items.isEmpty {
            let expected = PaymentMatch.expected(from: items, from: first, to: last, calendar: calendar)
            reconciliation = PaymentMatch.reconcile(expected: expected, found: these)
        }

        var soFar: SoFar?
        if let today, month.contains(today) {
            soFar = SoFar(days: today.day, of: month.days, pence: spent)
        }

        return MonthBreakdown(
            month: month, categories: categories, spent: spent, moneyIn: moneyIn,
            spentBefore: readBefore ? before.values.reduce(0) { $0 + $1.pence } : nil,
            rises: rises(in: these, all: payments),
            doubles: doubles(in: these, all: payments),
            bills: reconciliation,
            unlistedSubscriptions: unlisted(these, all: payments, items: items, category: category),
            soFar: soFar)
    }

    /// Regular payments, as `isRegular` says, that went up
    /// since the last one to the same payee.
    static func rises(in these: [Payment], all: [Payment]) -> [Rise] {
        var found: [Rise] = []
        let earlier = all.filter { $0.day < (these.map(\.day).min() ?? $0.day) }
        for payment in these where payment.pence < 0 && isRegular(payment, all: all) {
            let payee = PaymentKey.payee(payment.payee)
            guard !payee.isEmpty else { continue }
            let before = (earlier + these).filter { $0.day < payment.day && $0.pence < 0 && PaymentKey.payee($0.payee) == payee }
            // One payee may take two regular amounts, as Apple does for an app and for storage. An amount paid
            // before is the same payment again, and one still being paid this month is the other payment,
            // so neither is a rise (the test household's Sparrow card, 30 Dec 2026).
            guard !before.contains(where: { $0.pence == payment.pence }) else { continue }
            let stillPaid = Set(these.filter { PaymentKey.payee($0.payee) == payee }.map(\.pence))
            guard let last = before.filter({ !stillPaid.contains($0.pence) && -$0.pence < -payment.pence })
                    .max(by: { ($0.day, -$0.pence) < ($1.day, -$1.pence) }) else { continue }
            found.append(Rise(payee: payment.payee, before: -last.pence, after: -payment.pence, day: payment.day))
        }
        return found
    }

    /// The same amount to the same payee within three days, for regular payments and for card
    /// payments of £20 or more: two coffees on one morning are two coffees.
    static func doubles(in these: [Payment], all: [Payment]) -> [Twice] {
        let candidates = these.filter { $0.pence < 0 && $0.kind != .transfer && (isRegular($0, all: all) || -$0.pence >= 2_000) }
        var found: [Twice] = []
        var used = Set<String>()
        for (index, payment) in candidates.enumerated() where !used.contains(payment.id) {
            guard let twin = candidates.dropFirst(index + 1).first(where: {
                !used.contains($0.id) && $0.pence == payment.pence && PaymentKey.payee($0.payee) == PaymentKey.payee(payment.payee)
                    && !PaymentKey.payee(payment.payee).isEmpty && abs(payment.day.days(to: $0.day)) <= 3
            }) else { continue }
            used.formUnion([payment.id, twin.id])
            found.append(Twice(payee: payment.payee, pence: -payment.pence, first: min(payment.day, twin.day), second: max(payment.day, twin.day)))
        }
        return found
    }

    /// Payments this month that look like subscriptions and match nothing in Bills: to a service
    /// Inglenook knows by name, or the same amount to the same payee about a month apart.
    static func unlisted(_ these: [Payment], all: [Payment], items: [DueItem],
                         category: (Payment) -> MoneyCategory) -> [Payment] {
        let listed = items.filter { [.subscription, .trial, .bill].contains($0.kind) }
            .map { Payment(origin: .bill($0.id), day: StatementDay(year: 2000, month: 1, day: 1)!, payee: $0.extras.service ?? $0.title, pence: 0, kind: .other) }
        var seen = Set<String>()
        return these.filter { payment in
            guard payment.pence < 0, payment.kind != .transfer, [.card, .directDebit, .other].contains(payment.kind) else { return false }
            let payee = PaymentKey.payee(payment.payee)
            guard !payee.isEmpty, !seen.contains(payee), !listed.contains(where: { PaymentMatch.samePayee($0, payment) }) else { return false }
            guard category(payment) == .subscriptions || monthApart(payment, all: all) else { return false }
            seen.insert(payee)
            return true
        }
    }

    /// By Direct Debit or standing order, to a subscription Inglenook knows by name, or the same
    /// amount to the same payee about a month before or after.
    static func isRegular(_ payment: Payment, all: [Payment]) -> Bool {
        [.directDebit, .standingOrder].contains(payment.kind) || PayeeRules.guess(payee: payment.payee) == .subscriptions
            || monthApart(payment, all: all)
    }

    static func monthApart(_ payment: Payment, all: [Payment]) -> Bool {
        let payee = PaymentKey.payee(payment.payee)
        return !payee.isEmpty && all.contains { other in
            other.id != payment.id && other.pence == payment.pence && PaymentKey.payee(other.payee) == payee
                && (25...35).contains(abs(other.day.days(to: payment.day)))
        }
    }

    /// "2 Dec".
    static func dayText(_ day: StatementDay) -> String {
        "\(day.day) " + Dates.months[day.month - 1].prefix(3).capitalized
    }
}

/// Words for the statement screen.
public enum MoneyText {
    /// "£1,234.56", "£12": always above zero.
    public static func pounds(_ pence: Int) -> String { Bills.money(abs(pence)) }

    /// What was spent, or that it came back: "£12", "£4.50 came back".
    public static func net(_ pence: Int) -> String { pounds(pence) + (pence < 0 ? " came back" : "") }

    /// "£12.40 out", "£2.40 in", and "£2.40 refunded" for money back from somewhere it is spent.
    public static func payment(_ pence: Int, from category: MoneyCategory? = nil) -> String {
        let isRefund = category.map { $0.isSpending && $0 != .fees } ?? false
        return pounds(pence) + (pence < 0 ? " out" : isRefund ? " refunded" : " in")
    }

    /// "2 Dec 2026".
    public static func day(_ day: StatementDay) -> String { MonthBreakdown.dayText(day) + " \(day.year)" }

    /// "2 Dec 2026 to 31 Dec 2026, 14 lines".
    public static func span(_ statement: Statement) -> String {
        guard let first = statement.first, let last = statement.last else { return "No lines" }
        let count = "\(statement.lines.count) \(statement.lines.count == 1 ? "line" : "lines")"
        return first == last ? "\(day(first)), \(count)" : "\(day(first)) to \(day(last)), \(count)"
    }
}
