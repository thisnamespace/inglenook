import Foundation

// What the home screen has to work out beside the day itself (`HomeDay`): what is coming once there is
// nothing more to look at today, how its tiles sit, and what its way into the conversation is called.
// Plain code on what is already read, so nothing is kept.

/// What is coming, for a day with nothing on or whose events are over: tomorrow, or with nothing on
/// tomorrow either, the next thing this week.
public struct HomeAhead: Sendable, Equatable {
    public enum Kind: Sendable, Equatable { case tomorrow, comingUp }

    public let kind: Kind
    /// The day the events are shown on.
    public let day: Date
    /// Tomorrow's first few, all day first and then by time, or the one that comes next.
    public let events: [FamilyEvent]
    /// How many that day has, for the way to all of them.
    public let total: Int

    /// The most rows shown.
    public static let most = 3

    /// Nil while something is on or still to come today, and when the rest of the week is empty.
    /// - Parameters:
    ///   - today: the day as home shows it.
    ///   - events: every event home may show, as held for the week.
    public init?(after today: HomeDay, events: [FamilyEvent], now: Date, calendar: Calendar) {
        guard today.main == nil else { return nil }
        let week = WeekStrip.days(from: now, calendar: calendar).enumerated().dropFirst().map { index, day in
            // Never one that was cancelled or declined: it isn't something coming up.
            (index: index, day: day, on: WeekStrip.events(events, on: day, calendar: calendar).filter(\.takesTime))
        }
        guard let next = week.first(where: { !$0.on.isEmpty }) else { return nil }
        let isTomorrow = next.index == 1
        kind = isTomorrow ? .tomorrow : .comingUp
        day = next.day
        self.events = Array(next.on.prefix(isTomorrow ? Self.most : 1))
        total = next.on.count
    }
}

/// How the tiles in Around the house sit: as many to a row as fit, and one alone, or a last one left
/// over, across the whole width.
public enum HomeTiles {
    /// How many fit side by side, each at least `minimum` wide. Never none.
    public static func columns(width: Double, minimum: Double, spacing: Double) -> Int {
        guard width.isFinite, width > 0, minimum > 0 else { return 1 }
        return max(1, Int((width + spacing) / (minimum + spacing)))
    }

    /// How many tiles each row has, from the top.
    public static func rows(_ count: Int, columns: Int) -> [Int] {
        guard count > 0 else { return [] }
        let columns = max(1, columns)
        return stride(from: 0, to: count, by: columns).map { min(columns, count - $0) }
    }

    /// How wide each tile of a row is.
    public static func width(inRowOf tiles: Int, columns: Int, total: Double, spacing: Double) -> Double {
        guard tiles > 1, columns > 1 else { return max(0, total) }
        return max(0, (total - spacing * Double(columns - 1)) / Double(columns))
    }
}

/// The button that opens the conversation, at the foot of home, the Board and To do.
public enum ConversationButton {
    /// What VoiceOver says. The count is only a number on the button, so the words say what it counts.
    public static func label(started: Bool, waiting: Int, assistant name: String, isPrivate: Bool = false) -> String {
        let opens = isPrivate ? "Open the private chat" : started ? "Open the conversation" : "Type to \(name)"
        guard waiting > 0 else { return opens }
        return "\(opens). \(waiting) \(waiting == 1 ? "change" : "changes") waiting for you"
    }
}
