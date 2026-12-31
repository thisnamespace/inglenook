import CoreLocation
import EventKit
import Foundation
import InglenookCore

// This folder is compiled into the app and the widget. Keep it to Foundation, EventKit and
// InglenookCore: no vault, no keys, no UI.

/// Reads events live from the device's calendars.
enum CalendarReader {
    static var allowed: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }

    /// The same event in several calendars comes back once, with each copy's calendar and person
    /// (`SameEvent`), so every screen, the widget, Siri and clash checks see it once.
    /// - Parameter hidden: calendars hidden in Inglenook, each with the calendar kept in its place.
    ///   The app passes the family's choice from the vault; the widget, Siri and the background
    ///   nudges pass the copy in `LockScreenSettings`, calendar identifiers only.
    /// - Parameter onlyMe: calendars nothing outside the lock may read from. Left out before copies are
    ///   merged, so an event that is also in a shared calendar still shows from there.
    static func events(store: EKEventStore, from start: Date, to end: Date, personTags: [String: String],
                       hidden: [String: String] = [:], leavingOut onlyMe: Set<String> = []) -> [FamilyEvent] {
        guard allowed else { return [] }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        return SameEvent.merge(read(store.events(matching: predicate), personTags: personTags).filter { !onlyMe.contains($0.calendarID) }, hidden: hidden)
    }

    /// The same, off the main thread: the store answers while the caller waits, so a big calendar would hold up the screen.
    /// Only plain values come back, and no EventKit object crosses to another thread.
    static func eventsAway(store: EKEventStore, from start: Date, to end: Date, personTags: [String: String],
                           hidden: [String: String]) async -> [FamilyEvent] {
        events(store: store, from: start, to: end, personTags: personTags, hidden: hidden)
    }

    /// Events as plain values, each on its own: not yet shown once.
    static func read(_ found: [EKEvent], personTags: [String: String]) -> [FamilyEvent] {
        found.map { event -> FamilyEvent in
            var item = FamilyEvent(
                id: reference(of: event),
                title: event.title ?? "Untitled",
                start: event.startDate,
                end: event.endDate,
                isAllDay: event.isAllDay,
                calendarID: event.calendar.calendarIdentifier,
                calendarTitle: event.calendar.title,
                location: event.location,
                notes: event.notes,
                person: personTags[event.calendar.calendarIdentifier],
                fromOthers: isFromOthers(event),
                place: place(of: event),
                calendarMayChange: mayChange(event.calendar))
            // Nobody is going: never a clash, never busy.
            item.cancelled = event.status == .canceled
            item.declined = event.attendees?.first(where: \.isCurrentUser)?.participantStatus == .declined
            return item
        }
    }

    /// Whether Inglenook may change or delete events in this calendar: not a read-only, subscribed
    /// or birthday one.
    static func mayChange(_ calendar: EKCalendar?) -> Bool {
        guard let calendar else { return false }
        return calendar.allowsContentModifications && !calendar.isSubscribed
            && calendar.type != .subscription && calendar.type != .birthday
    }

    /// The event's id with the day it happens, so a change or a delete reaches this occurrence of a
    /// repeating event and not the first one in the series. `occurrenceDate` stays the planned day
    /// when one day of a series is moved.
    static func reference(of event: EKEvent) -> String {
        EventOccurrenceRef(identifier: event.eventIdentifier ?? event.calendarItemIdentifier,
                           occurrence: event.occurrenceDate ?? event.startDate, isAllDay: event.isAllDay).token
    }

    /// The place's position, when it was picked from Maps. Read from the event on the device: no lookup.
    static func place(of event: EKEvent) -> GeoPoint? {
        guard let coordinate = event.structuredLocation?.geoLocation?.coordinate else { return nil }
        return GeoPoint(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }

    /// True for an invitation someone else organised, or an event in a calendar the family only
    /// subscribes to. Its title, place and notes are that person's words, so a brain shown one
    /// has its actions wait for a tap (rule 4). An event a family member added to a shared
    /// calendar has no organiser, and counts as the family's own.
    static func isFromOthers(_ event: EKEvent) -> Bool {
        if let organizer = event.organizer, !organizer.isCurrentUser { return true }
        guard let calendar = event.calendar else { return false }
        return calendar.isSubscribed || calendar.type == .subscription
    }
}

/// Reads reminders live from the device's Reminders. Never stored.
enum ReminderReader {
    static var allowed: Bool { EKEventStore.authorizationStatus(for: .reminder) == .fullAccess }

    /// Open reminders, and those ticked off since the start of today.
    static func current(store: EKEventStore, personTags: [String: String], now: Date = Date(),
                        leavingOut onlyMe: Set<String> = []) async -> [FamilyReminder] {
        guard allowed else { return [] }
        let today = Calendar.current.startOfDay(for: now)
        let open = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        let done = store.predicateForCompletedReminders(withCompletionDateStarting: today, ending: nil, calendars: nil)
        async let first = fetch(open, store: store, personTags: personTags)
        async let second = fetch(done, store: store, personTags: personTags)
        return (await first + second).filter { !onlyMe.contains($0.listID) }
    }

