import Foundation

/// The part of the day Home is in. By day it shows the day and a few cards, in the evening the day and fewer, and once
/// this person's phone has gone quiet (`EveningSettings`) a line about tomorrow and its plan (`HomeNight`).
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

    /// The most cards beside the day.
    public var most: Int {
        switch self {
        case .day: 3
        case .evening: 2
        case .quiet: 0
        }
    }

    static func minutes(_ date: Date, _ calendar: Calendar) -> Int {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }
}

/// What the picture at the top of Home shows.
public enum HomeScene: String, Sendable, CaseIterable {
    case morning, day, evening, night

    /// Morning is until eleven.
    static let dayFrom = 11 * 60

    public init(_ moment: HomeMoment, now: Date, calendar: Calendar) {
        switch moment {
        case .quiet: self = .night
        case .evening: self = .evening
        case .day: self = HomeMoment.minutes(now, calendar) < Self.dayFrom ? .morning : .day
        }
    }

    /// Dark enough for light words, whether or not the phone is in dark mode.
    public var isDark: Bool { self == .evening || self == .night }
}

/// The one warm line under a day with little on it, so that a quiet Home doesn't look like an empty one.
public enum HomeQuiet {
    /// - Parameters:
    ///   - hasEvents: something was on today.
    ///   - isOver: nothing more is.
    ///   - hasCards: there is something beside the day.
    ///   - somethingWaits: there is something to do under "more", so it isn't said that there is nothing.
    public static func line(hasEvents: Bool, isOver: Bool, hasCards: Bool, somethingWaits: Bool, moment: HomeMoment) -> String? {
        switch moment {
        case .quiet: return nil
        case .evening:
            if somethingWaits { return hasCards ? nil : "Nothing that can't wait." }
            return hasCards ? "Nothing else tonight." : isOver ? "That's today done. The evening's yours." : "That's all there is this evening."
        case .day:
            if hasCards { return nil }
            if somethingWaits { return "Nothing that can't wait." }
            if !hasEvents { return "Nothing needs you. Enjoy it." }
            return isOver ? "That's today done." : "That's everything for today."
        }
    }
}
