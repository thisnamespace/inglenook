import Foundation

/// The part of the day Home is in. By day it shows the day and two other things, in the evening the day and one, and
/// once this person's phone has gone quiet (`EveningSettings`) only a line about tomorrow.
public enum HomeMoment: String, Sendable, CaseIterable {
    case day, evening, quiet

    /// Minutes after midnight. The evening starts here, or when it goes quiet if that is sooner.
    static let eveningFrom = 18 * 60
    /// Notifications stay quiet until 07:00, but whoever is up at five wants the day.
    static let morningFrom = 5 * 60

    public init(_ now: Date, evening: EveningSettings, calendar: Calendar) {
        let minutes = Self.minutes(now, calendar)
        if minutes < Self.morningFrom || minutes >= evening.quietFrom {
            self = .quiet
        } else {
            self = minutes >= Self.eveningFrom ? .evening : .day
        }
    }

    /// The most things beside the day.
    public var most: Int {
        switch self {
        case .day: 2
        case .evening: 1
        case .quiet: 0
        }
    }

    static func minutes(_ date: Date, _ calendar: Calendar) -> Int {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }
}

/// Home's one line once it is quiet: how the next day starts.
public struct HomeNight: Sendable, Equatable {
    /// "Tomorrow", or "Today" in the small hours, when the next day has begun.
    public let title: String
    public let line: String
    /// The start of the day it is about.
    public let day: Date

    /// - Parameter events: what Home holds for the week, or nil where the calendar can't be read: not read is not free.
    public init(events: [FamilyEvent]?, now: Date, calendar: Calendar) {
        let today = calendar.startOfDay(for: now)
        let hasBegun = HomeMoment.minutes(now, calendar) < HomeMoment.morningFrom
        let next = hasBegun ? today : calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let evening = calendar.date(byAdding: .day, value: -1, to: next) ?? now
        day = next
        title = hasBegun ? "Today" : "Tomorrow"
        if let events {
            line = TomorrowLine.text(evening: evening, events: events, level: .details, calendar: calendar) ?? "Nothing on. Sleep well."
        } else {
            line = "Everything here can wait until morning."
        }
    }
}

/// The one warm line under a day with nothing beside it, so that a quiet home doesn't look like an empty one.
public enum HomeQuiet {
    /// - Parameters:
    ///   - hasEvents: something was on today.
    ///   - isOver: nothing more is.
    ///   - somethingWaits: there is something to do under "more", so it isn't said that there is nothing.
    public static func line(hasEvents: Bool, isOver: Bool, somethingWaits: Bool, moment: HomeMoment) -> String {
        if somethingWaits { return "Nothing that can't wait." }
        if moment == .evening { return isOver ? "That's today done. The evening's yours." : "That's all there is this evening." }
        if !hasEvents { return "Nothing needs you. Enjoy it." }
        return isOver ? "That's today done." : "That's everything for today."
    }
}
