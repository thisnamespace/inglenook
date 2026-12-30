import Foundation

// What goes on while Inglenook is locked is in the Sent log, counted and paid for from the pieces it seals (`AwaySeal`),
// and those are in memory until the next unlock. iOS may close Inglenook first. So as it locks, the vault is given a line
// for each host that may still be asked and the most that may still be spent (Michael's decision, 30 Dec 2026). At the
// next unlock the pieces take their place. With the pieces gone, both stay, and the lines say so.

/// The most that something going on may spend on the person's key.
public struct AwaySpending: Sendable, Equatable {
    public var brain: BrainSettings
    public var what: CostFeature
    public var most: AnswerUsage
    /// Its searches count against the day's web searches.
    public var countsSearches: Bool

    public init(_ brain: BrainSettings, for what: CostFeature, guess: CostEstimate.Guess, countsSearches: Bool = false) {
        self.brain = brain
        self.what = what
        most = guess.most
        self.countsSearches = countsSearches
    }
}

/// A host that something going on may still ask.
public struct AwayAsking: Sendable, Hashable {
    public var host: String
    public var purpose: String
    public var source: ConnectorID

    public init(host: String, purpose: String, source: ConnectorID) {
        self.host = host
        self.purpose = purpose
        self.source = source
    }
}

/// What was written at a lock for what goes on. In `KeptAway`, until the next unlock.
public struct AwayCarried: Codable, Sendable, Equatable {
    /// One use of a key, at the most it may come to.
    struct Held: Codable, Sendable, Equatable {
        var use: CostUse
        var familyKeyID: UUID?
        var keyMark: String?
        /// Web searches to count against the day's.
        var searches: Int
    }

    /// Its lines in the Sent log.
    var lines: [UUID]
    var held: [Held]
}

extension Vault {
    /// As Inglenook locks with something going on: a line in the Sent log for each host it may still ask, and the most it
    /// may spend, held for the next unlock. Nil when it neither asks nor spends.
    public mutating func holdForAway(_ spending: [AwaySpending], asking: [AwayAsking], now: Date = Date(), calendar: Calendar = .current) -> AwayCarried? {
        let left = searchLimits.left(on: now, calendar: calendar)
        var held: [AwayCarried.Held] = []
        for one in spending {
            let kind = one.brain.kind
            guard kind.usesYourKey, let payer = keyPayer(for: kind, now: now, calendar: calendar) else { continue }
            let use = costs.use(one.most, for: one.what, askedFor: one.brain.model, kind: kind, at: now, calendar: calendar)
            held.append(AwayCarried.Held(use: use, familyKeyID: payer == .family ? familyKey.taken : nil, keyMark: CostBook.mark(of: ownBrainKey(for: kind)),
                                         searches: one.countsSearches ? min(one.most.searches, left) : 0))
        }
        let lines = asking.map { EgressRecord(date: now, host: $0.host, purpose: $0.purpose, sources: [$0.source], bytesSent: 0, outcome: .carriedOn) }
        guard !lines.isEmpty || !held.isEmpty else { return nil }
        // Not through `record`: they go again at the next unlock, and no older line should have gone to make room.
        ledger.insert(contentsOf: lines, at: 0)
        return AwayCarried(lines: lines.map(\.id), held: held)
    }

    /// At the next unlock, before the pieces are taken in.
    /// - Parameter wasClosed: Inglenook was closed since, so there are no pieces.
    mutating func settleCarried(wasClosed: Bool) {
        guard let carried = away.carried else { return }
        away.carried = nil
        let lines = Set(carried.lines)
        guard wasClosed else { return ledger.removeAll { lines.contains($0.id) } }
        for index in ledger.indices where lines.contains(ledger[index].id) { ledger[index].outcome = .carriedOnClosed }
        if ledger.count > Self.maxLedgerRecords { ledger.removeLast(ledger.count - Self.maxLedgerRecords) }
        for one in carried.held {
            countUse(one.use, familyKeyID: one.familyKeyID, keyMark: one.keyMark, deviceName: ownDevices?.deviceName ?? "")
            if one.searches > 0 { webSearch.count(one.searches, on: one.use.at) }
        }
    }
}
