import Foundation

/// How much of the family's day may show outside Inglenook's own lock: in the morning
/// notification, on the widget, and when Siri reads the briefing. Starts off.
public enum BriefingLevel: String, Codable, Sendable, CaseIterable {
    /// Nothing sits outside the lock.
    case off
    /// Counts only, such as "3 events, 1 clash". No titles or names.
    case summary
    /// Titles, times and names.
    case details

    public var label: String {
        switch self {
        case .off: "Off"
        case .summary: "Counts only"
        case .details: "Titles, times and names"
        }
    }
}

/// The user's choice, kept in the vault.
public struct BriefingSettings: Codable, Sendable, Hashable {
    public var level: BriefingLevel
    public var hour: Int
    public var minute: Int

    public init(level: BriefingLevel = .off, hour: Int = 7, minute: Int = 0) {
        self.level = level
        self.hour = min(max(hour, 0), 23)
        self.minute = min(max(minute, 0), 59)
    }

    public static let off = BriefingSettings()
}

/// The only Inglenook data kept outside the encrypted vault, so the widget and Siri can work
/// while Inglenook is locked. It holds no events. At `.summary` it holds no names either.
public struct LockScreenSettings: Codable, Sendable, Equatable {
    public var level: BriefingLevel
    public var hour: Int
    public var minute: Int
    /// Calendar identifier to person. Real names at `.details`; opaque numbers at `.summary`,
    /// which is enough to count clashes without saying whose they are.
    public var personTags: [String: String]
    /// Whether Reminders are switched on in Inglenook, so Siri may say what's left to do.
    public var remindersReadable: Bool
    /// Present only while new-clash nudges are on, for the background check: the opaque keys
    /// of clashes already seen, and the nudges it scheduled. No titles, names or times in the clear.
    public var clashNudges: NudgeHistory?
    /// The check-ins due over the next few days, so the widget and Siri can mark one done without
    /// the vault. A random id, the day and the first ask's time; the question only at `.details`.
    /// Nil when there are none.
    public var checkIns: [LockScreenCheckIn]?
    /// Leave-by times worked out in the app while it was unlocked, for events with a place in the
    /// next day, so Siri's briefing can say them. Hashed keys of each event's id and start, and the
    /// time: no title, place or travel time. Nil when there are none or Travel times is off.
    public var leaveBy: [String: Date]?
    /// The week names, so the widget can say "Week B". Only at `.details`, since a name such as
    /// "With Dad" is a title. Nil at `.summary` and while week names are off.
    public var weekCycle: WeekCycle?
    /// The next few days' meals, each person's under their name, so the widget can show them with
    /// the shared mark. Only at `.details`, since a meal's name is a title. Nil when none are planned.
    public var meals: LockScreenMeals?
    /// The calendars hidden in Inglenook (`HiddenCalendars`), each with the calendar kept in its
    /// place, so the widget, Siri and the background nudges leave them out as Today does. Calendar
    /// identifiers only, never a name or an event (Michael's decision, 26 Dec 2026). Nil when none.
    public var hiddenCalendars: [String: String]?

    public init(level: BriefingLevel = .off, hour: Int = 7, minute: Int = 0, personTags: [String: String] = [:],
                remindersReadable: Bool = false, clashNudges: NudgeHistory? = nil, checkIns: [LockScreenCheckIn]? = nil,
                leaveBy: [String: Date]? = nil, weekCycle: WeekCycle? = nil, meals: LockScreenMeals? = nil,
                hiddenCalendars: [String: String]? = nil) {
        self.meals = meals
        self.hiddenCalendars = hiddenCalendars?.isEmpty == false ? hiddenCalendars : nil
        self.leaveBy = leaveBy
        self.weekCycle = weekCycle
        self.level = level
        self.hour = hour
        self.minute = minute
        self.personTags = personTags
        self.remindersReadable = remindersReadable
        self.clashNudges = clashNudges
        self.checkIns = checkIns
    }

    // A file saved before `remindersReadable` existed still loads, with reminders kept private.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        level = try c.decode(BriefingLevel.self, forKey: .level)
        hour = try c.decode(Int.self, forKey: .hour)
        minute = try c.decode(Int.self, forKey: .minute)
        personTags = try c.decode([String: String].self, forKey: .personTags)
        remindersReadable = try c.decodeIfPresent(Bool.self, forKey: .remindersReadable) ?? false
        clashNudges = try c.decodeIfPresent(NudgeHistory.self, forKey: .clashNudges)
        checkIns = try c.decodeIfPresent([LockScreenCheckIn].self, forKey: .checkIns)
        leaveBy = try? c.decodeIfPresent([String: Date].self, forKey: .leaveBy)
        weekCycle = try? c.decodeIfPresent(WeekCycle.self, forKey: .weekCycle)
        meals = try? c.decodeIfPresent(LockScreenMeals.self, forKey: .meals)
        hiddenCalendars = try? c.decodeIfPresent([String: String].self, forKey: .hiddenCalendars)
    }

    public static let off = LockScreenSettings()

    /// The calendars to leave out when reading events while locked: the same choice the app reads
    /// with, so the widget, Siri and nudges show what Today shows.
    public var hidden: [String: String] { hiddenCalendars ?? [:] }

    /// Cuts the vault's settings down to what this level allows outside the lock.
    /// With Calendars switched off in Inglenook, the result is always off.
    public static func make(briefing: BriefingSettings, calendarReadable: Bool, personTags: [String: String],
                            remindersReadable: Bool = false, clashNudges: NudgeHistory? = nil,
                            weekCycle: WeekCycle = .off, hiddenCalendars: [String: String] = [:]) -> LockScreenSettings {
        guard calendarReadable else { return .off }
        let tags: [String: String]
        switch briefing.level {
        case .off:
            return .off
        case .summary:
            let names = Array(Set(personTags.values)).sorted()
            var numbers: [String: String] = [:]
            for (index, name) in names.enumerated() { numbers[name] = String(index + 1) }
            tags = personTags.mapValues { numbers[$0] ?? "0" }
        case .details:
            tags = personTags
        }
        // A week's name is a title, so it goes outside the lock only at `.details`.
        let cycle = briefing.level == .details && weekCycle.on ? weekCycle : nil
        // Calendar identifiers only, at either level: they say which calendars, never what is in them.
        return LockScreenSettings(level: briefing.level, hour: briefing.hour, minute: briefing.minute, personTags: tags,
                                  remindersReadable: remindersReadable, clashNudges: clashNudges, weekCycle: cycle,
                                  hiddenCalendars: hiddenCalendars)
    }
}

