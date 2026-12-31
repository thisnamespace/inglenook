#if DEBUG
import Foundation
import InglenookCore

/// "-InglenookSeedSpent" beside "-InglenookSeedBoard": the money lock on and open (482915), saving payments switched
/// on, and an invented month: a statement up to ten days ago, coffees and shops since, one in euros, one a statement
/// has under another name, one from three weeks back that never landed, and a budget nearly spent.
/// "-InglenookSeedSpentNone" is the same with nothing saved. "-InglenookSeedSpentOff" is the lock and nothing else, to
/// see the switch off. Only in the throwaway vault a UI test runs with (rule 7).
enum SpentSeed {
    private static func has(_ flag: String) -> Bool { ProcessInfo.processInfo.arguments.contains(flag) }
    static let isOn = BoardSeed.isOn && (has("-InglenookSeedSpent") || isEmpty || isOff)
    static let isEmpty = has("-InglenookSeedSpentNone")
    static let isOff = has("-InglenookSeedSpentOff")

    private static let account = "Puffin card"

    static func store(now: Date) throws -> MoneyStore {
        var store = MoneyStore()
        guard !isEmpty, !isOff else { return store }
        let today = StatementDay(now, calendar: .current)
        func ago(_ days: Int) -> StatementDay { today.adding(days: -days) }
        func paid(_ days: Int, _ place: String, _ pence: Int, written: String? = nil) -> SpentPayment {
            SpentPayment(at: now.addingTimeInterval(TimeInterval(-days * 86_400)), day: ago(days), place: place, pence: pence, written: written, card: account)
        }
        var months = MoneyMonths()
        months.setBudget(900, for: .eatingOut)
        store.absorb(months)
        // The statement first, then what was saved, so what is on it is left out as it would be.
        let lines: [(Int, String, Int)] = [(40, "SUPERMARKET", -6_120), (30, "BOOKSHOP ON THE QUAY", -1_299), (21, "SUPERMARKET", -5_480), (12, "HARBOUR TRADING LTD", -2_310), (10, "CORNER SHOP", -845)]
        let statement = Statement(layout: "", lines: lines.enumerated().map { index, line in
            StatementLine(id: index, day: ago(line.0), description: line.1, pence: line.2, kind: .card)
        })
        try store.keepAll([statement], as: account)
        store.takeIn([paid(20, "Clothing store", -3_400), paid(13, "Quayside Gifts", -2_310), paid(2, "Harbour cinema", -900), paid(1, "Greengrocer", -640),
                      paid(1, "Cafe du Port", 0, written: "€12.00"), paid(0, "Coffee cart", -420), paid(0, "Coffee cart", -380)], missed: 1)
        return store
    }
}

extension AppModel {
    func seedSpent() {
        guard var store = try? SpentSeed.store(now: Date()) else { return }
        if CompanyLogosSeed.isOn { CompanyLogosSeed.add(to: &store) }
        update { $0.policy.set(Grant(access: .read), for: .capture) }
        if PlaceLogosSeed.isOn {
            update {
                $0.setBrainKey("not-a-real-key", for: .claude)
                $0.policy.set(Grant(access: .read), for: .placeLogos)
            }
        }
        try? openSeededMoney(store)
        savingPayments = !SpentSeed.isOff
    }
}
#endif
