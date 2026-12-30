#if DEBUG
import Foundation
import InglenookCore

/// "-InglenookSeedMonths" beside "-InglenookSeedBoard": last month and this one from an invented account,
/// last month only from an invented card, so this month is "so far", with two budgets and the reminder on.
/// Only in the throwaway vault a UI test runs with (rule 7). See `BoardSeed`.
enum MoneyMonthsSeed {
    static let isOn = BoardSeed.isOn && ProcessInfo.processInfo.arguments.contains("-InglenookSeedMonths")

    /// "-InglenookSeedPayments" beside it: every payment too, as with the money lock on and open.
    static let withPayments = isOn && ProcessInfo.processInfo.arguments.contains("-InglenookSeedPayments")
    static let book: PaymentBook = {
        var store = MoneyStore()
        for (name, statements) in statements(now: Date()) { _ = try? store.keepAll(statements, as: name, beside: names) }
        return store.payments ?? .empty
    }()

    static func add(to vault: inout Vault, now: Date) {
        for (name, statements) in statements(now: now) { _ = try? vault.moneyMonths.keepAll(statements, as: name, beside: names) }
        vault.moneyMonths.setBudget(40_000, for: .groceries)
        vault.moneyMonths.setBudget(4_000, for: .eatingOut)
        let today = StatementDay(now, calendar: .current)
        vault.statementReminder.set(min(today.day, 28), today: today)
    }

    /// An invented card's last three months, to look at a statement being read: Apple twice a month at two prices, a gym,
    /// a refund, a card number, and places no rule knows.
    static func sparrow(now: Date) -> [Statement] {
        let this = MoneyMonth(StatementDay(now, calendar: .current))
        return [this.previous.previous.previous, this.previous.previous, this.previous].map { month in
            let paid: [(Int, String, Int, PaymentKind)] = [
                (3, "GYM ON THE HILL", -3_200, .card), (5, "APPLE.COM/BILL", -1_099, .card), (8, "CORNER SHOP 4111 1111 1111 1111", -1_240, .card),
                (9, "GREENGROCER", -1_875, .card), (12, "GREENGROCER REFUND", 450, .refund), (14, "THE HUB", -2_600, .card),
                (21, "APPLE.COM/BILL", -499, .card), (24, "SHOE SHOP REFUND", 3_000, .refund), (27, "SPARROW AND SONS", -1_500, .card)
            ]
            return Statement(layout: "Date, Description and Amount", lines: paid.enumerated().compactMap { index, line in
                StatementDay(year: month.year, month: month.month, day: line.0).map { StatementLine(id: index, day: $0, description: line.1, pence: line.2, kind: line.3) }
            }, isCard: true)
        }
    }

    private static let names = ["Joint account", "Puffin card"]

    private static func statements(now: Date) -> [(String, [Statement])] {
        let today = StatementDay(now, calendar: .current)
        let this = MoneyMonth(today), last = this.previous
        func made(_ month: MoneyMonth, to end: Int, _ lines: [(Int, String, Int, PaymentKind)]) -> Statement {
            Statement(layout: "", lines: lines.filter { $0.0 <= end }.enumerated().compactMap { index, line in
                StatementDay(year: month.year, month: month.month, day: line.0).map { StatementLine(id: index, day: $0, description: line.1, pence: line.2, kind: line.3) }
            })
        }
        let joint: [(Int, String, Int, PaymentKind)] = [
            (1, "HEARTHSTONE ENERGY", -8_500, .directDebit), (1, "CORNER SHOP", -6_240, .card), (9, "GREENGROCER", -3_180, .card),
            (12, "PUFFIN CARD PAYMENT", -20_000, .other), (18, "SUPERMARKET", -9_415, .card), (28, "ACME WIDGETS SALARY", 200_000, .moneyIn)
        ]
        return [
            (names[0], [made(last, to: 28, joint), made(this, to: today.day, joint.map { ($0.0, $0.1, $0.2 - ($0.3 == .card ? 350 : 0), $0.3) })]),
            (names[1], [made(last, to: 28, [(2, "CAFE BY THE HARBOUR", -1_840, .card), (14, "BOOKSHOP ON THE QUAY", -1_899, .card),
                                            (15, "PAYMENT RECEIVED - THANK YOU", 20_000, .moneyIn), (20, "HARBOUR COMPUTERS", -12_900, .card), (27, "PIZZA PARLOUR", -3_260, .card)])])
        ]
    }
}
#endif
