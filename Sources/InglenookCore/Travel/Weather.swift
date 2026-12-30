import Foundation

/// A day's weather, as Apple Weather gave it: for the week, the Board and Today. Held in memory
/// only, for the family's area rather than where anyone is (Michael, 26 Dec 2026), but for the copy the
/// docked Board shows (`DockedForecast`).
public struct WeatherDay: Sendable, Hashable, Identifiable {
    /// The start of the day.
    public let date: Date
    /// Apple's symbol for it, such as "cloud.rain".
    public let symbol: String
    /// "Rain", "Mostly cloudy".
    public let words: String
    /// In whole degrees Celsius.
    public let high: Int
    public let low: Int
    /// From 0 to 100.
    public let rainChance: Int
    /// Hour by hour, where it was asked for. Empty otherwise.
    public var hours: [WeatherHour] = []
    public var id: Date { date }

    public init(date: Date, symbol: String, words: String, high: Double, low: Double, rainChance: Double) {
        self.date = date
        self.symbol = symbol
        self.words = words
        self.high = Int(high.rounded())
        self.low = Int(low.rounded())
        self.rainChance = Int((min(max(rainChance, 0), 1) * 100).rounded())
    }

    /// "8°, 70% rain". The chance is said from 30%: below that it is a dry day.
    public var short: String { "\(high)°" + (rainChance >= 30 ? ", \(rainChance)% rain" : "") }

    /// "Rain, 8° and 3° at night, 70% chance of rain."
    public var spoken: String {
        "\(words), \(high)° and \(low)° at night" + (rainChance >= 30 ? ", \(rainChance)% chance of rain" : "")
    }
}

public enum WeatherRules {
    /// Asked for again once it is this old.
    public static let goodFor: TimeInterval = 60 * 60

    /// The place a look-up is for: the family's area, to about a kilometre, never the house.
    public static func area(_ point: GeoPoint) -> GeoPoint {
        GeoPoint(latitude: (point.latitude * 100).rounded() / 100, longitude: (point.longitude * 100).rounded() / 100) ?? point
    }

    public static func isDue(last: Date?, now: Date) -> Bool {
        last.map { now.timeIntervalSince($0) >= goodFor || $0 > now } ?? true
    }

    public static func day(_ date: Date, in days: [WeatherDay], calendar: Calendar) -> WeatherDay? {
        days.first { calendar.isDate($0.date, inSameDayAs: date) }
    }
}
