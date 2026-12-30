#if DEBUG
import Foundation
import InglenookCore

/// "-InglenookUITestMode -InglenookSeedSpending over": Claude on an invented key with $20 for the month, eleven days in,
/// used on two devices, and today's share used. "quiet" is the same with nothing used today, "new" is a key with some use
/// and no limit yet, and "child" is "over" on a device whose person is a child. Everything is invented (rule 7).
enum CostSeed {
    private static let arguments = ProcessInfo.processInfo.arguments
    private static let mode: String? = arguments.firstIndex(of: "-InglenookSeedSpending").map { flag in
        flag + 1 < arguments.count && !arguments[flag + 1].hasPrefix("-") ? arguments[flag + 1] : "over"
    }
    static let isOn = arguments.contains("-InglenookUITestMode") && mode != nil

    static func vault(_ fresh: Vault, now: Date = Date()) -> Vault {
        var vault = fresh
        let calendar = Calendar.current, key = "not-a-real-key"
        vault.brain = BrainSettings(kind: .claude)
        vault.setBrainKey(key, for: .claude)
        vault.setOfferedModels(["claude-sonnet-5-5", "claude-haiku-5-5"], for: .claude)
        var here = CostBook.empty, iPad = CostBook.empty
        let mark = CostBook.mark(of: key)
        /// About 30 cents: 100,000 tokens read and 10,000 written.
        func add(_ what: CostFeature, _ daysAgo: Int, hour: Int, searches: Int = 0, onIPad: Bool = false) {
            guard let day = calendar.date(byAdding: .day, value: -daysAgo, to: now),
                  let at = calendar.date(bySettingHour: hour, minute: 12, second: 0, of: day) else { return }
            let usage = AnswerUsage(input: 100_000, output: 10_000, searches: searches, model: "claude-sonnet-5-5")
            let use = here.use(usage, for: what, askedFor: "claude-sonnet-5-5", kind: .claude, at: at, calendar: calendar)
            if onIPad { iPad.record(use, keyMark: mark, deviceName: "Sam's iPad") } else { here.record(use, keyMark: mark, deviceName: "Sam's iPhone") }
        }
        for daysAgo in 1...10 {
            add(.questions, daysAgo, hour: 8)
            add(daysAgo % 3 == 0 ? .photos : .collections, daysAgo, hour: 17, searches: daysAgo % 3 == 0 ? 0 : 2)
            add(.webSearch, daysAgo, hour: 20, searches: 1, onIPad: true)
        }
        if mode != "quiet" {
            add(.questions, 0, hour: 0)
            add(.collections, 0, hour: 0, searches: 2)
            add(.questions, 0, hour: 0)
        }
        // Before the limits, so that they are only here.
        vault.costs = here.restoring(iPad)
        if mode != "new" {
            let first = calendar.date(byAdding: .day, value: -10, to: now) ?? now
            vault.costs.setLimits(CostLimits(month: 20_000_000, startDay: calendar.component(.day, from: first)), for: .claude)
        }
        if mode == "child" { vault.profiles.ensureOwner() }
        if mode == "child", let index = vault.profiles.people.firstIndex(where: { $0.id == vault.profiles.owner }) {
            vault.profiles.people[index].stage = .child
        }
        return vault
    }
}
#endif
