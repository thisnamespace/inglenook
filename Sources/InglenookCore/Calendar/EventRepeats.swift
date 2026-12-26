import Foundation

// Repeats, alerts and the series question for events (26 Dec 2026). The kinds of repeat are the
// ones a chore offers, so the event and reminder forms read the same, and a brain is offered the
// same five words. Anything else is refused, never guessed.

/// How an event repeats, on the event form and in a brain's `calendar.create` or `calendar.update`.
public struct EventRepeat: Codable, Sendable, Hashable {
    /// `.never` for a one-off. `.other` is a rule Inglenook doesn't offer, such as "the first Monday
    /// of the month": it is shown as "Repeats" and kept, never picked or written.
    public var kind: ReminderRepeat
    /// The last day it happens, as a day: any time on that day. Nil repeats with no end, and always
    /// for `.never`.
    public var until: Date?

    public init(_ kind: ReminderRepeat, until: Date? = nil) {
        self.kind = kind
        self.until = kind == .never ? nil : until
    }

    public static let never = EventRepeat(.never)

    public var repeats: Bool { kind != .never }

    /// "Every week", or "Every week until 30 June 2027".
    public func label(calendar: Calendar = .current) -> String {
        guard let until, repeats else { return kind.label }
        return "\(kind.label) until \(Self.day(until, calendar: calendar))"
    }

    /// The same in a sentence: "every week", "every 2 weeks until 30 June 2027".
    public func sentence(calendar: Calendar = .current) -> String {
        let label = label(calendar: calendar)
        return label.prefix(1).lowercased() + label.dropFirst()
    }

    /// The moment EventKit's repeat end takes: the last second of the `until` day, so the
    /// occurrence that day still happens. Nil with no end.
    public func endMoment(calendar: Calendar = .current) -> Date? {
        guard let until, repeats else { return nil }
        let day = calendar.startOfDay(for: until)
        return calendar.date(byAdding: DateComponents(day: 1, second: -1), to: day)
    }

    // MARK: From a brain

    /// The argument names, as the brain is told them.
    public static let argument = "repeats"
    public static let untilArgument = "repeatsUntil"

    /// The words a brain may use, in the order it is told them.
    public static let offered: [ReminderRepeat] = [.daily, .weekly, .fortnightly, .monthly, .yearly]

