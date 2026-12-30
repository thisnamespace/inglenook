import Foundation

// When a statement arrives, each payment saved as it was spent gives way to its line on it, so nothing is counted
// twice. Plain code on the payments behind the money lock.
//
// - The same: the amount to the penny, a day from the one it was spent to five later, a place that is alike, and the
//   card's account where that is known. One line takes one payment, so two coffees on a day stay two.
// - Perhaps the same: all but the place, on the card's own account. It isn't counted beside the line, and the person
//   is asked.
// - On no line two weeks on, with statements that cover it: the person is asked whether it was refunded.

/// How alike a place in Wallet and a statement's line are.
enum SpentPlace {
    /// Firms that take a card for someone else: they say nothing about who.
    private static let processors: Set<String> = ["sumup", "zettle", "izettle", "paypal", "stripe", "square", "worldpay", "dojo"]

    /// How many words agree, or 1 where only the whole of it does. 0 when they aren't alike.
    static func likeness(_ place: String, _ line: String) -> Int {
        let ours = words(place), theirs = words(line)
        let shared = ours.count { word in theirs.contains { isSame(word, $0) } }
        if shared > 0 { return shared }
        // "Co-op" and "COOP GROUP FOOD", then "Marks & Spencer" and "M&S SIMPLY FOOD".
        let left = letters(place), right = letters(line)
        if min(left.count, right.count) >= 4, left.hasPrefix(right) || right.hasPrefix(left) { return 1 }
        if left.count >= 2, left == right { return 1 }
        return isInitials(place, of: line) || isInitials(line, of: place) ? 1 : 0
    }

    private static func words(_ text: String) -> [String] {
        text.lowercased().filter { $0 != "'" && $0 != "\u{2019}" }.split { !$0.isLetter }.map(String.init)
            .filter { $0.count >= 3 && !PaymentKey.noise.contains($0) && !processors.contains($0) }
    }

    /// A statement cuts words short: "SAINSBURY" and "sainsburys".
    private static func isSame(_ one: String, _ other: String) -> Bool {
        one == other || min(one.count, other.count) >= 4 && (one.hasPrefix(other) || other.hasPrefix(one))
    }

    private static func letters(_ text: String) -> String { text.lowercased().filter(\.isLetter) }

    /// "M&S" for "Marks and Spencer": two letters or more, at the start of the line.
    private static func isInitials(_ short: String, of long: String) -> Bool {
        guard let first = short.split(separator: " ").first.map({ letters(String($0)) }), (2...4).contains(first.count) else { return false }
        let long = long.lowercased().split { !$0.isLetter && $0 != "'" }.filter { !["and", "the", "of"].contains($0) }
        return long.count >= 2 && String(long.prefix(first.count).compactMap(\.first)) == first
    }
}

/// A payment and the statement's line that took its place.
struct SpentMatched {
    let spent: SpentPayment
    let line: KeptPayment
}

/// A payment that may be a line under another name, for the person to say.
public struct SpentMaybe: Sendable, Hashable, Identifiable {
    public let spent: SpentPayment
    public let line: KeptPayment
    public var id: UUID { spent.id }

    /// "£23.10 at Marks and Spencer on 3 Dec, and M&S SIMPLY FOOD on 4 Dec."
    public var text: String {
        "\(spent.amountText) at \(spent.placeName) on \(MonthBreakdown.dayText(spent.day)), and \(PlaceName.shown(line.payee)) on \(MonthBreakdown.dayText(line.day)) on \(line.account)'s statement."
    }
}

extension PaymentBook {
    /// How many days after it was spent a statement may date it.
    static let leeway = 5
    /// How long before a payment on no statement is asked about.
    static let asksAfter = 14

    // MARK: Taking them in

    /// Adds payments, leaving out one that is there already and an automation's second run for one tap.
    mutating func take(_ new: [SpentPayment], missed: Int) {
        for one in new.sorted(by: { $0.at < $1.at }) {
            guard !payments.contains(where: { $0.spentID == one.id }), !spent.contains(where: { $0.id == one.id || $0.isRepeat(of: one) }) else { continue }
            spent.append(one)
        }
        spent.sort { ($0.day, $0.at) < ($1.day, $1.at) }
        self.missed += missed
    }

    /// What to say before adding one by hand that is there already: tapped as well as typed. Nil when it's new.
    public func alreadyThere(_ one: SpentPayment) -> String? {
        if let same = spent.first(where: {
            $0.pence == one.pence && $0.written == one.written && abs($0.day.days(to: one.day)) <= 1 && SpentPlace.likeness($0.place, one.place) > 0
        }) {
            return "\(same.amountText) at \(same.placeName) is saved already, for \(MonthBreakdown.dayText(same.day))."
        }
        let taken = payments.first { $0.spentID != nil && $0.pence == one.pence && fits(one, $0, account: nil) && SpentPlace.likeness(one.place, $0.payee) > 0 }
        return taken.map { "\(one.amountText) at \(one.placeName) is on \($0.account)'s statement already, for \(MonthBreakdown.dayText($0.day))." }
    }

