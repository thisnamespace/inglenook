import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// How a send in the Sent log ended. Each line is written before the send goes, as `sending`, and
/// changed once it ends (rule 1: every send Inglenook starts is in the Sent log).
public enum SendOutcome: String, Codable, Sendable, CaseIterable {
    /// Written as it went. Still so after `SendLog.noAnswerAfter`, Inglenook was closed before
    /// the answer came.
    case sending
    case answered
    /// The other end answered with an error, such as a key it refused.
    case refused
    /// No answer came: the connection failed or was stopped.
    case failed
    case timedOut
    /// Given to another app, which sends it on itself: the Claude app, or an AI app on the Mac
    /// reading through the connector. No answer comes back to Inglenook.
    case handedOver
    /// Something went on asking this host while Inglenook was locked. Its own lines take this one's place at the next
    /// unlock (`AwayCarried`).
    case carriedOn
    /// The same, with Inglenook closed before it could say.
    case carriedOnClosed

    /// How a send that threw ended, or nil when nothing left the device: the network guard refused
    /// it before it went.
    public static func of(_ error: Error) -> SendOutcome? {
        if error is NetworkGuardError { return nil }
        if case BrainError.provider = error { return .refused }
        if let stopped = error as? FamilyKeyStopped, stopped.why == .ranOut { return .refused }
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorTimedOut { return .timedOut }
        return .failed
    }
}

/// The Sent log's words for each line, and the rules for what it keeps.
public enum SendLog {
    /// Longer than any send may take (a price check waits up to 5 minutes), so a line still
    /// sending after this was cut off.
    public static let noAnswerAfter: TimeInterval = 10 * 60

    /// How long the words of a web search are kept on their line.
    public static let searchTextDays = 30

    /// The lines as the Sent log shows them. While money is locked, a site asked for a place's logo isn't named,
    /// since it says where somebody spends: the line stays, and its name comes back once money is open.
    public static func shown(_ ledger: [EgressRecord], moneyLocked: Bool) -> [EgressRecord] {
        guard moneyLocked else { return ledger }
        return ledger.map { record in
            guard record.sources.contains(.placeLogos), record.host != PlaceLogos.host else { return record }
            var covered = record
            covered.host = placeSite
            return covered
        }
    }

    static let placeSite = "A place\u{2019}s own site"

    /// "Answered", "Refused", "No answer: it timed out", said under each line.
    public static func outcomeText(_ record: EgressRecord, now: Date = Date()) -> String {
        if record.host == WatchRules.destination { return "Handed to your watch" }
        if let tallies = record.tallies { return outcomeText(tallies, now: now) }
        switch record.outcome {
        case .sending:
            return now.timeIntervalSince(record.date) > noAnswerAfter
                ? "No answer recorded: Inglenook closed before it came"
                : "Sent, waiting for the answer"
        case .answered: return "Answered"
        case .refused: return "Refused: it answered with an error"
        case .failed: return "Failed: no answer came back"
        case .timedOut: return "Timed out: no answer in time"
        case .handedOver: return "Handed over to the app"
        case .carriedOn: return "Carried on while locked. How many isn't known yet"
        case .carriedOnClosed: return "Carried on while locked. Inglenook was closed first, so how many isn't known"
        }
    }

    /// What the Sent log says when it has no lines: when it was last cleared, if it was.
    public static func emptyText(clearedAt: Date?, calendar: Calendar = .current) -> String {
        guard let clearedAt else { return "Nothing has been sent." }
        return "Cleared on \(dayText(clearedAt, calendar: calendar)). Nothing sent since."
    }

    /// "Cleared on 20 December 2026", above the lines once something was sent after a Clear.
    public static func clearedText(_ clearedAt: Date?, calendar: Calendar = .current) -> String? {
        clearedAt.map { "Cleared on \(dayText($0, calendar: calendar))" }
    }

    static func dayText(_ date: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "d MMMM yyyy"
        return formatter.string(from: date)
    }
}

/// Sent log lines and endings that came while Inglenook was locked, when the vault can't be
/// written. Held in memory with no contents and written at the next unlock (rule 1). A purpose that
/// names something of the family's, such as a skill, is held in plain words instead, and a web
/// search's words are never held.
public struct UnloggedSends: Sendable, Equatable {
    public private(set) var records: [EgressRecord] = []
    public private(set) var endings: [Ending] = []

    public struct Ending: Sendable, Equatable {
        public var id: UUID
        public var outcome: SendOutcome?
        public var bytesSent: Int?
    }

    public init() {}

    public var isEmpty: Bool { records.isEmpty && endings.isEmpty }

    /// A line started while locked, such as a hand-over or a send that ended after the lock.
    public mutating func add(_ record: EgressRecord, plainPurpose: String? = nil) {
        var record = record
        if let plainPurpose { record.purpose = plainPurpose }
        record.searches = nil
        record.sentText = nil
        record.removed = nil
        records.append(record)
    }

    /// How a send ended, for a line written before the lock or held above. Nil outcome: nothing went.
    public mutating func finish(_ id: UUID, outcome: SendOutcome?, bytesSent: Int? = nil) {
        if let index = records.firstIndex(where: { $0.id == id }) {
            guard let outcome else { records.remove(at: index); return }
            records[index].outcome = outcome
            if let bytesSent { records[index].bytesSent = bytesSent }
            return
        }
        endings.append(Ending(id: id, outcome: outcome, bytesSent: bytesSent))
    }

    /// Writes everything held into the vault, oldest first, and forgets it.
    public mutating func write(into vault: inout Vault) {
        for record in records { vault.record(record) }
        for ending in endings { vault.finishSend(ending.id, outcome: ending.outcome, bytesSent: ending.bytesSent) }
        self = UnloggedSends()
    }
}