    private static func fetch(_ predicate: NSPredicate, store: EKEventStore, personTags: [String: String]) async -> [FamilyReminder] {
        await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { found in
                // Copied to plain values here, so no EventKit object crosses to another thread.
                let reminders = (found ?? []).prefix(500).map { reminder(from: $0, personTags: personTags) }
                continuation.resume(returning: Array(reminders))
            }
        }
    }

    static func reminder(from item: EKReminder, personTags: [String: String]) -> FamilyReminder {
        let parts = item.dueDateComponents
        return FamilyReminder(
            id: item.calendarItemIdentifier,
            title: item.title ?? "Untitled",
            due: parts.flatMap { Calendar.current.date(from: $0) },
            dueHasTime: parts?.hour != nil,
            listID: item.calendar.calendarIdentifier,
            listTitle: item.calendar.title,
            person: personTags[item.calendar.calendarIdentifier],
            repeats: repeatKind(of: item.recurrenceRules?.first),
            isDone: item.isCompleted,
            completed: item.completionDate,
            externalID: item.calendarItemExternalIdentifier)
    }

    static func repeatKind(of rule: EKRecurrenceRule?) -> ReminderRepeat {
        guard let rule else { return .never }
        // Anything narrower than "every N" is shown as "Repeats" and left as it is.
        let plain = (rule.daysOfTheWeek?.count ?? 0) <= 1 && (rule.daysOfTheMonth?.count ?? 0) <= 1
            && rule.setPositions == nil && rule.monthsOfTheYear == nil && rule.weeksOfTheYear == nil
        switch (rule.frequency, rule.interval) {
        case (.daily, 1): return .daily
        case (.weekly, 1) where plain: return .weekly
        case (.weekly, 2) where plain: return .fortnightly
        case (.monthly, 1) where plain: return .monthly
        case (.monthly, 3) where plain: return .quarterly
        case (.yearly, 1) where plain: return .yearly
        default: return .other
        }
    }
}

/// The one small file Inglenook keeps outside its encrypted vault, so the widget and Siri know
/// what they may show while Inglenook is locked, and which calendars Inglenook hides, by
/// identifier. It never holds events, and it is deleted whenever the briefing is off.
enum LockScreenStore {
    static let appGroup = "group.com.thisnamespace.inglenook"

    static var fileURL: URL {
        #if os(iOS)
        if let shared = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) {
            return shared.appendingPathComponent("lockscreen.json")
        }
        #endif
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("Inglenook", isDirectory: true).appendingPathComponent("lockscreen.json")
    }

    static func load() -> LockScreenSettings {
        guard let data = try? Data(contentsOf: fileURL),
              let settings = try? JSONDecoder().decode(LockScreenSettings.self, from: data) else { return .off }
        return settings
    }

    static func save(_ settings: LockScreenSettings) {
        let url = fileURL
        guard settings.level != .off else {
            try? FileManager.default.removeItem(at: url)
            return
        }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(settings) else { return }
        #if os(iOS)
        // Readable after the phone's first unlock, so the widget can refresh in the background.
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try? data.write(to: url, options: [.atomic])
        #endif
        // In no backup: it is for this phone's lock screen now, and goes when the briefing does.
        BackupExclusion.exclude(url)
    }
}

enum BriefingReader {
    /// Today's briefing at the level the user allowed outside the lock, or nil when it's off
    /// or iOS hasn't given calendar access.
    static func today(settings: LockScreenSettings, now: Date = Date()) -> Briefing? {
        guard settings.level != .off, CalendarReader.allowed else { return nil }
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: now)
        // Tomorrow's too, for a booked visit's line the day before (`BookedVisits`).
        let end = calendar.date(byAdding: .day, value: 2, to: start) ?? now
        // Each event in no one's calendar goes to whoever "Who is it for?" chose, as in the app.
        let events = settings.withOwners(CalendarReader.events(store: EKEventStore(), from: start, to: end, personTags: settings.personTags,
                                                               hidden: settings.hidden, leavingOut: settings.onlyMe))
        // Leave-by times the app worked out while unlocked, under hashed keys (rule 10).
        let leaveBy = LeaveByPlanner.times(fromLockScreen: settings.leaveBy, events: events)
        return BriefingBuilder.build(for: now, events: events, level: settings.level, calendar: calendar, leaveBy: leaveBy,
                                     weekCycle: settings.weekCycle, meals: settings.meals)
    }
}

extension BriefingReader {
    /// What's left to do, at the level the user allowed outside the lock. Nil when the briefing
    /// is off, Reminders are off in Inglenook, or iOS hasn't given access.
    static func leftToDo(settings: LockScreenSettings, now: Date = Date()) async -> Briefing? {
        guard settings.level != .off, settings.remindersReadable, ReminderReader.allowed else { return nil }
        let reminders = await ReminderReader.current(store: EKEventStore(), personTags: settings.personTags, now: now,
                                                     leavingOut: settings.onlyMe)
        return ToDoBriefingBuilder.build(now: now, reminders: reminders, level: settings.level, calendar: .current)
    }
}

/// What the widget needs for one refresh: today's and tomorrow's events, read once.
struct WidgetSnapshot {
    let events: [FamilyEvent]
    /// Calendar identifier to the colour the user gave that calendar in Apple's Calendar app.
    /// Empty at counts only, where no event is drawn.
    let colours: [String: CGColor]
}

extension BriefingReader {
    /// Nil when the briefing is off or iOS hasn't given calendar access.
    static func widgetSnapshot(settings: LockScreenSettings, now: Date = Date()) -> WidgetSnapshot? {
        guard settings.level != .off, CalendarReader.allowed else { return nil }
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: 2, to: start) ?? now
        let store = EKEventStore()
        // With "Who is it for?" applied, so a widget set to one person shows their events too.
        let events = settings.withOwners(CalendarReader.events(store: store, from: start, to: end, personTags: settings.personTags,
                                                               hidden: settings.hidden, leavingOut: settings.onlyMe))
        var colours: [String: CGColor] = [:]
        if settings.level == .details {
            for source in store.calendars(for: .event) {
                colours[source.calendarIdentifier] = source.cgColor
            }
        }
        return WidgetSnapshot(events: events, colours: colours)
    }
}
