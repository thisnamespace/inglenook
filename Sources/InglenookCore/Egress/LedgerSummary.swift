import Foundation

/// The Sent log in one sentence: how many sends in the last 7 days, where to, and which sources
/// went with them. Worked out from the log's own records, so it can say nothing the rows don't.
public struct LedgerSummary: Sendable, Equatable {
    public let sends: Int
    /// Where the sends went, most often first.
    public let hosts: [String]
    /// Every source that went with at least one send, in the order Connections lists them.
    public let sources: [ConnectorID]

    public static let days = 7

    public static func recent(_ ledger: [EgressRecord], now: Date) -> LedgerSummary {
        let cutoff = now.addingTimeInterval(-Double(days) * 86_400)
        let recent = ledger.filter { $0.date > cutoff && $0.date <= now }
        var counts: [String: Int] = [:]
        for record in recent { counts[record.host, default: 0] += record.sends }
        let hosts = counts.keys.sorted { (counts[$0] ?? 0, $1) > (counts[$1] ?? 0, $0) }
        let shared = Set(recent.flatMap(\.sources))
        return LedgerSummary(sends: recent.reduce(0) { $0 + $1.sends }, hosts: hosts,
                             sources: ConnectorID.allCases.filter(shared.contains))
    }

    public var text: String {
        guard sends > 0 else { return "Nothing sent in the last \(Self.days) days." }
        let count = "\(sends) \(sends == 1 ? "send" : "sends")"
        let place: String
        switch hosts.count {
        case 1: place = sends == 1 ? "to \(hosts[0])" : "all to \(hosts[0])"
        default: place = "to \(hosts.count) places: \(hosts.joined(separator: ", "))"
        }
        let shared = sources.isEmpty
            ? "No sources went with them."
            : "Shared: " + sources.map { ConnectorManifest.manifest(for: $0).name }.joined(separator: ", ") + "."
        return "In the last \(Self.days) days: \(count), \(place). \(shared)"
    }

    /// The log's records by day, newest day first, each day's records in the order given.
    public static func byDay(_ ledger: [EgressRecord], calendar: Calendar) -> [LedgerDay] {
        var order: [Date] = []
        var groups: [Date: [EgressRecord]] = [:]
        for record in ledger {
            let day = calendar.startOfDay(for: record.date)
            if groups[day] == nil { order.append(day) }
            groups[day, default: []].append(record)
        }
        return order.sorted(by: >).map { LedgerDay(day: $0, records: groups[$0] ?? []) }
    }
}

/// One day of the Sent log.
public struct LedgerDay: Sendable, Equatable, Identifiable {
    /// The start of the day.
    public let day: Date
    public let records: [EgressRecord]
    public var id: Date { day }
}
