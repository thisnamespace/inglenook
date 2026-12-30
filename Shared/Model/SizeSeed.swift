#if DEBUG
import Foundation
import InglenookCore

/// "-InglenookUITestMode -InglenookSeedSizes on": Claude on an invented key with the model chosen for the person, some
/// counts, a month's savings and one kind of question to offer a bigger start for. "off" is the same key with it off, as
/// anyone finds it. Everything is invented (rule 7).
enum SizeSeed {
    private static let arguments = ProcessInfo.processInfo.arguments
    private static let mode: String? = arguments.firstIndex(of: "-InglenookSeedSizes").map { flag in
        flag + 1 < arguments.count && !arguments[flag + 1].hasPrefix("-") ? arguments[flag + 1] : "on"
    }
    static let isOn = arguments.contains("-InglenookUITestMode") && mode != nil

    static func vault(_ fresh: Vault, now: Date = Date()) -> Vault {
        // The same key and month of use as Spending's own, with room left today.
        var vault = CostSeed.isOn ? fresh : CostSeed.vault(fresh, now: now)
        vault.costs.setLimits(CostLimits(month: 100_000_000), for: .claude)
        vault.setOfferedModels(["claude-haiku-5-5", "claude-sonnet-5-6", "claude-opus-5-6"], for: .claude)
        guard mode != "off" else { return vault }
        vault.sizing.set(true, for: .claude)
        for _ in 0..<14 { vault.sizing.noteAsked(.pickingOut, .small) }
        for _ in 0..<8 { vault.sizing.noteAsked(.planning, .middle) }
        for _ in 0..<3 { vault.sizing.noteBetter(.planning, .middle) }
        vault.sizing.start(.weighingUp, bigger: true)
        let today = CostDay(now, calendar: .current)
        for _ in 0..<22 { vault.sizing.noteCost(.claude, instead: 24_000, spent: 9_000, on: today) }
        return vault
    }
}
#endif
