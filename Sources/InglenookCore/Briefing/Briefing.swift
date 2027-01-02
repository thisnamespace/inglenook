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
    /// What is due next, for the bills widget: the days, and the titles only at `.details`. Never an
    /// amount (Michael's decision, 26 Dec 2026). Nil when nothing is due or Reminders are off.
    public var bills: [LockScreenBill]?
    /// Who an event in no one's calendar is for, chosen under "Who is it for?" (`EventOwners`): the
    /// event's key to the person, as `personTags` holds them. Real names at `.details`, the same
    /// opaque numbers as `personTags` at `.summary`. Never a title or a time (Michael's yes to
    /// question 18, 26 Dec 2026). Nil when none.
    public var eventOwners: [String: String]?
    /// Calendars and lists that are Only me, so the widget, Siri and the background nudges leave them
    /// out altogether. Identifiers only, never a name (Michael's decision, 26 Dec 2026). Nil when none.
    public var privateCalendars: [String]?
    /// When this phone goes quiet and when the line about tomorrow comes, so the background check keeps to both
    /// (`EveningSettings`). Times and switches, as the briefing's own are, and never a word. Nil while they are as they start.
    public var evening: EveningSettings?
    /// Set only while the Board is up as a screen on an iPad (`DockedBoard`), so it comes back after a
    /// restart: when it was put up, whether it stays on without the charger and when it dims, and with Weather
    /// on the forecast, the area it is for as roughly as the user chose, and the requests made for it, for that
    /// screen alone (Michael's decisions, 30 Dec 2026). No words of the family's. The widget, notifications and Siri don't read it. The app's own copy never has it, so the first write after unlocking takes it out.
    public var docked: LockScreenDocked?
    /// Set only while Apple Watch is on: its two switches, and counts of what went while locked, for the Sent log
    /// (`WatchRules`). No words of the family's. Nil while it is off.
    public var watch: LockScreenWatch?
    /// Set only while the family's chat and its notice are on: this phone may say that there is a new message, in fixed
    /// words (`FamilyChatNotice`). A switch and nothing else. Nil while it is off.
    public var familyChat: Bool?
    /// What the morning message says besides the day, worded at this level, and how many changes wait for a yes, so the
    /// background check can set the mornings again (`DailyMessage`, Pip's decision, 2 Jan 2027). Never an amount. Nil when
    /// there is nothing.
    public var morning: LockScreenMorning?

    public init(level: BriefingLevel = .off, hour: Int = 7, minute: Int = 0, personTags: [String: String] = [:],
                remindersReadable: Bool = false, clashNudges: NudgeHistory? = nil, checkIns: [LockScreenCheckIn]? = nil,
                leaveBy: [String: Date]? = nil, weekCycle: WeekCycle? = nil, meals: LockScreenMeals? = nil,
                hiddenCalendars: [String: String]? = nil, bills: [LockScreenBill]? = nil,
                eventOwners: [String: String]? = nil,
                privateCalendars: Set<String> = []) {
        self.eventOwners = eventOwners?.isEmpty == false ? eventOwners : nil
        self.privateCalendars = privateCalendars.isEmpty ? nil : privateCalendars.sorted()
        self.bills = bills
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
        bills = try? c.decodeIfPresent([LockScreenBill].self, forKey: .bills)
        eventOwners = try? c.decodeIfPresent([String: String].self, forKey: .eventOwners)
        privateCalendars = try? c.decodeIfPresent([String].self, forKey: .privateCalendars)
        evening = try? c.decodeIfPresent(EveningSettings.self, forKey: .evening)
        docked = try? c.decodeIfPresent(LockScreenDocked.self, forKey: .docked)
        watch = try? c.decodeIfPresent(LockScreenWatch.self, forKey: .watch)
        familyChat = try? c.decodeIfPresent(Bool.self, forKey: .familyChat)
        morning = try? c.decodeIfPresent(LockScreenMorning.self, forKey: .morning)
    }

    public static let off = LockScreenSettings()

    /// The calendars to leave out when reading events while locked: the same choice the app reads
    /// with, so the widget, Siri and nudges show what Today shows.
    public var hidden: [String: String] { hiddenCalendars ?? [:] }

    /// The events read while locked, each one in no one's calendar given to the person chosen for
    /// it under "Who is it for?", as the app does with the vault's choices.
    public func withOwners(_ events: [FamilyEvent]) -> [FamilyEvent] {
        guard let owners = eventOwners, !owners.isEmpty else { return events }
        return EventOwners.applied(to: events) { EventOwners.name(for: $0, in: owners) }
    }

    /// The calendars and lists nothing outside the lock may read from.
    public var onlyMe: Set<String> { Set(privateCalendars ?? []) }

    /// Cuts the vault's settings down to what this level allows outside the lock.
    /// With Calendars switched off in Inglenook, the result is always off.
    /// - Parameter eventOwners: `EventOwners.lockScreenNames`, kept under the same names or numbers
    ///   as `personTags`, so a clash is still one person's at `.summary`.
    public static func make(briefing: BriefingSettings, calendarReadable: Bool, personTags: [String: String],
                            remindersReadable: Bool = false, clashNudges: NudgeHistory? = nil,
                            weekCycle: WeekCycle = .off, hiddenCalendars: [String: String] = [:],
                            eventOwners: [String: String] = [:],
                            privateCalendars: Set<String> = []) -> LockScreenSettings {
        guard calendarReadable else { return .off }
        // Whose a private calendar is stays inside too.
        let personTags = personTags.filter { !privateCalendars.contains($0.key) }
        let tags: [String: String]
        let owners: [String: String]
        switch briefing.level {
        case .off:
            return .off
        case .summary:
            let names = Array(Set(personTags.values).union(eventOwners.values)).sorted()
            var numbers: [String: String] = [:]
            for (index, name) in names.enumerated() { numbers[name] = String(index + 1) }
            tags = personTags.mapValues { numbers[$0] ?? "0" }
            owners = eventOwners.mapValues { numbers[$0] ?? "0" }
        case .details:
            tags = personTags
            owners = eventOwners
        }
        // A week's name is a title, so it goes outside the lock only at `.details`.
        let cycle = briefing.level == .details && weekCycle.on ? weekCycle : nil
        // Calendar identifiers only, at either level: they say which calendars, never what is in them.
        return LockScreenSettings(level: briefing.level, hour: briefing.hour, minute: briefing.minute, personTags: tags,
                                  remindersReadable: remindersReadable, clashNudges: clashNudges, weekCycle: cycle,
                                  hiddenCalendars: hiddenCalendars, eventOwners: owners, privateCalendars: privateCalendars)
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
    /// - Parameter chores: the reminders read for the briefing, of which the open chores due by the
    ///   end of the day are said. Nil when Reminders are off in Inglenook, so nothing is said of them.
    /// - Parameter remindersReadable: false when iOS has taken reminder access away, so the briefing
    ///   says it can't read them rather than leaving chores out as if none were due.
    /// - Parameter meals: the meals that may sit outside the lock, for the evening's meal.
    /// - Parameter readAt: when the events and reminders were read. With `shownAt`, the moment the
    ///   briefing is shown, a briefing made from what was read long before says so (`isOld`).
    /// - Parameter occasions: events up to three weeks ahead, for the one morning that is early enough to act on one
    ///   (`Occasions`).
    public static func build(for day: Date, events: [FamilyEvent], level: BriefingLevel, calendar: Calendar,
                             leaveBy: [String: Date] = [:], weekCycle: WeekCycle? = nil,
                             calendarsReadable: Bool = true, chores: [FamilyReminder]? = nil,
                             remindersReadable: Bool = true, meals: LockScreenMeals? = nil,
                             readAt: Date? = nil, shownAt: Date? = nil, occasions: [FamilyEvent] = [],
                             birthdayCalendarIDs: Set<String> = []) -> Briefing? {
        guard level != .off else { return nil }
        let start = calendar.startOfDay(for: day)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return nil }

        let todays = events
            .filter { $0.start < end && $0.end > start }
            .sorted { ($0.isAllDay ? 0 : 1, $0.start, $0.id) < ($1.isAllDay ? 0 : 1, $1.start, $1.id) }
        let clashes = ClashDetector.clashes(in: todays)
        // A time to leave that has already gone isn't worth saying.
        let leaveBy = leaveBy.filter { $0.value >= day }

        let title = dayTitle(start, calendar: calendar)

        // A week's name is a title, so it is said only at `.details`.
        var lines: [String] = []
        if level == .details, let name = weekCycle?.nameIfOn(on: start, calendar: calendar) {
            lines.append("It's \(name)")
        }

        // Said after the day's events: chores due and the evening's meal.
        var extras = choreLines(chores, readable: remindersReadable, day: start, end: end, level: level, calendar: calendar)
        if let meal = mealLine(meals, day: start, level: level, calendar: calendar) { extras.append(meal) }
        // First, since it can't wait: what today's events ask for, from the lines in their notes (`EventLines`).
        if let ready = DayLines.ready(todays, level: level, calendar: calendar) { extras.insert(ready, at: 0) }
        // Last: a visit booked for tomorrow, with its time and where that came from.
        if let visit = BookedVisits.outside(events, tomorrow: end, level: level, calendar: calendar) { extras.append(visit) }
        if let occasion = Occasions.outside(on: start, events: occasions, birthdayCalendarIDs: birthdayCalendarIDs, level: level, calendar: calendar) {
            extras.append(occasion)
        }
        // Read long before it is shown: say when, so an old list isn't taken for today's.
        let oldRead = isOld(readAt: readAt, shownAt: shownAt) ? readAt : nil
        let after = extras + (oldRead.map { [asOfLine($0, calendar: calendar)] } ?? [])

        guard calendarsReadable else { return Briefing(title: title, lines: lines + [unreadableLine] + after) }
        // Nothing read long ago is not nothing on now.
        guard !todays.isEmpty else {
            let nothing = oldRead.map { nothingWhenReadLine($0, calendar: calendar) } ?? "Nothing on."
            return Briefing(title: title, lines: lines + [nothing] + extras)
        }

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
                // This day's part of it: "Until 10:00" on the last day of one that began earlier,
                // "All day" on a day it covers, never a start on another day.
                let when = EventDayTime.between(start, end, for: event).words(range: false) { time($0, calendar) }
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
        return Briefing(title: title, lines: lines + after)
    }

    /// "Monday 11 January".
    static func dayTitle(_ day: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "EEEE d MMMM"
        return formatter.string(from: day)
    }

    /// A briefing shown this long after its events were read says when they were read.
    public static let oldAfter: TimeInterval = 12 * 60 * 60
    public static let maxChoreLines = 3

    /// Said in place of the chores when Reminders are on in Inglenook but iOS won't let it read them.
    public static let remindersUnreadableLine = "Inglenook can't read your reminders, so it can't say which chores are due."

    /// True when what the briefing is made from was read more than `oldAfter` before it is shown.
    public static func isOld(readAt: Date?, shownAt: Date?) -> Bool {
        guard let readAt, let shownAt else { return false }
        return shownAt.timeIntervalSince(readAt) > oldAfter
    }

    /// The open chores due by the end of the day, overdue ones included. Counts only at `.summary`.
    static func choreLines(_ chores: [FamilyReminder]?, readable: Bool, day start: Date, end: Date, level: BriefingLevel,
                           calendar: Calendar) -> [String] {
        guard let chores else { return [] }
        guard readable else { return [remindersUnreadableLine] }
        let due = chores
            .filter { $0.isChore && !$0.isDone && ($0.due.map { $0 < end } ?? false) }
            .sorted { ($0.due ?? end, $0.title.lowercased(), $0.id) < ($1.due ?? end, $1.title.lowercased(), $1.id) }
        guard !due.isEmpty else { return [] }
        switch level {
        case .off:
            return []
        case .summary:
            return [due.count == 1 ? "1 chore due" : "\(due.count) chores due"]
        case .details:
            var names = due.prefix(maxChoreLines).map { chore in
                var name = short(chore.title)
                if let person = chore.person, !person.isEmpty { name += " (\(short(person)))" }
                return name
            }
            if due.count > maxChoreLines { names.append("and \(due.count - maxChoreLines) more") }
            return ["Chores due: " + names.joined(separator: ", ")]
        }
    }

    /// The evening's meal at `.details`: the whole family's dinner, or this device's person's. At
    /// `.summary` only how many meals are planned that day, with no names (rule 10).
    static func mealLine(_ meals: LockScreenMeals?, day: Date, level: BriefingLevel, calendar: Calendar) -> String? {
        guard let meals else { return nil }
        let stamp = MealDay.stamp(day, calendar: calendar)
        switch level {
        case .off:
            return nil
        case .summary:
            return WidgetMeals.countLine(meals, now: day, calendar: calendar)
        case .details:
            let dinners = meals.items.filter { $0.day == stamp && $0.slot == .dinner }
            let mine = meals.person.map(MealText.folded)
            guard let dinner = dinners.first(where: { $0.person == nil })
                    ?? dinners.first(where: { $0.person.map(MealText.folded) == mine && mine != nil }) else { return nil }
            return "Tonight's meal: \(short(dinner.title))"
        }
    }

    static func whenRead(_ date: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "EEEE d MMMM"
        return "\(formatter.string(from: date)) at \(time(date, calendar))"
    }

    static func asOfLine(_ readAt: Date, calendar: Calendar) -> String {
        "From what Inglenook last read, on \(whenRead(readAt, calendar: calendar)). Open Inglenook to see any changes."
    }

    static func nothingWhenReadLine(_ readAt: Date, calendar: Calendar) -> String {
        "Nothing was on when Inglenook last read your calendars, on \(whenRead(readAt, calendar: calendar)). Open Inglenook to check."
    }

    /// Said in place of the day when the calendars couldn't be read. Not read is not free.
    public static let unreadableLine = "Inglenook can't read your calendars, so it can't say what's on. Allow it in the Settings app."

    static func time(_ date: Date, _ calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let hour = parts.hour ?? 0, minute = parts.minute ?? 0
        return (hour < 10 ? "0" : "") + String(hour) + ":" + (minute < 10 ? "0" : "") + String(minute)
    }

    /// One line, capped, so a long or multi-line calendar title can't flood a notification. What
    /// never goes outside Inglenook is taken out first (`NeverOutside.title`): a security code, an amount.
    static func short(_ text: String) -> String {
        let oneLine = NeverOutside.title(text).split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return oneLine.count > maxTitleLength ? String(oneLine.prefix(maxTitleLength - 1)) + "…" : oneLine
    }
}
