import Foundation

/// An hour of the forecast, for the one line at the top of Home. Read live from the same look-up as the day's, in
/// memory only.
public struct WeatherHour: Sendable, Hashable {
    /// When the hour starts.
    public let start: Date
    /// In whole degrees Celsius.
    public let degrees: Int
    /// From 0 to 100.
    public let rainChance: Int

    public init(start: Date, degrees: Double, rainChance: Double) {
        self.start = start
        self.degrees = Int(degrees.rounded())
        self.rainChance = Int((min(max(rainChance, 0), 1) * 100).rounded())
    }
}

/// The weather in one plain line: "4°, and rain by nine. Coats."
public enum WeatherSentence {
    /// Rain is said from here: more likely than not.
    static let likely = 50
    /// Nobody plans round rain after this.
    static let lastHour = 21

    public static func line(_ day: WeatherDay, now: Date, calendar: Calendar) -> String {
        let hours = day.hours.filter { $0.start.addingTimeInterval(3_600) > now && calendar.component(.hour, from: $0.start) < lastHour
            && calendar.isDate($0.start, inSameDayAs: now) }.sorted { $0.start < $1.start }
        let degrees = hours.first?.degrees ?? day.high
        let sky: String, isWet: Bool
        if let first = hours.first {
            let rain = hours.firstIndex { $0.rainChance >= likely }
            isWet = rain != nil
            if rain == 0 {
                sky = hours.first { $0.rainChance < likely }.map { "and rain until \(hour($0.start, calendar))" } ?? "and rain all day"
            } else if let rain {
                sky = "and rain by \(hour(hours[rain].start, calendar))"
            } else {
                sky = calendar.component(.hour, from: first.start) < 12 ? "and dry all day" : "and dry"
            }
        } else {
            isWet = day.rainChance >= likely
            sky = isWet ? "and rain likely" : day.rainChance >= 30 ? "and maybe some rain" : "and \(day.words.prefix(1).lowercased() + day.words.dropFirst())"
        }
        let take = isWet || degrees <= 8 ? " Coats." : degrees >= 25 ? " Sun cream." : ""
        return "\(degrees)°, \(sky).\(take)"
    }

    private static let names = ["midnight", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "midday"]

    /// "nine", "midday", "four": which half of the day is clear from the hour it is.
    private static func hour(_ date: Date, _ calendar: Calendar) -> String {
        let hour = calendar.component(.hour, from: date)
        return names[hour <= 12 ? hour : hour - 12]
    }
}
