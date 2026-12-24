#if DEBUG
import Foundation
import InglenookCore

extension AppModel {
    /// For a screenshot of Ask with a thread in it, which needs no taps: `-InglenookSeedAskThread`
    /// in UI test mode puts back an invented conversation of a few turns, one answered by a cloud
    /// brain, with a change waiting for Confirm under the last. Only in the throwaway vault a UI
    /// test runs with, and every name is invented (rule 7).
    ///
    /// It goes in the way a thread kept across a lock does (`restoreKeptThread`), so nothing here
    /// reaches a brain and the change still waits for the tap (rule 4).
    func seedAskThread(now: Date = Date()) {
        let waiting = UUID()
        let claude = BrainSettings(kind: .claude)
        let turns = [
            KeptExchange(question: "What's on this week?", brain: .onDevice,
                         reply: "A quiet week. Sam swims on Tuesday at half past five, and Ella has choir on Thursday evening."),
            KeptExchange(question: "Is there anything to buy before Saturday?", brain: claude,
                         reply: "Pip's fish food is on the shopping list, and Ella asked for new choir folders.",
                         done: ["Added reminder: Buy fish food"], sentTo: claude.hosts.first),
            KeptExchange(question: "Add the vet for Pip on Saturday at 10", brain: .onDevice,
                         reply: "I can add that for you.", proposed: [waiting])
        ]
        update { $0.keptThread = KeptThread(touchedAt: now, exchanges: turns) }
        restoreKeptThread(now: now)
        pending.append(PendingAction(id: waiting,
                                     action: ProposedAction(tool: "calendar.create",
                                                            arguments: ["title": "Vet for Pip"]),
                                     summary: "Add event: Vet for Pip, Saturday at 10:00",
                                     from: nil))
    }
}
#endif
