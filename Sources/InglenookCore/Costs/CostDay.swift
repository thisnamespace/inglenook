import Foundation

/// A day of a calendar month, and nothing finer. Days and months of spending are worked out on whole days
/// and never on hours, so a clock change makes none longer or shorter, and a day already counted keeps its
/// name when the phone moves to another time zone.
public struct CostDay: Sendable, Hashable, Comparable {
    /// Days since 1 January 1970.
    let number: Int

    init(number: Int) { self.number = number }

    /// The day it is by this calendar's clock, whatever kind of year that calendar counts in.
    public init(_ date: Date, calendar: Calendar) {
        var plain = Calendar(identifier: .gregorian)
        plain.timeZone = calendar.timeZone
        let parts = plain.dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year ?? 1970, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    /// A day past the end of its month is the month's last.
    init(year: Int, month: Int, day: Int) {
        number = Self.count(year: year, month: month, day: min(max(day, 1), Self.length(year: year, month: month)))
    }

    /// From "2026-12-30".
    public init?(key: String) {
        let parts = key.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              (1...12).contains(month), (1...Self.length(year: year, month: month)).contains(day) else { return nil }
        self.init(year: year, month: month, day: day)
    }

    /// "2026-12-30", which sorts as the days do.
    public var key: String {
        let day = parts
        return String(format: "%04d-%02d-%02d", day.year, day.month, day.day)
    }

    public static func < (left: CostDay, right: CostDay) -> Bool { left.number < right.number }

    public func adding(_ days: Int) -> CostDay { CostDay(number: number + days) }

    /// Whole days from this one to another.
    public func days(to other: CostDay) -> Int { other.number - number }

    /// "19 January".
    public var words: String { "\(parts.day) \(Self.months[parts.month - 1])" }

    /// "19 Jan", for under a bar.
    public var shortWords: String { "\(parts.day) \(Self.months[parts.month - 1].prefix(3))" }

    static let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]

    // MARK: Counting days

    static func length(year: Int, month: Int) -> Int {
        switch month {
        case 2: (year % 4 == 0 && year % 100 != 0) || year % 400 == 0 ? 29 : 28
        case 4, 6, 9, 11: 30
        default: 31
        }
    }

    /// Counted from 1 March, so that a leap day comes last in its year.
    private static func count(year: Int, month: Int, day: Int) -> Int {
        let year = month <= 2 ? year - 1 : year
        let era = (year >= 0 ? year : year - 399) / 400
        let ofEra = year - era * 400
        let ofYear = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        return era * 146_097 + ofEra * 365 + ofEra / 4 - ofEra / 100 + ofYear - 719_468
    }

    var parts: (year: Int, month: Int, day: Int) {
        let shifted = number + 719_468
        let era = (shifted >= 0 ? shifted : shifted - 146_096) / 146_097
        let ofEra = shifted - era * 146_097
        let year = (ofEra - ofEra / 1_460 + ofEra / 36_524 - ofEra / 146_096) / 365
        let ofYear = ofEra - (365 * year + year / 4 - year / 100)
        let fromMarch = (5 * ofYear + 2) / 153
        let month = fromMarch < 10 ? fromMarch + 3 : fromMarch - 9
        return (year + era * 400 + (month <= 2 ? 1 : 0), month, ofYear - (153 * fromMarch + 2) / 5 + 1)
    }
}

/// The month an amount is for: from the day credits renew to the day before the next.
public struct CostMonth: Sendable, Hashable {
    public let first: CostDay
    /// The first day of the next one.
    public let next: CostDay

    /// The month a day is in, when each starts on `startDay`. In a month without that day it starts on the last.
    public init(holding day: CostDay, startDay: Int) {
        let startDay = min(max(startDay, 1), 31)
        let year = day.parts.year, month = day.parts.month
        func start(_ offset: Int) -> CostDay {
            let index = year * 12 + month - 1 + offset
            return CostDay(year: index / 12, month: index % 12 + 1, day: startDay)
        }
        let begun = start(0) <= day
        first = begun ? start(0) : start(-1)
        next = begun ? start(1) : start(0)
    }

    public var length: Int { first.days(to: next) }

    /// The days left, with `day` as one of them.
    public func left(from day: CostDay) -> Int { max(day.days(to: next), 1) }
}
