import Foundation

/// Which event, and which day of it. A repeating event has one identifier for every day it
/// happens, and EventKit's look-up by identifier returns the first day of the series, so an id on
/// its own can't say which day to change. The reference carries the occurrence date as well: the
/// day it was planned for, which stays the same when that one day is moved.
///
/// It travels as one string, `FamilyEvent.id`, so the brain, the Mac connector, the event form,
/// kept forms and undo all carry the date without knowing it is there:
/// `<identifier>#2027-01-14` for an all-day event, `<identifier>#2027-01-14T16:00:00Z` for a timed one.
/// A string with no date (saved before the date was added, or mangled by a brain) still reads, as
/// an identifier with no day, which `OccurrenceResolver` refuses for a repeating event.
public struct EventOccurrenceRef: Hashable, Sendable {
    public enum Day: Hashable, Sendable {
        /// A timed occurrence: the instant it was planned for.
        case instant(Date)
        /// An all-day occurrence: the calendar day, so a change of time zone can't shift it.
        case day(year: Int, month: Int, day: Int)
    }

    public var identifier: String
    public var day: Day?

    public init(identifier: String, day: Day?) {
        self.identifier = identifier
        self.day = day
    }

    /// From what EventKit says: the event's identifier, its `occurrenceDate`, and whether it is all day.
    /// All-day dates are read in `calendar`'s time zone, as EventKit gives them in the default one.
    public init(identifier: String, occurrence: Date, isAllDay: Bool, calendar: Calendar = .current) {
        self.identifier = identifier
        if isAllDay {
            let parts = calendar.dateComponents([.year, .month, .day], from: occurrence)
            day = .day(year: parts.year ?? 0, month: parts.month ?? 0, day: parts.day ?? 0)
        } else {
            day = .instant(Date(timeIntervalSince1970: occurrence.timeIntervalSince1970.rounded()))
        }
    }

    static let separator: Character = "#"

    /// Reads a token. Anything that isn't `<identifier>#<date>` is taken as a bare identifier.
    public init(token: String) {
        if let mark = token.lastIndex(of: Self.separator) {
            let identifier = String(token[..<mark])
            let suffix = String(token[token.index(after: mark)...])
            if !identifier.isEmpty, let day = Self.parse(suffix) {
                self.init(identifier: identifier, day: day)
                return
            }
        }
        self.init(identifier: token, day: nil)
    }

    public var token: String {
        guard let day else { return identifier }
        return identifier + String(Self.separator) + Self.format(day)
    }

    private static func format(_ day: Day) -> String {
        switch day {
        case .instant(let date):
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime]
            formatter.timeZone = TimeZone(identifier: "UTC")
            return formatter.string(from: date)
        case .day(let year, let month, let day):
            return String(format: "%04d-%02d-%02d", year, month, day)
        }
    }

    private static func parse(_ text: String) -> Day? {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        if text.count == 10, parts.count == 3, parts.allSatisfy({ $0.allSatisfy(\.isASCII) }),
           let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
           parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
           (1...12).contains(month), (1...31).contains(day) {
            return .day(year: year, month: month, day: day)
        }
        guard text.hasSuffix("Z"), text.contains("T") else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text).map { .instant($0) }
    }

    /// Whether an occurrence EventKit returned is this one: the same identifier and the same
    /// occurrence date (for all-day, the same calendar day in `calendar`'s time zone).
    public func matches(identifier other: String, occurrence: Date, calendar: Calendar = .current) -> Bool {
        guard other == identifier, let day else { return false }
        switch day {
        case .instant(let date):
            return abs(occurrence.timeIntervalSince(date)) < 1
        case .day(let year, let month, let dayOfMonth):
            let parts = calendar.dateComponents([.year, .month, .day], from: occurrence)
            return parts.year == year && parts.month == month && parts.day == dayOfMonth
        }
    }

    /// The moment to search around: the instant, or the start of the day in `calendar`.
    public func searchCentre(calendar: Calendar = .current) -> Date? {
        switch day {
        case .instant(let date): return date
        case .day(let year, let month, let day): return calendar.date(from: DateComponents(year: year, month: month, day: day))
        case nil: return nil
        }
    }
}

extension FamilyEvent {
    /// The identifier and occurrence date this event's `id` carries.
    public var occurrence: EventOccurrenceRef { EventOccurrenceRef(token: id) }
}

/// What the resolver needs to know of one occurrence, copied out of EventKit (or a fake calendar).
public struct OccurrenceFacts: Sendable, Hashable {
    public var identifier: String
    /// The day it was planned for. Stays the same when this one day is moved.
    public var occurrenceDate: Date
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    /// One of a series: it has a repeat rule, or it is a day of a series that was changed on its own.
    public var repeats: Bool
    public var calendarID: String
    public var title: String

    public init(identifier: String, occurrenceDate: Date, start: Date, end: Date, isAllDay: Bool,
                repeats: Bool, calendarID: String, title: String) {
        self.identifier = identifier
        self.occurrenceDate = occurrenceDate
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.repeats = repeats
        self.calendarID = calendarID
        self.title = title
    }
}

