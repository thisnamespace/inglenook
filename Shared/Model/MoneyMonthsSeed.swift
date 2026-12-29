#if DEBUG
import Foundation
import InglenookCore

/// "-InglenookSeedMonths" beside "-InglenookSeedBoard": last month and this one from an invented account,
/// last month only from an invented card, so this month is "so far", with two budgets and the reminder on.
/// Only in the throwaway vault a UI test runs with (rule 7). See `BoardSeed`.
enum MoneyMonthsSeed {
    static let isOn = BoardSeed.isOn && ProcessInfo.processInfo.arguments.contains("-InglenookSeedMonths")

    static func add(to vault: inout Vault, now: Date) {
        let today = StatementDay(now, calendar: .current)
        let this = MoneyMonth(today), last = this.previous
        let names = ["Joint account", "Puffin card"]
        func keep(_ month: MoneyMonth, to end: Int, _ name: String, _ lines: [(Int, String, Int, PaymentKind)]) {
            let kept = lines.filter { $0.0 <= end }.enumerated().compactMap { index, line in
                StatementDay(year: month.year, month: month.month, day: line.0).map {
                    StatementLine(id: index, day: $0, description: line.1, pence: line.2, kind: line.3)
                }
            }
            _ = try? vault.moneyMonths.keep(Statement(layout: "", lines: kept), as: name, beside: names)
        }
        let joint: [(Int, String, Int, PaymentKind)] = [
            (1, "HEARTHSTONE ENERGY", -8_500, .directDebit), (1, "CORNER SHOP", -6_240, .card), (9, "GREENGROCER", -3_180, .card),
            (12, "PUFFIN CARD PAYMENT", -20_000, .other), (18, "SUPERMARKET", -9_415, .card), (28, "ACME WIDGETS SALARY", 200_000, .moneyIn)
        ]
        keep(last, to: 28, names[0], joint)
        keep(this, to: today.day, names[0], joint.map { ($0.0, $0.1, $0.2 - ($0.3 == .card ? 350 : 0), $0.3) })
        keep(last, to: 28, names[1], [(2, "CAFE BY THE HARBOUR", -1_840, .card), (14, "BOOKSHOP ON THE QUAY", -1_899, .card),
                                      (15, "PAYMENT RECEIVED - THANK YOU", 20_000, .moneyIn), (27, "PIZZA PARLOUR", -3_260, .card)])
        vault.moneyMonths.setBudget(40_000, for: .groceries)
        vault.moneyMonths.setBudget(4_000, for: .eatingOut)
        vault.statementReminder.set(min(today.day, 28), today: today)
    }
}
#endif
