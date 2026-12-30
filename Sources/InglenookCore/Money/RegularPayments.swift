import Foundation

// "If you see Apple £4.99 every 21st, ask what it is" (Michael, 29 Dec 2026). A statement often names only
// who took the money. These are the payments that come round and aren't in Bills, for the person to say what
// each one is. Worked out from the statements open now, by plain code: nothing is kept until they answer.

/// A payment that comes round, as the statements show it.
public struct RegularPayment: Sendable, Hashable, Identifiable {
    /// As the statement writes it, on the newest one.
    public let payee: String
    /// Its plain words (`PaymentKey.payee`), to know it again.
    public let key: String
    /// What the newest one took.
    public let pence: Int
    public let period: BillingPeriod
    /// The newest one's day.
    public let last: StatementDay
    public let times: Int
    /// By Direct Debit or standing order.
    public let isByArrangement: Bool
    /// One of several from the same payee, told apart by the amount: two things bought from Apple.
    public let isByAmount: Bool

    public var id: String { key + "|" + (isByAmount ? "\(pence)" : "") }
    public var price: Price { Price(pence: pence, period: period) }
    /// Who took it, as a screen says it (`PlaceName`).
    public var place: String { PlaceName.shown(payee) }

    /// When the next one should be.
    public var next: StatementDay {
        switch period {
        case .weekly: last.adding(days: 7)
        case .monthly: last.adding(months: 1)
        case .quarterly: last.adding(months: 3)
        case .yearly: last.adding(months: 12)
        }
    }

    /// The payee says who took the money and not what it was for, so no name is suggested.
    public var isVague: Bool { !Set(key.split(separator: " ").map(String.init)).isDisjoint(with: Self.shops) }
    /// Shops and payment companies that bill for many different things under one name.
    static let shops: Set<String> = ["apple", "itunes", "google", "paypal", "amazon", "amzn", "microsoft", "msft", "klarna", "stripe", "gocardless", "sumup", "zettle"]

    /// A name to start from: "Harbour Broadband". Empty when the statement doesn't say what it is.
    public var suggestedName: String {
        guard !isVague else { return "" }
        if let known = KnownPlaces.find(payee) { return known.name }
        let words = key.split(separator: " ").map { $0.prefix(1).uppercased() + $0.dropFirst() }
        return words.enumerated().map { $0.offset == 0 ? $0.element : $0.element.lowercased() }.joined(separator: " ")
    }

    /// "£4.99 a month, around the 21st. Seen 3 times."
    public var text: String {
        var text = price.text
        if period != .weekly { text += ", around the \(StatementReminder.ordinal(last.day))" }
        if period == .yearly { text += " of \(Dates.months[last.month - 1].capitalized)" }
        return text + (times == 1 ? "." : ". Seen \(times) times.")
    }
}

public enum RegularPayments {
    /// The payments that come round and that no bill covers, the dearest over a year first. `isSettled` says
    /// which ones the person has already said aren't regular.
    public static func unnamed(in payments: [Payment], bills: [DueItem], calendar: Calendar = .current,
                               isSettled: (RegularPayment) -> Bool = { _ in false }) -> [RegularPayment] {
        let found = find(in: payments)
        let known = Set(bills.flatMap { named($0, in: found, calendar: calendar) })
        return found.filter { !isSettled($0) && !known.contains($0) }
            .sorted { ($0.price.yearlyPence, $1.payee) > ($1.price.yearlyPence, $0.payee) }
    }

    /// Every payment that comes round. A Direct Debit, a standing order or a service Inglenook knows by name
    /// counts from the first; anything else has to come round first.
    static func find(in payments: [Payment]) -> [RegularPayment] {
        let out = payments.filter { payment in
            guard payment.pence < 0, ![.transfer, .cash, .fee].contains(payment.kind) else { return false }
            // The weekly shop and the usual café come round too, and nobody needs to be asked what they are.
            return arranged(payment) || ![.groceries, .eatingOut].contains(PayeeRules.guess(payment))
        }
        // One that stopped long ago, in a year of old statements, isn't asked about.
        guard let end = payments.map(\.day).max() else { return [] }
        return Dictionary(grouping: out) { PaymentKey.payee($0.payee) }.filter { !$0.key.isEmpty }
            .flatMap { key, theirs in regulars(theirs.sorted { $0.day < $1.day }, key: key) }
            .filter { $0.last.days(to: end) <= stillGoing[$0.period] ?? 45 }
    }

    /// How long after the last one it still counts as going on.
    private static let stillGoing: [BillingPeriod: Int] = [.weekly: 21, .monthly: 45, .quarterly: 130, .yearly: 400]

    private static func arranged(_ payment: Payment) -> Bool { [.directDebit, .standingOrder].contains(payment.kind) }