    /// The repeat a brain's `calendar.create` or `calendar.update` asks for. Nil when it asks for
    /// none. Anything Inglenook doesn't offer is refused with a sentence that says why, so nothing
    /// is added or changed on a guess.
    /// - Parameters:
    ///   - start: the event's first day, or nil when the brain gave no start (a change that keeps it).
    ///   - updating: a change may also say "never", to stop it repeating from that day on.
    public static func proposed(_ arguments: [String: String], start: Date?, updating: Bool,
                                calendar: Calendar = .current) -> Result<EventRepeat?, EventRepeatRefusal> {
        let word = (arguments[argument] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let untilText = (arguments[untilArgument] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if word.isEmpty {
            guard untilText.isEmpty else {
                return .failure(EventRepeatRefusal("The brain gave a day for the repeats to end, but no repeat, so nothing was changed."))
            }
            return .success(nil)
        }
        let kind: ReminderRepeat
        switch word {
        case "daily": kind = .daily
        case "weekly": kind = .weekly
        case "fortnightly": kind = .fortnightly
        case "monthly": kind = .monthly
        case "yearly": kind = .yearly
        case "never" where updating: kind = .never
        default:
            let quoted = "\u{201C}\(oneLine(word))\u{201D}"
            return .failure(EventRepeatRefusal(
                "Inglenook can repeat an event daily, weekly, fortnightly, monthly or yearly. The brain asked for \(quoted), which isn't one of those, so nothing was changed."))
        }
        guard !untilText.isEmpty else { return .success(EventRepeat(kind)) }
        guard kind != .never else {
            return .failure(EventRepeatRefusal("The brain asked for an event to stop repeating and gave an end day as well, so nothing was changed."))
        }
        guard let until = day(from: untilText, calendar: calendar) else {
            return .failure(EventRepeatRefusal(
                "The brain gave \u{201C}\(oneLine(untilText))\u{201D} as the day the repeats end, which isn't a date written as 2027-06-30, so nothing was changed."))
        }
        if let start, calendar.startOfDay(for: until) < calendar.startOfDay(for: start) {
            return .failure(EventRepeatRefusal("The brain asked for the repeats to end before the event starts, so nothing was changed."))
        }
        return .success(EventRepeat(kind, until: until))
    }

    /// What every brain is told about the two arguments, under the list of actions.
    public static let rules = """
        To make an event repeat, give calendar.create a repeats argument of daily, weekly, fortnightly, monthly or
        yearly; leave it out for a one-off. repeatsUntil is the last day it repeats, written as 2027-06-30; leave
        it out for no end. calendar.update takes the same two, and repeats may also be never, to stop it repeating
        from that day on; a change to how an event repeats applies to that day and every later one. Inglenook
        repeats events in no other way: if the family asks for every other Tuesday, weekdays only, the first Monday
        of the month or any other pattern, say in your reply that Inglenook can't repeat an event that way, offer
        the nearest of the five, and propose nothing until they choose. Never guess an end day they didn't give.
        """

    /// "yyyy-MM-dd", read in `calendar`'s time zone. Nothing else.
    static func day(from text: String, calendar: Calendar) -> Date? {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard text.count == 10, parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              parts.allSatisfy({ $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }),
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              (1...12).contains(month), (1...31).contains(day) else { return nil }
        let components = DateComponents(year: year, month: month, day: day)
        guard let date = calendar.date(from: components),
              calendar.component(.day, from: date) == day, calendar.component(.month, from: date) == month else { return nil }
        return date
    }

    static func day(_ date: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "d MMMM yyyy"
        return formatter.string(from: date)
    }

    private static func oneLine(_ text: String) -> String {
        String(text.split(whereSeparator: \.isNewline).joined(separator: " ").prefix(40))
    }
}

/// Why a brain's repeat was refused. Its message is what the person reads.
public struct EventRepeatRefusal: Error, Equatable, Sendable, LocalizedError {
    public var message: String
    public var errorDescription: String? { message }

    public init(_ message: String) { self.message = message }
}

/// An alert before an event, as EventKit keeps one: seconds from the start, negative before it.
/// For an all-day event the start is midnight, so "the day before at 09:00" is 15 hours before.
/// An alert at a set time or for a place, made in Calendar, is not one of these and is never touched.
public struct EventAlert: Codable, Sendable, Hashable {
    public var offset: TimeInterval

    public init(offset: TimeInterval) { self.offset = offset }

    private static let minute: TimeInterval = 60
    private static let hour: TimeInterval = 3600
    private static let day: TimeInterval = 86_400

    /// The choices the form offers for a timed event, as Calendar offers them.
    public static let timedChoices: [EventAlert] = [0, -5, -10, -15, -30, -60, -120, -1440, -2880, -10_080]
        .map { EventAlert(offset: TimeInterval($0) * minute) }

    /// The choices for an all-day event: on the day or before it, each at 09:00.
    public static let allDayChoices: [EventAlert] = [9, -15, -39, -159]
        .map { EventAlert(offset: TimeInterval($0) * hour) }

    public static func choices(isAllDay: Bool) -> [EventAlert] { isAllDay ? allDayChoices : timedChoices }

    /// At most two, as Calendar has: Alert and Second alert.
    public static let most = 2

    /// "15 minutes before", "At the start", "The day before at 09:00". Any other offset, such as one
    /// set in Calendar, is still said in words.
    public func label(isAllDay: Bool) -> String {
        if isAllDay {
            let days = Int((offset / Self.day).rounded(.down))
            let time = offset - TimeInterval(days) * Self.day
            let clock = String(format: "%02d:%02d", Int(time / Self.hour), Int(time.truncatingRemainder(dividingBy: Self.hour) / Self.minute))
            switch days {
            case 0: return "On the day at \(clock)"
            case -1: return "The day before at \(clock)"
            case -7: return "A week before at \(clock)"
            case ..<0: return "\(-days) days before at \(clock)"
            default: return "\(days) \(days == 1 ? "day" : "days") after at \(clock)"
            }
        }
        if offset == 0 { return "At the start" }
        let before = offset < 0
        let minutes = Int(abs(offset) / Self.minute)
        let amount: String
        if minutes % 10_080 == 0 {
            amount = Self.count(minutes / 10_080, "week")
        } else if minutes % 1440 == 0 {
            amount = Self.count(minutes / 1440, "day")
        } else if minutes % 60 == 0 {
            amount = Self.count(minutes / 60, "hour")
        } else {
            amount = Self.count(minutes, "minute")
        }
        return "\(amount) \(before ? "before" : "after")"
    }

    private static func count(_ number: Int, _ unit: String) -> String {
        "\(number) \(unit)\(number == 1 ? "" : "s")"
    }

    /// Which of an event's alarms to take away and which alerts to add, so it ends with `wanted`.
    /// Only alarms set from the start are Inglenook's to change; one at a set time or for a place
    /// is kept. An alert already there is left, not made again.
    /// - Parameter alarms: the event's alarms as EventKit holds them (`ReminderAlarms.Alarm`).
    public static func plan(_ alarms: [ReminderAlarms.Alarm], to wanted: [EventAlert]) -> (remove: [Int], add: [EventAlert]) {
        var keep = Set<TimeInterval>()
        var remove: [Int] = []
        for (index, alarm) in alarms.enumerated() {
            guard alarm.date == nil, let offset = alarm.offset else { continue }
            if wanted.contains(EventAlert(offset: offset)), keep.insert(offset).inserted { continue }
            remove.append(index)
        }
        var add: [EventAlert] = []
        for alert in wanted where !keep.contains(alert.offset) && !add.contains(alert) { add.append(alert) }
        return (remove, add)
    }

    /// The alerts an event's alarms make, each once, in order: the ones set from the start.
    public static func reading(_ alarms: [ReminderAlarms.Alarm]) -> [EventAlert] {
        var seen: [EventAlert] = []
        for alarm in alarms where alarm.date == nil {
            guard let offset = alarm.offset else { continue }
            let alert = EventAlert(offset: offset)
            if !seen.contains(alert) { seen.append(alert) }
        }
        return seen
    }
}

/// Which days of a repeating event a change or a delete reaches: EventKit's `.thisEvent` or
/// `.futureEvents`. Always the person's own tap: the form, the card under "Waiting for you" or
/// the delete on Today asks, and a brain is never told about it.
public enum EventSpan: String, Codable, Sendable, CaseIterable {
    case thisEvent = "this"
    case futureEvents = "future"

    /// The argument the app sets on a brain's `calendar.update` or `calendar.delete` from the
    /// button tapped. It is not one the tool declares, so a brain's own is dropped unread
    /// (`ProposedAction.keepingDeclaredArguments`), and the tap's always replaces it.
    public static let argument = "span"

    /// What a save or a delete of one occurrence may offer, the plain one first. A one-off has only
    /// itself. A change to how a repeating event repeats can only be for this and later days: iOS
    /// can't give one day of a series a rule of its own.
    public static func choices(repeats: Bool, changesRepeat: Bool) -> [EventSpan] {
        guard repeats else { return [.thisEvent] }
        return changesRepeat ? [.futureEvents] : [.thisEvent, .futureEvents]
    }

    /// The choices for a brain's waiting change or delete. Anything else has none.
    public static func choices(for action: ProposedAction, repeats: Bool) -> [EventSpan] {
        switch action.tool {
        case "calendar.update":
            let changesRepeat = !(action.arguments[EventRepeat.argument] ?? "").trimmingCharacters(in: .whitespaces).isEmpty
            return choices(repeats: repeats, changesRepeat: changesRepeat)
        case "calendar.delete":
            return choices(repeats: repeats, changesRepeat: false)
        default:
            return []
        }
    }

    /// The span a tool's arguments carry, as the app set it. `.thisEvent` when there is none.
    public init(arguments: [String: String]) {
        self = EventSpan(rawValue: arguments[Self.argument] ?? "") ?? .thisEvent
    }

    /// The action with the span the person tapped, replacing any other.
    public func applied(to action: ProposedAction) -> ProposedAction {
        var copy = action
        copy.arguments[Self.argument] = rawValue
        return copy
    }

    /// The button: "Change only this one", "Delete this and later ones".
    public func title(deleting: Bool) -> String {
        switch (self, deleting) {
        case (.thisEvent, false): "Change only this one"
        case (.thisEvent, true): "Delete only this one"
        case (.futureEvents, false): "Change this and later ones"
        case (.futureEvents, true): "Delete this and later ones"
        }
    }

    /// Said under the question. Undo is not offered after this and later ones: iOS lets no app
    /// put the later days back into the series as they were, and a new series would be a copy.
    public static func question(deleting: Bool, changesRepeat: Bool) -> String {
        if deleting {
            return "This event repeats. Only this one can be added back with Undo; this and later ones can't."
        }
        return changesRepeat
            ? "This event repeats. A change to how it repeats is for this one and every later one."
            : "This event repeats. Change only this one, or this one and every later one?"
    }

    /// A refusal for a save that can't be done with this span: a new repeat on one day of a series.
    public static func refusal(span: EventSpan, repeats: Bool, changesRepeat: Bool, title: String) -> String? {
        guard repeats, changesRepeat, span == .thisEvent else { return nil }
        return "\(title) repeats, and how it repeats can only change for this and later ones. Nothing was changed."
    }
}
