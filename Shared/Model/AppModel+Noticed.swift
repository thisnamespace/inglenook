import Foundation
import InglenookCore

/// "What have you noticed?" (Michael, 26 Dec 2026). On a switch of its own, off to start with: the
/// screen shows exactly what would go, and it goes on the user's tap, through the consent sheet's
/// agreement, the network guard and the Sent log. What comes back is only ever offered.
extension AppModel {
    var noticingBrain: BrainSettings { brain(for: .ask) }

    /// What would be sent now, with fresh numbers.
    func learnedHistory() -> Result<LearnedHistory, LearnedHistory.Refusal> {
        do { return .success(try LearnedHistory.make(vault: vault, brain: noticingBrain.kind)) } catch { return .failure(error) }
    }

    /// Sends exactly what the screen showed and gives the patterns found, with names put back.
    func askWhatWasNoticed(_ shown: LearnedHistory) async throws -> [String] {
        // The switch, the level and the brain are checked again: any may have changed since.
        if case .failure(let refusal) = learnedHistory() { throw refusal }
        let settings = noticingBrain
        try checkReady(settings)
        try await requireConsent(from: .ask, settings: settings)
        try await agreeCost(settings, CostEstimate.question(characters: shown.text.count))
        // The switch or the level may have changed while that was asked.
        if case .failure(let refusal) = learnedHistory() { throw refusal }
        let mark = openMark
        let request = try BrainRequest.make(settings: settings, apiKey: vault.brainKey(for: settings.kind),
                                            system: LearnedHistory.instructions, user: shown.text)
        try checkConsentStillCovers(settings)
        let networkGuard = vault.networkGuard(sendingTo: settings)
        let sent = try await logged(EgressRecord(host: request.url?.host ?? "", purpose: "What have you noticed?",
                                                 sources: [.profiles, .daysOut], bytesSent: request.httpBody?.count ?? 0, removed: [.name])) {
            try await counted(request, networkGuard: networkGuard, for: .noticed)
        }
        guard stillOpen(mark) else { throw LockedMeanwhile() }
        return shown.patterns(in: try BrainRequest.text(from: sent.data, kind: settings.kind))
    }

    /// Keeps one pattern, on the user's tap: a fact in What Inglenook knows, saying where it came from.
    func keepNoticed(_ pattern: String) {
        let by = noticingBrain.kind.name
        update { $0.memory.append(MemoryItem(text: pattern, origin: .brain, source: .daysOut, learnedBy: by)) }
    }
}