    // MARK: Matching

    /// Gives each payment's place to its line, and says which. The line keeps the payment's note.
    @discardableResult
    mutating func match(accounts: [String]) -> [SpentMatched] {
        guard !spent.isEmpty, !payments.isEmpty else { return [] }
        var free = Dictionary(grouping: payments.indices.filter { mayTake(payments[$0]) }) { payments[$0].pence }
        let known = knownAccounts(accounts)
        var done: [SpentMatched] = []

        /// The line most like it, then the earliest: `payments` is in order of day.
        func take(_ one: SpentPayment, from lines: [Int]) {
            let account = one.card.flatMap { known[$0.lowercased()] }
            var best: (index: Int, likeness: Int)?
            for index in lines where fits(one, payments[index], account: account) {
                let line = payments[index]
                // With no name to go by, only a line of the card's own account will do.
                let likeness = one.place.isEmpty ? (account == nil ? 0 : 1) : SpentPlace.likeness(one.place, line.payee)
                if likeness > (best?.likeness ?? 0) { best = (index, likeness) }
            }
            guard let index = best?.index else { return }
            payments[index].spentID = one.id
            payments[index].card = one.card
            payments[index].note = payments[index].note ?? one.note
            free[payments[index].pence]?.removeAll { $0 == index }
            done.append(SpentMatched(spent: one, line: payments[index]))
        }
        for one in spent where one.pence != 0 { take(one, from: free[one.pence] ?? []) }
        // One in another currency has no amount to compare, so it goes last and only by its name.
        for one in spent where one.pence == 0 && !one.place.isEmpty {
            take(one, from: free.values.flatMap { $0 }.filter { payments[$0].pence < 0 }.sorted())
        }
        let gone = Set(done.map(\.spent.id))
        spent.removeAll { gone.contains($0.id) }
        return done
    }

    /// A line no payment has taken, and that isn't money moved or a bill paid by arrangement.
    private func mayTake(_ line: KeptPayment) -> Bool {
        line.spentID == nil && ![.transfer, .directDebit, .standingOrder, .cash, .fee].contains(line.kind)
    }

    private func fits(_ one: SpentPayment, _ line: KeptPayment, account: String?) -> Bool {
        // Typed the next day without saying so, it may have been the day before.
        let after = one.day.days(to: line.day)
        guard ((one.byHand ? -1 : 0)...Self.leeway).contains(after), one.isnt?.contains(line.id) != true else { return false }
        return account.map { MoneyMonths.isSame($0, line.account) } ?? true
    }

    /// Which account each card in Wallet is, where that is plain: by its name, by the last four digits in both, or
    /// after three matches that were all on one. Worked out each time and not kept.
    func knownAccounts(_ accounts: [String]) -> [String: String] {
        let cards = Set((spent.map(\.card) + payments.map(\.card)).compactMap { $0?.lowercased() })
        let seen = Dictionary(grouping: payments.filter { $0.card != nil }) { $0.card?.lowercased() ?? "" }
        func digits(_ name: String) -> String? { name.split { !$0.isNumber }.first { $0.count == 4 }.map(String.init) }
        return cards.reduce(into: [:]) { known, card in
            if let named = accounts.first(where: { MoneyMonths.isSame($0, card) }) ?? accounts.first(where: { digits($0) != nil && digits($0) == digits(card) }) {
                known[card] = named
            } else if let lines = seen[card], lines.count >= 3, Set(lines.map { $0.account.lowercased() }).count == 1 {
                known[card] = lines[0].account
            }
        }
    }

    // MARK: Asking

    /// Payments that agree with a line in all but the name, on the card's own account, or the only account there is.
    /// Each line and each payment once.
    public func maybes(accounts: [String]) -> [SpentMaybe] {
        guard !spent.isEmpty, !payments.isEmpty else { return [] }
        let known = knownAccounts(accounts)
        var used = Set<UUID>()
        let lines = Dictionary(grouping: payments.filter(mayTake)) { $0.pence }
        return spent.compactMap { one in
            guard one.pence != 0, let account = one.card.flatMap({ known[$0.lowercased()] }) ?? (accounts.count == 1 ? accounts[0] : nil),
                  let line = lines[one.pence]?.first(where: { !used.contains($0.id) && fits(one, $0, account: account) }) else { return nil }
            used.insert(line.id)
            return SpentMaybe(spent: one, line: line)
        }
    }