/// A calendar that can be searched for occurrences. `EKEventStore` in the app, a fake in tests.
public protocol OccurrenceStore {
    associatedtype Item
    /// The look-up by identifier alone. For a repeating event this is the series' first day, so the
    /// resolver uses it only to learn whether the event repeats, its calendar and its title.
    func firstOccurrence(withIdentifier identifier: String) -> Item?
    /// Every occurrence that overlaps the window, in one calendar or (with nil) in all of them.
    func occurrences(from start: Date, to end: Date, calendarID: String?) -> [Item]
    func facts(of item: Item) -> OccurrenceFacts
}

/// Why an occurrence wasn't found. Its message is what the person reads; nothing was changed.
public struct OccurrenceRefusal: Error, Equatable, Sendable, LocalizedError {
    public enum Reason: Equatable, Sendable { case gone, noDay, ambiguous }
    public var reason: Reason
    public var message: String
    public var errorDescription: String? { message }

    public init(reason: Reason, message: String) {
        self.reason = reason
        self.message = message
    }
}

/// Finds the exact occurrence a reference names, and never another day of the series.
public enum OccurrenceResolver {
    /// How far either side of the occurrence date the first search looks. A day moved further
    /// than this is found by the second, wider search.
    static let nearDays = 3
    /// The wider search, for a day that was moved a long way. EventKit searches at most four years.
    static let farDays = 400

    /// - Parameter title: the title the person saw, for the refusal; the series' own title otherwise.
    public static func resolve<S: OccurrenceStore>(_ ref: EventOccurrenceRef, in store: S, title: String? = nil,
                                                   calendar: Calendar = .current) -> Result<S.Item, OccurrenceRefusal> {
        let seed = store.firstOccurrence(withIdentifier: ref.identifier)
        let seedFacts = seed.map(store.facts(of:))
        let name = title ?? seedFacts?.title

        // A one-off event: its identifier names it, whatever day the reference carries.
        if let seed, let seedFacts, !seedFacts.repeats { return .success(seed) }

        guard let centre = ref.searchCentre(calendar: calendar) else {
            // An identifier with no day, for a repeating event: which day is unknown, so nothing is touched.
            if seed == nil { return .failure(gone(name, ref: ref, calendar: calendar)) }
            return .failure(OccurrenceRefusal(
                reason: .noDay,
                message: "Inglenook couldn't tell which day of \(name ?? "this event") was meant, so nothing was changed. Open it from Today and try again."))
        }

        for days in [nearDays, farDays] {
            let from = calendar.date(byAdding: .day, value: -days, to: centre) ?? centre
            let to = calendar.date(byAdding: .day, value: days + 1, to: centre) ?? centre
            let found = store.occurrences(from: from, to: to, calendarID: seedFacts?.calendarID).filter {
                let facts = store.facts(of: $0)
                return ref.matches(identifier: facts.identifier, occurrence: facts.occurrenceDate, calendar: calendar)
            }
            if found.count == 1, let only = found.first { return .success(only) }
            if found.count > 1 {
                return .failure(OccurrenceRefusal(
                    reason: .ambiguous,
                    message: "The calendar shows \(name ?? "this event") more than once on \(when(ref, calendar: calendar)), so nothing was changed."))
            }
        }
        return .failure(gone(name, ref: ref, calendar: calendar))
    }

    public static func gone(_ title: String?, ref: EventOccurrenceRef, calendar: Calendar = .current) -> OccurrenceRefusal {
        guard ref.day != nil else {
            return OccurrenceRefusal(reason: .gone, message: "\(title ?? "That event") is no longer in the calendar, so nothing was changed.")
        }
        return OccurrenceRefusal(
            reason: .gone,
            message: "This occurrence of \(title ?? "the event") on \(when(ref, calendar: calendar)) is no longer in the calendar, so nothing was changed.")
    }

    /// "Thursday 14 January", or "Thursday 14 January at 16:00".
    static func when(_ ref: EventOccurrenceRef, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_GB")
        switch ref.day {
        case .instant(let date):
            formatter.dateFormat = "EEEE d MMMM 'at' HH:mm"
            return formatter.string(from: date)
        case .day:
            formatter.dateFormat = "EEEE d MMMM"
            return ref.searchCentre(calendar: calendar).map(formatter.string(from:)) ?? "that day"
        case nil:
            return "that day"
        }
    }
}

/// New times for one occurrence, from a change a brain proposed or the form saved. A new start
/// with no new end keeps the occurrence as long as it was.
public enum OccurrenceChange {
    public static func times(start: Date, end: Date, isAllDay: Bool,
                             newStart: Date?, newEnd: Date?) -> (start: Date, end: Date) {
        var start = start
        var end = end
        if let newStart {
            let length = end.timeIntervalSince(start)
            start = newStart
            end = newStart.addingTimeInterval(isAllDay ? max(length, 0) : max(length, 60))
        }
        if let newEnd {
            end = isAllDay ? max(newEnd, start) : max(newEnd, start.addingTimeInterval(60))
        }
        return (start, end)
    }
}
