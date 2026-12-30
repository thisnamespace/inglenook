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
}

public struct PaymentBook: Codable, Sendable, Hashable {
    public private(set) var payments: [KeptPayment] = []

    public init() {}
    public static let empty = PaymentBook()

    enum CodingKeys: String, CodingKey { case payments }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // One this version can't read is left out, not all of them.
        payments = (try c.decodeIfPresent([Lenient<KeptPayment>].self, forKey: .payments) ?? []).compactMap(\.value)
    }

    public var isEmpty: Bool { payments.isEmpty }
    public var months: [MoneyMonth] { Set(payments.map { MoneyMonth($0.day) }).sorted(by: >) }

    /// Takes in a statement's lines for the days its totals were kept for, in place of anything the account had on
    /// those days, so the payments always add up to the totals beside them.
    mutating func take(_ statement: Statement, account: String, days: [ClosedRange<StatementDay>]) {
        guard !days.isEmpty else { return }
        func covered(_ day: StatementDay) -> Bool { days.contains { $0.contains(day) } }
        payments.removeAll { MoneyMonths.isSame($0.account, account) && covered($0.day) }
        payments += statement.lines.filter { covered($0.day) }.map {
            KeptPayment(id: UUID(), account: account, day: $0.day, payee: $0.description, pence: $0.pence, kind: $0.kind)
        }
        payments.sort { ($0.day, $0.account) < ($1.day, $1.account) }
    }

    public mutating func delete(_ month: MoneyMonth) { payments.removeAll { month.contains($0.day) } }

    /// As payments to add up, with moves between the accounts kept marked, whatever order they were kept in.
    public func all(accounts: [String]) -> [Payment] {
        let lines = payments.enumerated().map { StatementLine(id: $0.offset, day: $0.element.day, description: $0.element.payee, pence: $0.element.pence, kind: $0.element.kind) }
        let marked = MoneyMonths.markingOwn(Statement(layout: "", lines: lines), accounts: accounts)
        return zip(payments, marked.lines).map { kept, line in
            Payment(origin: .kept(kept.id, account: kept.account), day: kept.day, payee: kept.payee, pence: kept.pence, kind: line.kind)
        }
    }
}

extension MoneyStore {
    /// Keeps statements' totals and every payment on them, together or not at all.
    public mutating func keepAll(_ statements: [Statement], as account: String, beside others: [String] = [],
                                 corrections: [String: MoneyCategory] = [:]) throws -> MoneyMonths.KeptMany {
        var totals = months ?? .empty, book = payments ?? .empty
        let done = try totals.keepAll(statements, as: account, beside: others, corrections: corrections)
        for (index, days) in done.covered { book.take(statements[index], account: done.account, days: days) }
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