    /// "The same payment": the line takes its place.
    mutating func isSame(_ maybe: SpentMaybe) -> SpentMatched? {
        guard let index = payments.firstIndex(where: { $0.id == maybe.line.id && $0.spentID == nil }),
              let one = spent.first(where: { $0.id == maybe.spent.id }) else { return nil }
        payments[index].spentID = one.id
        payments[index].card = one.card
        payments[index].note = payments[index].note ?? one.note
        spent.removeAll { $0.id == one.id }
        return SpentMatched(spent: one, line: payments[index])
    }

    /// "Two payments": both count, and it isn't asked again.
    public mutating func areTwo(_ maybe: SpentMaybe) {
        guard let index = spent.firstIndex(where: { $0.id == maybe.spent.id }) else { return }
        spent[index].isnt = (spent[index].isnt ?? []) + [maybe.line.id]
    }

    /// Two weeks on, and on no statement though statements cover it: "Was this refunded or cancelled?"
    public func unmatched(kept: MoneyMonths, today: StatementDay) -> [SpentPayment] {
        let old = spent.filter { $0.stays != true && $0.day.days(to: today) >= Self.asksAfter }
        guard !old.isEmpty else { return [] }
        let known = knownAccounts(kept.accounts), asking = Set(maybes(accounts: kept.accounts).map(\.id))
        return old.filter { !asking.contains($0.id) && kept.covers($0.day, account: $0.card.flatMap { known[$0.lowercased()] }) }
    }

    /// "Keep it": it goes on counting, and isn't asked about again.
    public mutating func keep(_ id: UUID) {
        if let index = spent.firstIndex(where: { $0.id == id }) { spent[index].stays = true }
    }

    public mutating func remove(_ id: UUID) { spent.removeAll { $0.id == id } }
    public mutating func removeSpent() { spent = [] }
    public mutating func clearMissed() { missed = 0 }

    /// The person's words about one. It goes with it to the statement's line.
    public mutating func setNote(_ note: String, for id: UUID) {
        let words = String(note.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        let kept = words.isEmpty ? nil : words
        if let index = spent.firstIndex(where: { $0.id == id }) { spent[index].note = kept }
        if let index = payments.firstIndex(where: { $0.id == id }) { payments[index].note = kept }
    }

    /// Each note, by its payment's `Payment.id`.
    public var notes: [String: String] {
        let lines = payments.compactMap { line in line.note.map { ("kept:\(line.id)", $0) } }
        return Dictionary(lines + spent.compactMap { one in one.note.map { ("spent:\(one.id)", $0) } }) { first, _ in first }
    }

    // MARK: Adding up

    /// Those that count: in pounds, and not perhaps a line that counts already.
    func counted(accounts: [String]) -> [Payment] {
        guard !spent.isEmpty else { return [] }
        let asking = Set(maybes(accounts: accounts).map(\.id))
        return spent.filter { !asking.contains($0.id) }.compactMap(\.payment)
    }

    /// The statements' lines, and what isn't on one yet: each payment once.
    public func everything(accounts: [String]) -> [Payment] { all(accounts: accounts) + counted(accounts: accounts) }

    /// Whether a month's payments can be looked into: its statements' lines are here, or nothing is but what was
    /// saved as it was spent. A month kept before each payment was has only its totals.
    public func showsEach(in month: MoneyMonth, kept: MoneyMonths) -> Bool {
        months.contains(month) || kept.parts(in: month).isEmpty && spent.contains { $0.pence != 0 && month.contains($0.day) }
    }

    /// Accounts whose totals for a month are kept without their payments: from before the money lock was on, or after
    /// every payment was deleted. The payments aren't anywhere, so only their statements can bring them back.
    public func withoutPayments(in month: MoneyMonth, kept: MoneyMonths) -> [String] {
        let theirs = Dictionary(grouping: payments.filter { month.contains($0.day) }) { $0.account.lowercased() }
        // Days with no total had nothing on them to look into.
        return MoneyMonths.names(kept.parts(in: month).filter { part in
            !part.totals.isEmpty && !(theirs[part.account.lowercased()] ?? []).contains { (part.first...part.last).contains($0.day.day) }
        })
    }

    /// Whether every payment of a month and of the one before is here, so more or less between them means something.
    public func hasEach(in month: MoneyMonth, kept: MoneyMonths) -> Bool {
        withoutPayments(in: month, kept: kept).isEmpty && withoutPayments(in: month.previous, kept: kept).isEmpty
    }

    /// What kind of place one is counted under, and nil when its name says nothing to go by.
    public func kind(of one: SpentPayment, kept: MoneyMonths, bills: [DueItem]) -> MoneyCategory? {
        let key = PaymentKey.payee(one.placeName)
        guard !one.place.isEmpty, !key.isEmpty else { return nil }
        let paid = Payment(origin: .spent(one.id, card: nil), day: one.day, payee: one.placeName, pence: one.pence, kind: .card)
        return SpendingMonth.categories(for: [paid], bills: bills, kept: kept)[key] ?? PayeeRules.guess(paid)
    }

    /// What the month's page adds to the statements' totals.
    public func soFar(kept: MoneyMonths, bills: [DueItem], isSaving: Bool) -> SpentSoFar {
        let these = counted(accounts: kept.accounts)
        let categories = SpendingMonth.categories(for: these, bills: bills, kept: kept)
        var soFar = SpentSoFar(isSaving: isSaving)
        for payment in these {
            let category = categories[PaymentKey.payee(payment.payee)] ?? PayeeRules.guess(payment)
            // Put with the family's own moves by hand: neither spent nor earned.
            guard category.isSpending else { continue }
            soFar.add(payment, as: category)
        }
        return soFar
    }
}

/// What was paid and is on no statement yet, by month and category.
public struct SpentSoFar: Sendable, Hashable {
    public private(set) var totals: [MoneyMonth: [MoneyCategory: Int]] = [:]
    public private(set) var counts: [MoneyMonth: Int] = [:]
    /// Payments are being saved as they are spent.
    public let isSaving: Bool

