import Foundation

/// Many of the same send in one day, counted for one line in the Sent log: how many, when the first and the
/// last went, and how many got no answer. For the docked Board's weather, asked for about once an hour, so a
/// Board left up for weeks doesn't push every other line out (rule 1).
public struct SendTally: Codable, Sendable, Hashable, Identifiable {
    /// The first send's own id, so the same tally handed over again takes its own place and nothing is
    /// counted twice.
    public var id: UUID
    public var first: Date
    public var last: Date
    public var count: Int
    public var unanswered: Int
    /// A send still waiting for its answer as this was handed over. Counted, and not yet in `unanswered`.
    public var waiting: UUID?

    public init(id: UUID, first: Date, last: Date, count: Int, unanswered: Int = 0, waiting: UUID? = nil) {
        self.id = id
        self.first = first
        self.last = last
        self.count = count
        self.unanswered = unanswered
        self.waiting = waiting
    }
}

extension EgressRecord {
    /// How many sends the line is for.
    public var sends: Int { tallies.map { $0.reduce(0) { $0 + $1.count } } ?? 1 }
}

extension SendLog {
    /// "24 times between 00:10 and 23:05", or "Once, at 08:00". Nil for a line that is one send, which has its own time.
    /// - Parameter time: how the screen writes a time.
    public static func timesText(_ record: EgressRecord, time: (Date) -> String) -> String? {
        guard let tallies = record.tallies, let first = tallies.map(\.first).min(), let last = tallies.map(\.last).max() else { return nil }
        return record.sends == 1 ? "Once, at \(time(first))" : "\(record.sends) times between \(time(first)) and \(time(last))"
    }

    /// How a day's sends ended, together.
    static func outcomeText(_ tallies: [SendTally], now: Date) -> String {
        let count = tallies.reduce(0) { $0 + $1.count }
        let open = tallies.filter { $0.waiting != nil }
        let waiting = open.contains { now.timeIntervalSince($0.last) <= noAnswerAfter }
        // One still waiting after that long was cut off.
        let missed = tallies.reduce(0) { $0 + $1.unanswered } + open.filter { now.timeIntervalSince($0.last) > noAnswerAfter }.count
        if waiting, count == 1 { return "Sent, waiting for the answer" }
        let ended = missed == 0 ? "Answered" : missed == count ? "No answer came back" : "\(missed) of \(count) got no answer"
        return waiting ? ended + ", and the last is waiting" : ended
    }
}

extension Vault {
    /// The weather asked for while the Board was up, one line in the Sent log for each day however often it was
    /// put up. Handed over again, as when Inglenook stopped between writing this and clearing the file, each
    /// tally takes its own place.
    public mutating func recordDockedWeather(_ docked: LockScreenDocked, calendar: Calendar) {
        let host = ConnectorManifest.appleWeatherDestination
        for tally in docked.dailyTallies(calendar: calendar) {
            if let index = ledger.firstIndex(where: { line in (line.tallies ?? []).contains { $0.id == tally.id } }) {
                ledger[index].tallies = ledger[index].tallies.map { kept in kept.map { $0.id == tally.id ? tally : $0 } }
                ledger[index].date = max(ledger[index].date, tally.last)
            } else if let index = ledger.firstIndex(where: {
                $0.tallies != nil && $0.host == host && calendar.isDate($0.date, inSameDayAs: tally.first)
            }) {
                ledger[index].tallies?.append(tally)
                ledger[index].date = max(ledger[index].date, tally.last)
            } else {
                var line = EgressRecord(date: tally.last, host: host, purpose: "The weather on the docked Board", sources: [.weather], bytesSent: 0)
                line.tallies = [tally]
                record(line)
            }
        }
    }

    /// The end of a send that was waiting as its day's tally was written. False when no tally is waiting for it.
    mutating func finishTallied(_ id: UUID, outcome: SendOutcome?) -> Bool {
        for index in ledger.indices {
            guard let place = ledger[index].tallies?.firstIndex(where: { $0.waiting == id }) else { continue }
            ledger[index].tallies?[place].waiting = nil
            if outcome != .answered { ledger[index].tallies?[place].unanswered += 1 }
            return true
        }
        return false
    }
}
