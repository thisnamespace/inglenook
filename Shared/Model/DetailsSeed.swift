#if DEBUG
import Foundation
import InglenookCore

/// "-InglenookSeedDetails", with "-InglenookUITestMode": Capture on, and two invented things handed over by Siri: one
/// with every field, and one with only what it is and the day. Only in the throwaway vault (rule 7).
@MainActor
enum DetailsSeed {
    static let isOn = ProcessInfo.processInfo.arguments.contains("-InglenookUITestMode")
        && ProcessInfo.processInfo.arguments.contains("-InglenookSeedDetails")

    static func vault(_ fresh: Vault) -> Vault {
        var vault = fresh
        vault.policy.set(Grant(access: .read), for: .capture)
        return vault
    }

    static var waiting: [SavedDetails] {
        let calendar = Calendar.current, now = Date()
        func day(_ away: Int) -> Date { calendar.date(byAdding: .day, value: away, to: now) ?? now }
        let ten = calendar.date(bySettingHour: 10, minute: 0, second: 0, of: now)
        let full = SavedDetails.read(what: "Ballet dress-up day", day: day(9), time: ten, place: "Town Hall", who: "Ella", bring: "a drink, £2",
                                     wear: "fairy outfit, wings", cameFrom: "ballet email", now: now)
        let short = SavedDetails.read(what: "Library books back", day: day(12), now: now)
        return [full, short].compactMap { try? $0.get() }
    }
}
#endif