    public static let nothing = SpentSoFar(isSaving: false)

    init(isSaving: Bool) { self.isSaving = isSaving }

    mutating func add(_ payment: Payment, as category: MoneyCategory) {
        let month = MoneyMonth(payment.day)
        totals[month, default: [:]][category, default: 0] -= payment.pence
        counts[month, default: 0] += 1
    }

    /// Pence, by category.
    func pence(_ category: MoneyCategory, in month: MoneyMonth) -> Int { totals[month]?[category] ?? 0 }
    func pence(in month: MoneyMonth) -> Int { (totals[month] ?? [:]).values.reduce(0, +) }
    public var months: [MoneyMonth] { counts.keys.sorted(by: >) }
}

extension MoneyMonths {
    /// Whether the statements in would show a payment of this day: they run past it by as long as one takes to land.
    /// With the account not known, every account with a statement near the day has to.
    func covers(_ day: StatementDay, account: String?) -> Bool {
        let month = MoneyMonth(day)
        let near = MoneyMonths.names(parts.filter { [month.previous, month, month.next].contains($0.month) })
        let asked = account.map { [$0] } ?? near
        return !asked.isEmpty && asked.allSatisfy { covers(day, by: $0) }
    }

    private func covers(_ day: StatementDay, by account: String) -> Bool {
        let runs = parts.filter { MoneyMonths.isSame($0.account, account) }.compactMap { part -> (from: StatementDay, to: StatementDay)? in
            guard let from = StatementDay(year: part.month.year, month: part.month.month, day: part.first),
                  let to = StatementDay(year: part.month.year, month: part.month.month, day: part.last) else { return nil }
            return (from, to)
        }
        .sorted { $0.from < $1.from }
        var reach: StatementDay?
        for run in runs {
            // A quiet week between two statements is no gap: they run from their first line to their last.
            if let so = reach, so.days(to: run.from) <= 10 {
                reach = max(so, run.to)
            } else if run.from <= day {
                reach = run.to
            } else {
                break
            }
        }
        return reach.map { $0 >= day.adding(days: PaymentBook.leeway) } ?? false
    }

    /// The kind of place the person chose under Wallet's name for it goes to the statement's name too, unless they
    /// chose one for that. True when any did, so the totals need adding up again.
    mutating func carry(_ matched: [SpentMatched], over corrections: [String: MoneyCategory] = [:], bills: [DueItem]) -> Bool {
        let named = Set(bills.compactMap(\.extras.onStatement))
        var carried = false
        for one in matched {
            let from = PaymentKey.payee(one.spent.placeName), to = PaymentKey.payee(one.line.payee)
            guard from != to, !to.isEmpty, let kind = chosenKind(from), chosenKind(to) == nil, !named.contains(to),
                  corrections[to].map({ $0 == PayeeRules.guess(payee: one.line.payee) }) ?? true else { continue }
            sort(to, as: kind)
            carried = true
        }
        // The totals are about to be added up from what is remembered, so what was only chosen on the sheet is too.
        if carried {
            for (place, kind) in corrections where chosenKind(place) == nil && !named.contains(place) { sort(place, as: kind) }
        }
        return carried
    }
}

extension MoneyStore {
    /// "The same payment", said by the person.
    public mutating func isSame(_ maybe: SpentMaybe, bills: [DueItem]) {
        guard var book = payments else { return }
        guard let matched = book.isSame(maybe) else { return }
        payments = book
        guard var totals = months else { return }
        guard totals.carry([matched], bills: bills) else { return }
        totals.addUpAgain(book.all(accounts: totals.accounts), bills: bills)
        months = totals
    }
}
