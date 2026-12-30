#if DEBUG
import Foundation
import InglenookCore

extension AppModel {
    /// "-InglenookSeedWebSearch": Claude for Questions on an invented key, web search agreed to and Weather on, with
    /// home in an invented town. Nothing goes: a search in UI test mode is answered with two invented shops, and
    /// the weather with an invented day.
    static func seededWithWebSearch(_ fresh: Vault) -> Vault {
        var vault = fresh
        vault.brain = BrainSettings(kind: .claude)
        vault.setBrainKey("not-a-real-key", for: .claude)
        vault.agreeToWebSearch(.claude, perQuestion: 3, perDay: 20)
        vault.policy.set(Grant(access: .read), for: .weather)
        vault.profiles.homeArea = "Sampleton"
        return vault
    }

    /// "-InglenookSeedPlaceAsName", with the one above: the shield's second step takes Sampleton for somebody's
    /// name, as Apple's on-device model can with a town. Without it a UI test has no model.
    nonisolated static var seededWebShieldStep: (@Sendable (String) async throws -> ShieldModelResult)? {
        guard ProcessInfo.processInfo.arguments.contains("-InglenookSeedPlaceAsName") else { return nil }
        return { @Sendable _ in ShieldModelResult(found: [ShieldFinding("Sampleton", .otherName)]) }
    }

    /// For a screenshot of Ask with a thread in it, which needs no taps: `-InglenookSeedAskThread`
    /// in UI test mode puts back an invented conversation of a few turns, one answered by a cloud
    /// brain, with a change waiting for Confirm under the last. Only in the throwaway vault a UI
    /// test runs with, and every name is invented (rule 7).
    ///
    /// `-InglenookAskThreadEnds refused` ends it with a change refused at Read only, and
    /// `-InglenookAskThreadEnds cloud` ends it on the cloud brain's answer with nothing waiting, so
    /// its badge names the host and opens what was sent.
    ///
    /// It goes in the way a thread kept across a lock does (`restoreKeptThread`), so nothing here
    /// reaches a brain and the change still waits for the tap (rule 4).
    func seedAskThread(now: Date = Date()) {
        let waiting = UUID()
        let claude = BrainSettings(kind: .claude)
        let arguments = ProcessInfo.processInfo.arguments
        let ending = arguments.firstIndex(of: "-InglenookAskThreadEnds").flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil }
        var turns = [
            KeptExchange(question: "What's on this week?", brain: .onDevice,
                         reply: "A quiet week. Sam swims on Tuesday at half past five, and Ella has choir on Thursday evening."),
            KeptExchange(question: "Is there anything to buy before Saturday?", brain: claude,
                         reply: "Pip's fish food is on the shopping list, and Ella asked for new choir folders.",
                         done: ["Added reminder: Buy fish food"], sentTo: claude.hosts.first),
            KeptExchange(question: "Add the vet for Pip on Saturday at 10", brain: .onDevice,
                         reply: "I can add that for you.", proposed: [waiting])
        ]
        if ending == "refused" {
            turns.append(KeptExchange(question: "Add the cinema tomorrow at 7", brain: .onDevice,
                                      reply: RefusedChangeWords.reply("Adding it now.", refused: 1, madeOrWaiting: 0),
                                      refused: ["Calendars is not set to allow this"], refusedSources: [0: .calendar]))
        }
        if ending == "cloud" { turns = [turns[0], turns[1]] }
        update { $0.keptThread = KeptThread(touchedAt: now, exchanges: turns) }
        restoreKeptThread(now: now)
        guard ending != "cloud" else { return }
        pending.append(PendingAction(id: waiting,
                                     action: ProposedAction(tool: "calendar.create",
                                                            arguments: ["title": "Vet for Pip"]),
                                     summary: "Add event: Vet for Pip, Saturday at 10:00",
                                     from: nil))
    }
}
#endif
