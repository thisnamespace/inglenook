import Foundation

/// The day as the home screen shows it (Michael, 29 Dec 2026): one event large, the rest under it, and
/// what is over only counted. Plain code on events already read, so nothing is kept.
public struct HomeDay: Sendable, Equatable {
    /// The one to look at: what is on now and ends first, or the next to start. Nil when there is neither.
    public let main: FamilyEvent?
    public let mainIsOn: Bool
    /// What else is on or still to come: all day first, then by time.
    public let rest: [FamilyEvent]
    /// How many are over.
    public let earlier: Int

    /// - Parameter events: the day's own events.
    public init(_ events: [FamilyEvent], now: Date) {
        let timed = events.filter { !$0.isAllDay && max($0.end, $0.start) > now }
            .sorted { ($0.start, $0.title, $0.id) < ($1.start, $1.title, $1.id) }
        // Never one that was cancelled or declined: it is on the day, but it isn't what to look at.
        let taking = timed.filter(\.takesTime)
        let on = taking.filter { $0.start <= now }.min { ($0.end, $0.start, $0.id) < ($1.end, $1.start, $1.id) }
        let main = on ?? taking.first
        self.main = main
        mainIsOn = on != nil
        rest = events.filter(\.isAllDay).sorted { ($0.title, $0.id) < ($1.title, $1.id) } + timed.filter { $0.id != main?.id }
        earlier = events.count { !$0.isAllDay } - timed.count
    }
}
