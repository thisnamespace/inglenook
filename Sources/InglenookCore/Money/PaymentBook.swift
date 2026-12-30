import Foundation

// Every payment, kept so a month can be looked into later (Michael's decision, 29 Dec 2026, in place of his of
// 27 Dec that no payment is kept). Only ever in the locked store (`MoneyStore`): with no money lock there is
// nowhere to put one, and only the monthly totals are kept. On this device only: not in an encrypted copy, not on
// another device, never shown to a brain, a widget or the family. The statement's file is still dropped.

/// One line of a statement, kept.
public struct KeptPayment: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    /// The account, by the name the person gave it.
    public let account: String
    public let day: StatementDay
    /// As the statement writes it, with any card number cut to its last four digits.
    public let payee: String
    /// Below zero for money out.
    public let pence: Int
    public let kind: PaymentKind
    /// The person's own words about it.
    public internal(set) var note: String?
    /// The payment saved as it was spent that this line took the place of, and the card it was paid with. No other
    /// may take the line.
    var spentID: UUID?
    var card: String?
}

public struct PaymentBook: Codable, Sendable, Hashable {
    public internal(set) var payments: [KeptPayment] = []
    /// Saved as they were spent, and on no statement yet, oldest first (`SpentMatch.swift`).
    public internal(set) var spent: [SpentPayment] = []
    /// How many were lost on the way in, until the person has seen it said.
    public internal(set) var missed = 0

    public init() {}
    public static let empty = PaymentBook()

    enum CodingKeys: String, CodingKey { case payments, spent, missed }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // One this version can't read is left out, not all of them.
        payments = (try c.decodeIfPresent([Lenient<KeptPayment>].self, forKey: .payments) ?? []).compactMap(\.value)
        spent = (try c.decodeIfPresent([Lenient<SpentPayment>].self, forKey: .spent) ?? []).compactMap(\.value)
        missed = try c.decodeIfPresent(Int.self, forKey: .missed) ?? 0
    }

    public var isEmpty: Bool { payments.isEmpty && spent.isEmpty }
    /// The months with payments from a statement.
    public var months: [MoneyMonth] { Set(payments.map { MoneyMonth($0.day) }).sorted(by: >) }

    /// Takes in a statement's lines for the days its totals were kept for, in place of anything the account had on
    /// those days, so the payments always add up to the totals beside them.
    mutating func take(_ statement: Statement, account: String, days: [ClosedRange<StatementDay>]) {
        guard !days.isEmpty else { return }
        func covered(_ day: StatementDay) -> Bool { days.contains { $0.contains(day) } }
        // A line that was there already keeps its note, and the payment it took the place of.
        var before = Dictionary(grouping: payments.filter { MoneyMonths.isSame($0.account, account) && covered($0.day) }) {
            PaymentKey(payee: $0.payee, day: $0.day, pence: $0.pence)
        }
        payments.removeAll { MoneyMonths.isSame($0.account, account) && covered($0.day) }
        payments += statement.lines.filter { covered($0.day) }.map { line in
            let same = before[PaymentKey(payee: line.description, day: line.day, pence: line.pence)]?.popLast()
            return KeptPayment(id: same?.id ?? UUID(), account: account, day: line.day, payee: line.description, pence: line.pence, kind: line.kind,
                               note: same?.note, spentID: same?.spentID, card: same?.card)
        }
        payments.sort { ($0.day, $0.account) < ($1.day, $1.account) }
    }

    public mutating func delete(_ month: MoneyMonth) {
        payments.removeAll { month.contains($0.day) }
        spent.removeAll { month.contains($0.day) }
    }

    /// The statements' lines as payments to add up, with moves between the accounts kept marked, whatever order they were kept in.
    public func all(accounts: [String]) -> [Payment] {
        let lines = payments.enumerated().map { StatementLine(id: $0.offset, day: $0.element.day, description: $0.element.payee, pence: $0.element.pence, kind: $0.element.kind) }
        let marked = MoneyMonths.markingOwn(Statement(layout: "", lines: lines), accounts: accounts)
        return zip(payments, marked.lines).map { kept, line in
            Payment(origin: .kept(kept.id, account: kept.account), day: kept.day, payee: kept.payee, pence: kept.pence, kind: line.kind)
        }
    }
}

extension MoneyStore {
    /// Keeps statements' totals and every payment on them, together or not at all. A payment saved as it was spent
    /// gives way to its line, and the kind its place was given goes to the statement's name for the place.
    @discardableResult
    public mutating func keepAll(_ statements: [Statement], as account: String, beside others: [String] = [],
                                 corrections: [String: MoneyCategory] = [:], bills: [DueItem] = []) throws -> MoneyMonths.KeptMany {
        var totals = months ?? .empty, book = payments ?? .empty
        let done = try totals.keepAll(statements, as: account, beside: others, corrections: corrections)
        for (index, days) in done.covered { book.take(statements[index], account: done.account, days: days) }
        if totals.carry(book.match(accounts: totals.accounts), over: corrections, bills: bills) {
            totals.addUpAgain(book.all(accounts: totals.accounts), bills: bills)
        }
        months = totals
        payments = book
        return done
    }

    /// Remembers a place's category, and adds the months with payments up again, so a month's totals and its
    /// payments always say the same.
    public mutating func sort(_ places: [String: MoneyCategory], bills: [DueItem]) {
        var totals = months ?? .empty
        for (place, category) in places { totals.sort(place, as: category) }
        if let payments, !payments.isEmpty { totals.addUpAgain(payments.all(accounts: totals.accounts), bills: bills) }
        months = totals
    }

    public mutating func delete(_ month: MoneyMonth) {
        months?.delete(month)
        payments?.delete(month)
    }
}