    /// `theirs` are one payee's, oldest first.
    private static func regulars(_ theirs: [Payment], key: String) -> [RegularPayment] {
        // One thing, whose price may have changed: every one comes the same time after the last.
        if let (period, run) = latestRun(theirs, sameAmount: false) { return [made(run, key: key, period: period, byAmount: false)] }
        if theirs.count == 1, let only = theirs.first {
            let known = SubscriptionGroup.guess(for: only.payee) != .other
            return arranged(only) || known ? [made(theirs, key: key, period: .monthly, byAmount: false)] : []
        }
        // Several things from one payee: each amount on its own.
        return Dictionary(grouping: theirs, by: \.pence).values.compactMap { same in
            latestRun(same, sameAmount: true).map { made($0.run, key: key, period: $0.period, byAmount: true) }
        }
    }

    /// The payments up to the newest that come round evenly. An earlier gap, such as a month it was stopped,
    /// ends the run, and then it takes three to be sure, not two.
    private static func latestRun(_ theirs: [Payment], sameAmount: Bool) -> (period: BillingPeriod, run: [Payment])? {
        guard theirs.count >= 2 else { return nil }
        func gap(_ index: Int) -> BillingPeriod? { Self.period(ofGap: theirs[index - 1].day.days(to: theirs[index].day)) }
        var start = theirs.count - 1
        guard let period = gap(start) else { return nil }
        while start > 0, gap(start) == period { start -= 1 }
        var run = Array(theirs[start...])
        if !sameAmount { while run.count >= 2, !closeInPrice(run) { run.removeFirst() } }
        guard run.count >= (period == .weekly ? 4 : run.count < theirs.count ? 3 : 2) else { return nil }
        return (period, run)
    }

    private static func made(_ theirs: [Payment], key: String, period: BillingPeriod, byAmount: Bool) -> RegularPayment {
        let newest = theirs[theirs.count - 1]
        return RegularPayment(payee: newest.payee, key: key, pence: -newest.pence, period: period, last: newest.day, times: theirs.count,
                              isByArrangement: theirs.contains(where: arranged), isByAmount: byAmount)
    }

    /// How often a payment comes round, from the days between two. Two make a pattern a month or a year apart;
    /// a week takes four, since most families go somewhere twice in a fortnight.
    static func period(ofGap days: Int) -> BillingPeriod? {
        switch days {
        case 6...8: .weekly
        case 25...35: .monthly
        case 85...97: .quarterly
        case 355...375: .yearly
        default: nil
        }
    }

    /// Each within two fifths of the one before: a price that rose, or an energy bill, and not two purchases.
    private static func closeInPrice(_ payments: [Payment]) -> Bool {
        zip(payments, payments.dropFirst()).allSatisfy { isClose($0.pence, $1.pence) }
    }

    static func isClose(_ one: Int, _ other: Int) -> Bool {
        let low = min(abs(one), abs(other)), high = max(abs(one), abs(other))
        return low > 0 && high * 5 <= low * 7
    }

    /// The payments a bill is. One of several from the same payee is one of them and never all: with no price known,
    /// the one taken nearest its day.
    private static func named(_ item: DueItem, in found: [RegularPayment], calendar: Calendar) -> [RegularPayment] {
        let these = found.filter { covers(item, $0, calendar: calendar) }
        guard item.extras.price == nil else { return these }
        let nearest = these.filter(\.isByAmount).min { (away(item, $0, calendar) ?? .max) < (away(item, $1, calendar) ?? .max) }
        return these.filter { !$0.isByAmount || $0 == nearest }
    }

    /// How many days a payment was taken from the bill's day, up to `PaymentMatch.leeway`. Nil further off, or for a
    /// bill with no date.
    private static func away(_ item: DueItem, _ regular: RegularPayment, _ calendar: Calendar) -> Int? {
        guard let due = item.due else { return nil }
        let leeway = PaymentMatch.leeway
        return PaymentMatch.occurrences(of: StatementDay(due, calendar: calendar), every: regular.period,
                                        from: regular.last.adding(days: -leeway), to: regular.last.adding(days: leeway))
            .map { abs($0.days(to: regular.last)) }.min()
    }

    /// Whether a bill is this payment: by the words the person said were it, or by its name.
    static func covers(_ item: DueItem, _ regular: RegularPayment, calendar: Calendar = .current) -> Bool {
        guard [.bill, .subscription, .insurance].contains(item.kind) else { return false }
        // With money locked no price is known, and a bill of that name is taken to be it. Not one of several from the
        // same payee: naming Apple's £4.99 took the £10.99 off the list too, once money had locked itself (30 Dec
        // 2026). The day tells those apart.
        let fits = item.extras.price.map { isClose($0.pence, regular.pence) } ?? (!regular.isByAmount || away(item, regular, calendar) != nil)
        if let words = item.extras.onStatement {
            guard words == regular.key else { return false }
            return regular.isByAmount ? item.extras.price.map { $0.pence == regular.pence } ?? fits : fits
        }
        let name = item.extras.service.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 } ?? item.title
        return fits && PaymentMatch.sharesAName(name, regular.payee)
    }
}
