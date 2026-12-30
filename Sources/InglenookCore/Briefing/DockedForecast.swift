import Foundation

/// The next days' weather, kept outside the vault only while the Board is up as a screen, and only for it:
/// never for the widget, a notification or Siri (Michael's decision, 30 Dec 2026). Each day's figures and
/// when they were fetched. Never a place, a position or anything that says where the forecast is for.
///
/// It is written as the Board goes up, from what the app had already fetched, and again each time the Board
/// asks for a new one (`DockedWeather`). Where the asking fails it says its age, and goes when it is a day old.
public struct DockedForecast: Codable, Sendable, Equatable {
    public struct Day: Codable, Sendable, Equatable {
        /// The day alone, "2026-12-08": no time, so not even a time zone.
        public var day: String
        public var symbol: String
        public var words: String
        public var high: Int
        public var low: Int
        public var rainChance: Int
    }

    public var fetched: Date
    public var days: [Day]

    /// Today, tomorrow and the day after, which is tomorrow once midnight has passed.
    public static let mostDays = 3
    /// The oldest a forecast may be and still show.
    public static let goodFor: TimeInterval = 24 * 60 * 60
    /// From here it says its age: a little over the hour between requests, so one that is about to be
    /// replaced doesn't.
    public static let ageAfter: TimeInterval = 90 * 60

    /// The copy to keep, or nil with Weather off, nothing outside the lock, nothing fetched or a forecast
    /// already too old to show.
    public static func make(weatherOn: Bool, level: BriefingLevel, days: [WeatherDay], fetched: Date?, now: Date,
                            calendar: Calendar) -> DockedForecast? {
        guard weatherOn, level != .off, let fetched, isGood(fetched, now: now) else { return nil }
        let today = calendar.startOfDay(for: now)
        let ahead = days.filter { $0.date >= today }.sorted { $0.date < $1.date }.prefix(mostDays)
        guard !ahead.isEmpty else { return nil }
        return DockedForecast(fetched: fetched, days: ahead.map {
            Day(day: MealDay.stamp($0.date, calendar: calendar), symbol: $0.symbol, words: $0.words, high: $0.high, low: $0.low,
                rainChance: $0.rainChance)
        })
    }

    /// A day's weather, or nil for a day it doesn't have or once it is a day old.
    public func weather(on date: Date, now: Date, calendar: Calendar) -> WeatherDay? {
        guard Self.isGood(fetched, now: now) else { return nil }
        let stamp = MealDay.stamp(date, calendar: calendar)
        return days.first { $0.day == stamp }.map {
            WeatherDay(date: calendar.startOfDay(for: date), symbol: $0.symbol, words: $0.words, high: Double($0.high), low: Double($0.low),
                       rainChance: Double($0.rainChance) / 100)
        }
    }

    /// "as of 08:00", or "as of 20:00 yesterday", once a newer one should have come.
    /// - Parameter time: how the screen writes a time.
    public func age(now: Date, calendar: Calendar, time: (Date) -> String) -> String? {
        guard now.timeIntervalSince(fetched) >= Self.ageAfter else { return nil }
        return "as of \(time(fetched))" + (calendar.isDate(fetched, inSameDayAs: now) ? "" : " yesterday")
    }

    /// The clock on screen is the start of its minute, so a forecast fetched in that minute is a little ahead
    /// of it. One further ahead was fetched before the clock was put back, and its age isn't known.
    private static func isGood(_ fetched: Date, now: Date) -> Bool {
        let age = now.timeIntervalSince(fetched)
        return age > -60 && age < goodFor
    }
}
