import Foundation
import InglenookCore

/// Asks what kind of place some names are. It takes names and nothing else, so no amount, day or account can go
/// with them, and gives back suggestions that do nothing until the person uses them.
extension AppModel {
    enum PlaceReply {
        case kinds([String: MoneyCategory])
        case problem(String)
    }

    /// Sends the names on the screen to Claude, after the person's own tap.
    func askWhatKind(_ names: [String]) async -> PlaceReply {
        guard state == .unlocked else { return .problem("Unlock Inglenook first.") }
        // Checked again here, whatever the screen passed.
        let shield = vault.appShield(now: Date())
        let names = Array(names.filter { PlaceSorter.mayBeSent($0, shield: shield) }.prefix(PlaceSorter.most))
        // No network in UI tests: an invented answer.
        if isUITest { return .kinds(names.first.map { [$0: .eatingOut] } ?? [:]) }
        let mark = openMark
        do {
            try await agreeCost(BrainSettings(kind: .claude, model: vault.brain.kind == .claude ? vault.brain.model : nil),
                                CostEstimate.short(characters: names.reduce(0) { $0 + $1.count }))
            let request = try PlaceSorter.request(names, on: vault.placeSortingOn, apiKey: vault.brainKey(for: .claude),
                                                  model: vault.brain.kind == .claude ? vault.brain.model : nil)
            let networkGuard = vault.placeSortingGuard
            let sent = try await logged(EgressRecord(host: PlaceSorter.host, purpose: PlaceSorter.purpose, sources: [.placeSorting],
                                                     bytesSent: request.httpBody?.count ?? 0)) {
                try await counted(request, networkGuard: networkGuard, for: .places)
            }
            guard stillOpen(mark) else { return .problem("Locked before the answer came back.") }
            return .kinds(PlaceSorter.read(try BrainRequest.text(from: sent.data, kind: .claude), names: names))
        } catch let stopped as CostNotAgreed {
            return .problem(stopped.localizedDescription)
        } catch let refusal as PlaceSorter.Refusal {
            return .problem(refusal.message)
        } catch let stopped as FamilyKeyStopped {
            return .problem(stopped.localizedDescription)
        } catch BrainError.provider(let status, _) {
            return .problem(status == 401 || status == 403 ? "Claude refused the key. Check it in Settings, Brain." : "Claude answered with an error (\(status)).")
        } catch is NetworkGuardError {
            return .problem("Sorting places with Claude is off, so nothing was sent.")
        } catch {
            return .problem("The answer didn't come. Check the connection and try again.")
        }
    }
}