/// One day's briefing as text: a title and a few lines.
public struct Briefing: Sendable, Equatable {
    public var title: String
    public var lines: [String]

    public init(title: String, lines: [String]) {
        self.title = title
        self.lines = lines
    }

    public var body: String { lines.joined(separator: "\n") }

    /// For Siri to read out.
    public var spoken: String { ([title] + lines).joined(separator: ". ") + "." }
}

public enum BriefingBuilder {
    public static let maxEventLines = 6
    public static let maxClashLines = 2
    public static let maxTitleLength = 60

    /// The briefing for `day`, or nil when the level is off. Plain code, no AI.
    /// - Parameter leaveBy: leave-by times by event id, worked out by the app from Travel times.
    /// - Parameter weekCycle: adds "It's Week B" at `.details` while week names are on.
    /// - Parameter calendarsReadable: false when iOS has taken calendar access away. The events are
    ///   then empty because they weren't read, so the briefing says so and never "Nothing on".
    public static func build(for day: Date, events: [FamilyEvent], level: BriefingLevel, calendar: Calendar,
                             leaveBy: [String: Date] = [:], weekCycle: WeekCycle? = nil,
                             calendarsReadable: Bool = true) -> Briefing? {
        guard level != .off else { return nil }
        let start = calendar.startOfDay(for: day)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return nil }

        let todays = events
            .filter { $0.start < end && $0.end > start }
            .sorted { ($0.isAllDay ? 0 : 1, $0.start, $0.id) < ($1.isAllDay ? 0 : 1, $1.start, $1.id) }
        let clashes = ClashDetector.clashes(in: todays)
        // A time to leave that has already gone isn't worth saying.
        let leaveBy = leaveBy.filter { $0.value >= day }

        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "EEEE d MMMM"
        let title = formatter.string(from: start)

        // A week's name is a title, so it is said only at `.details`.
        var lines: [String] = []
        if level == .details, let name = weekCycle?.nameIfOn(on: start, calendar: calendar) {
            lines.append("It's \(name)")
        }

        guard calendarsReadable else { return Briefing(title: title, lines: lines + [unreadableLine]) }
        guard !todays.isEmpty else { return Briefing(title: title, lines: lines + ["Nothing on."]) }

        switch level {
        case .off:
            return nil
        case .summary:
            var line = todays.count == 1 ? "1 event" : "\(todays.count) events"
            if let first = todays.first(where: { !$0.isAllDay && $0.start >= start }) {
                line += ", the first at \(time(first.start, calendar))"
            }
            lines.append(line)
            if !clashes.isEmpty { lines.append(clashes.count == 1 ? "1 clash" : "\(clashes.count) clashes") }
            // The soonest only, with no title or place.
            if let leave = todays.compactMap({ leaveBy[$0.id] }).min() {
                lines.append(LeaveByPlanner.label(leave, calendar: calendar))
            }
        case .details:
            for event in todays.prefix(maxEventLines) {
                let when: String
                if event.isAllDay {
                    when = "All day"
                } else if event.start < start {
                    when = "Until \(time(event.end, calendar))"
                } else {
                    when = time(event.start, calendar)
                }
                var line = "\(when) \(short(event.title))"
                if !event.people.isEmpty { line += " (\(EventRowStyle.list(event.people.map(short))))" }
                if let leave = leaveBy[event.id] { line += ", " + LeaveByPlanner.label(leave, calendar: calendar).lowercased() }
                lines.append(line)
            }
            if todays.count > maxEventLines { lines.append("and \(todays.count - maxEventLines) more") }
            for clash in clashes.prefix(maxClashLines) {
                lines.append("Clash: \(short(clash.person)) has \(short(clash.first.title)) and \(short(clash.second.title)) at the same time")
            }
        }
        return Briefing(title: title, lines: lines)
    }

    /// Said in place of the day when the calendars couldn't be read. Not read is not free.
    public static let unreadableLine = "Inglenook can't read your calendars, so it can't say what's on. Allow it in the Settings app."

    static func time(_ date: Date, _ calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let hour = parts.hour ?? 0, minute = parts.minute ?? 0
        return (hour < 10 ? "0" : "") + String(hour) + ":" + (minute < 10 ? "0" : "") + String(minute)
    }

    /// One line, capped, so a long or multi-line calendar title can't flood a notification.
    static func short(_ text: String) -> String {
        let oneLine = text.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return oneLine.count > maxTitleLength ? String(oneLine.prefix(maxTitleLength - 1)) + "…" : oneLine
    }
}
