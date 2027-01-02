import CoreLocation
import EventKit
import Foundation
import InglenookCore

enum DeviceSourceError: LocalizedError {
    case notAllowed(String)
    case badArgument(String)
    case notFound
    case readOnly
    case remindersReadOnly
    case invalid(String)

    var errorDescription: String? {
        switch self {
        case .notAllowed(let what): "iOS hasn't given Inglenook access to \(what). You can change this in the Settings app."
        case .badArgument(let what): "The AI sent an unusable \(what)."
        case .notFound: "That item no longer exists."
        case .readOnly: "Calendars are set to Read only in Inglenook. Change it in Settings, Connections, to add events."
        case .remindersReadOnly: "Reminders aren't set to Read and write in Inglenook. Change it in Settings, Connections."
        case .invalid(let why): why
        }
    }
}

/// Calendars and reminders, read live from EventKit on the device. Nothing here is stored by Inglenook.
@MainActor
final class DeviceSources {
    let store = EKEventStore()

    var calendarAllowed: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }
    var remindersAllowed: Bool { EKEventStore.authorizationStatus(for: .reminder) == .fullAccess }

    /// The cover for the app switcher waits behind the prompt, if this brings one up (`PermissionPrompt`).
    func requestAccess(for id: ConnectorID) async -> Bool {
        do {
            switch id {
            case .calendar:
                return try await PermissionPrompt.shared.ask(willShow: EKEventStore.authorizationStatus(for: .event) == .notDetermined) {
                    try await store.requestFullAccessToEvents()
                }
            case .reminders:
                return try await PermissionPrompt.shared.ask(willShow: EKEventStore.authorizationStatus(for: .reminder) == .notDetermined) {
                    try await store.requestFullAccessToReminders()
                }
            default: return true
            }
        } catch {
            return false
        }
    }

    struct CalendarInfo: Identifiable, Hashable {
        let id: String
        let title: String
        let account: String
    }

    func calendars() -> [CalendarInfo] {
        var result: [CalendarInfo] = []
        if calendarAllowed {
            result += store.calendars(for: .event).map {
                CalendarInfo(id: $0.calendarIdentifier, title: $0.title, account: $0.source.title)
            }
        }
        if remindersAllowed {
            result += store.calendars(for: .reminder).map {
                CalendarInfo(id: $0.calendarIdentifier, title: "\($0.title) (reminders)", account: $0.source.title)
            }
        }
        return result.sorted { ($0.account, $0.title) < ($1.account, $1.title) }
    }

    /// The calendars, or the reminder lists, by their own titles, for naming whose each is.
    func calendars(for id: ConnectorID) -> [CalendarInfo] {
        let list: [EKCalendar]
        switch id {
        // The birthdays calendar is everyone's, so it isn't offered.
        case .calendar where calendarAllowed: list = store.calendars(for: .event).filter { $0.type != .birthday }
        case .reminders where remindersAllowed: list = store.calendars(for: .reminder)
        default: list = []
        }
        return list.map { CalendarInfo(id: $0.calendarIdentifier, title: $0.title, account: $0.source.title) }
            .sorted { ($0.account, $0.title) < ($1.account, $1.title) }
    }

    /// The device's birthday calendars, from Contacts. Only their identifiers, for birthday nudges.
    func birthdayCalendarIDs() -> Set<String> {
        guard calendarAllowed else { return [] }
        return Set(store.calendars(for: .event).filter { $0.type == .birthday }.map(\.calendarIdentifier))
    }

    func events(from start: Date, to end: Date, personTags: [String: String], hidden: [String: String] = [:]) -> [FamilyEvent] {
        CalendarReader.events(store: store, from: start, to: end, personTags: personTags, hidden: hidden)
    }

    /// The same, read off the main thread from the same store.
    func eventsAway(from start: Date, to end: Date, personTags: [String: String], hidden: [String: String]) async -> [FamilyEvent] {
        await CalendarReader.eventsAway(store: store, from: start, to: end, personTags: personTags, hidden: hidden)
    }

    // MARK: Finding one occurrence

    /// The one day of an event that `id` names (`FamilyEvent.id`: the identifier and the occurrence
    /// date). Never the first day of a series in its place: a day that can't be found is refused,
    /// with a message that names it.
    func occurrence(_ id: String, title: String? = nil) throws -> EKEvent {
        guard calendarAllowed else { throw DeviceSourceError.notAllowed("your calendars") }
        switch OccurrenceResolver.resolve(EventOccurrenceRef(token: id), in: EventKitOccurrences(store: store), title: title) {
        case .success(let event): return event
        case .failure(let refusal): throw DeviceSourceError.invalid(refusal.message)
        }
    }

    /// One event by id, read live for an invite. Throws when that day is gone or Calendars aren't
    /// allowed. Notes are left out: an invite never carries them.
    func event(id: String, personTags: [String: String]) throws -> FamilyEvent {
        let event = try occurrence(id)
        return FamilyEvent(
            id: CalendarReader.reference(of: event), title: event.title ?? "Untitled",
            start: event.startDate, end: event.endDate, isAllDay: event.isAllDay,
            calendarID: event.calendar.calendarIdentifier, calendarTitle: event.calendar.title,
            location: event.location, person: personTags[event.calendar.calendarIdentifier],
            fromOthers: CalendarReader.isFromOthers(event), place: CalendarReader.place(of: event),
            calendarMayChange: CalendarReader.mayChange(event.calendar))
    }

    // Titles for the card under "Waiting for you", read live so it names what it would change.

    func eventTitle(id: String) -> String? {
        guard let event = try? occurrence(id) else { return nil }
        return event.title ?? "Untitled"
    }

    func reminderTitle(id: String) -> String? {
        guard remindersAllowed, let reminder = store.calendarItem(withIdentifier: id) as? EKReminder else { return nil }
        return reminder.title ?? "Untitled"
    }

    /// The calendar or list a new event or reminder would go in, for its card under "Waiting for
    /// you", chosen as `createEvent` and `createReminder` choose it. Nil for anything else.
    func newItemCollection(_ action: ProposedAction, personTags: [String: String]) -> String? {
        newItemCalendar(action, personTags: personTags)?.title
    }

    private func newItemCalendar(_ action: ProposedAction, personTags: [String: String]) -> EKCalendar? {
        switch action.tool {
        case "calendar.create":
            guard calendarAllowed else { return nil }
            return calendar(forPerson: action.arguments["person"], personTags: personTags, type: .event)
                ?? store.defaultCalendarForNewEvents
        case "reminders.create":
            guard remindersAllowed else { return nil }
            if let name = action.arguments["list"],
               let list = store.calendars(for: .reminder).first(where: { $0.title.caseInsensitiveCompare(name) == .orderedSame }) {
                return list
            }
            return store.defaultCalendarForNewReminders()
        default:
            return nil
        }
    }

    /// What a yes in words has to know about where a change goes, read live (`SpokenYes`).
    struct ChangeFacts {
        /// The calendar or list it is in, or would go in. Nil when there is none.
        var calendarID: String?
        var place: String?
        /// The event or reminder to change, as it is called now.
        var title: String?
        var hasGuests = false
        var isFromOthers = false
        var repeats = false
        /// When the event starts or the reminder is due, to say which one it is.
        var start: Date?
        var isAllDay = false
    }

    func facts(of action: ProposedAction, personTags: [String: String]) -> ChangeFacts {
        switch action.tool {
        case "calendar.create", "reminders.create":
            let calendar = newItemCalendar(action, personTags: personTags)
            return ChangeFacts(calendarID: calendar?.calendarIdentifier, place: calendar?.title)
        case "calendar.update", "calendar.delete", InviteFile.tool:
            guard let event = try? occurrence(action.arguments["eventID"] ?? "") else { return ChangeFacts() }
            return ChangeFacts(calendarID: event.calendar.calendarIdentifier, place: event.calendar.title, title: event.title,
                               hasGuests: event.hasAttendees, isFromOthers: CalendarReader.isFromOthers(event),
                               repeats: event.hasRecurrenceRules || event.isDetached, start: event.startDate, isAllDay: event.isAllDay)
        case "reminders.update", "reminders.complete":
            guard remindersAllowed, let reminder = store.calendarItem(withIdentifier: action.arguments["reminderID"] ?? "") as? EKReminder else { return ChangeFacts() }
            return ChangeFacts(calendarID: reminder.calendar.calendarIdentifier, place: reminder.calendar.title, title: reminder.title,
                               repeats: reminder.hasRecurrenceRules, start: reminder.dueDateComponents.flatMap(Calendar.current.date(from:)),
                               isAllDay: reminder.dueDateComponents?.hour == nil)
        default:
            return ChangeFacts()
        }
    }

    /// A calendar's or a reminder list's title.
    func collectionTitle(id: String, list: Bool) -> String? {
        guard list ? remindersAllowed : calendarAllowed, let calendar = store.calendar(withIdentifier: id),
              calendar.allowedEntityTypes.contains(list ? .reminder : .event) else { return nil }
        return calendar.title
    }

    /// - Parameter sharedWithOthers: lists the user says people outside the family add to.
    func openReminders(personTags: [String: String], sharedWithOthers: Set<String> = [], onlyMe: Set<String> = []) async -> [ContextItem] {
        guard remindersAllowed else { return [] }
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        return await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { reminders in
                // Soonest first, then those with no date, so what is cut is what matters least today.
                let soonest = (reminders ?? []).map { ($0, $0.dueDateComponents.flatMap(Calendar.current.date(from:)) ?? .distantFuture) }
                    .sorted { $0.1 < $1.1 }.map(\.0)
                let items = soonest.prefix(100).map { reminder -> ContextItem in
                    var detail = "list: \(reminder.calendar.title)"
                    if let person = personTags[reminder.calendar.calendarIdentifier] { detail += "; for \(person)" }
                    return ContextItem(
                        id: reminder.calendarItemIdentifier,
                        source: .reminders,
                        title: reminder.title ?? "Untitled",
                        // A day with no time reads as that, not as due at midnight.
                        when: ReminderDue.words(reminder.dueDateComponents, calendar: .current),
                        detail: detail,
                        fromOthers: sharedWithOthers.contains(reminder.calendar.calendarIdentifier),
                        onlyMe: onlyMe.contains(reminder.calendar.calendarIdentifier))
                }
                continuation.resume(returning: Array(items))
            }
        }
    }

    // MARK: Actions. Only called after ActionValidator and, where set, the user's Confirm tap.

    /// Returns what was done, the new event's id and whether it repeats, so "Allow and tell me" can
    /// undo it. A repeat Inglenook doesn't offer is refused, never guessed (`EventRepeat.proposed`).
    func createEvent(_ arguments: [String: String], personTags: [String: String], place: String? = nil) throws -> (message: String, id: String?, repeats: Bool) {
        guard calendarAllowed else { throw DeviceSourceError.notAllowed("your calendars") }
        guard let title = arguments["title"], !title.isEmpty else { throw DeviceSourceError.badArgument("title") }
        guard let start = Self.date(arguments["start"]) else { throw DeviceSourceError.badArgument("start time") }
        let end = Self.date(arguments["end"]) ?? start.addingTimeInterval(3600)
        let repeats: EventRepeat?
        switch EventRepeat.proposed(arguments, start: start, updating: false) {
        case .success(let wanted): repeats = wanted
        case .failure(let refusal): throw DeviceSourceError.invalid(refusal.message)
        }

        let event = EKEvent(eventStore: store)
        event.title = title
        // A day with no time, from a capture or a brain that wrote the start as a date alone.
        event.isAllDay = arguments["allDay"] == "true" || ProposedDate.isDayOnly(arguments["start"])
        event.startDate = start
        event.endDate = event.isAllDay ? max(end, start) : max(end, start.addingTimeInterval(60))
        if let notes = arguments["notes"], !notes.isEmpty { event.notes = notes }
        // From Capture, which showed it. Never one of an AI's arguments, since its card wouldn't say it.
        if let place, !place.isEmpty { event.location = place }
        event.calendar = calendar(forPerson: arguments["person"], personTags: personTags, type: .event)
            ?? store.defaultCalendarForNewEvents
        if let repeats, repeats.repeats { Self.setRepeat(repeats, on: event) }
        try store.save(event, span: .thisEvent, commit: true)
        let how = repeats.map { $0.repeats ? ", repeating \($0.sentence())" : "" } ?? ""
        return ("Added \(title) to \(event.calendar.title)\(how)", CalendarReader.reference(of: event), repeats?.repeats ?? false)
    }

    /// Undoes a repeating event Inglenook added a moment ago: every day of it. `id` is its first
    /// day, so this and later ones is all of it. One whose first day has since been changed on its
    /// own is left alone.
    func removeSeries(id: String) throws {
        let event = try occurrence(id)
        guard event.hasRecurrenceRules, !event.isDetached else {
            throw DeviceSourceError.invalid("\(event.title ?? "That event") has been changed since, so Inglenook left it alone. Change it in Calendar.")
        }
        try store.remove(event, span: .futureEvents, commit: true)
    }

    /// Undoes an event Inglenook added a moment ago. It was added as a one-off, so one that has
    /// since become part of a series is left alone.
    func removeEvent(id: String) throws {
        let event = try occurrence(id)
        guard !event.hasRecurrenceRules, !event.isDetached else {
            throw DeviceSourceError.invalid("\(event.title ?? "That event") now repeats, so Inglenook left it alone. Change it in Calendar.")
        }
        try store.remove(event, span: .thisEvent, commit: true)
    }

    /// A change to an event that a brain proposed and the person confirmed: a new title, a new time,
    /// a new repeat, or some of these. This occurrence of a repeating event, or this and later ones
    /// as the person tapped (`EventSpan`, set by the app), and only in a calendar that can be
    /// changed. A new start with no new end keeps the event as long as it was. Only what the brain
    /// changed is written.
    ///
    /// Returns what the event was as well, to put it back: nil for a change to a repeating event or to how
    /// one repeats, which iOS can't undo day for day.
    func updateEvent(_ arguments: [String: String]) throws -> (message: String, before: EventBefore?) {
        guard calendarAllowed else { throw DeviceSourceError.notAllowed("your calendars") }
        guard let id = arguments["eventID"], !id.isEmpty else { throw DeviceSourceError.badArgument("event") }
        let change = try Self.proposedChange(arguments)
        let event = try occurrence(id)
        let was = event.title ?? "the event"
        let span = EventSpan(arguments: arguments)
        let canGoBack = change.repeats == nil && !event.hasRecurrenceRules && !event.isDetached
        let then = EventFacts(event)
        try apply(change, to: event, span: span)
        let before = canGoBack ? EventBefore(id: CalendarReader.reference(of: event), then: then, left: EventFacts(event)) : nil
        return (span == .futureEvents ? "Changed \(was), this and later ones" : "Changed \(was)", before)
    }

    /// What a change to an event can write, for putting it back.
    struct EventFacts {
        let title: String
        let start: Date
        let end: Date
        let isAllDay: Bool

        init(_ event: EKEvent) {
            title = event.title ?? ""
            start = event.startDate
            end = event.endDate
            isAllDay = event.isAllDay
        }

        /// The same but for how iOS rounds what it saves.
        func matches(_ other: EventFacts) -> Bool {
            guard title == other.title, isAllDay == other.isAllDay else { return false }
            if isAllDay { return Calendar.current.isDate(start, inSameDayAs: other.start) && Calendar.current.isDate(end, inSameDayAs: other.end) }
            return abs(start.timeIntervalSince(other.start)) < 1 && abs(end.timeIntervalSince(other.end)) < 1
        }
    }

    /// An event as it was before a change made a moment ago, and as the change left it. In memory only.
    struct EventBefore {
        let id: String
        let then: EventFacts
        let left: EventFacts
    }

    /// Undoes a change made a moment ago. An event changed again since, here or anywhere else, is left alone.
    func putBack(_ before: EventBefore) throws {
        let event = try occurrence(before.id)
        guard EventFacts(event).matches(before.left) else {
            throw DeviceSourceError.invalid("\(event.title ?? "That event") has been changed since, so Inglenook left it alone. Change it in Calendar.")
        }
        guard event.calendar.allowsContentModifications else { throw DeviceSourceError.invalid("That event is in a calendar that can't be changed.") }
        event.title = before.then.title
        event.isAllDay = before.then.isAllDay
        event.startDate = before.then.start
        event.endDate = before.then.end
        try store.save(event, span: .thisEvent, commit: true)
    }

    /// The same change, confirmed with "Change all N copies" on its card: this day of each copy,
    /// each found on its own by its own identifier and occurrence date. A copy that can't be found,
    /// or is in a calendar that can't be changed, is named and left; the rest change.
    /// - Parameter title: the event's title as the card showed it, to name a copy that is gone.
    func updateEventCopies(_ arguments: [String: String], copies: [CalendarCopy], title: String) throws -> CopiesOutcome {
        guard calendarAllowed else { throw DeviceSourceError.notAllowed("your calendars") }
        let change = try Self.proposedChange(arguments)
        // Each copy's own day: "Change all copies" is never offered for this and later ones.
        return OccurrenceCopies.each(copies, title: title, in: EventKitOccurrences(store: store)) { _, event in
            try apply(change, to: event, span: .thisEvent)
        }
    }

    /// What a brain's change holds. A repeat is nil when it asked for none.
    private struct Change {
        var title: String?
        var start: Date?
        var end: Date?
        var repeats: EventRepeat?
    }

    /// The title and times a brain's change gives. A time that was given and can't be read is
    /// refused, not skipped, and a change with nothing in it is refused.
    private static func proposedChange(_ arguments: [String: String]) throws -> Change {
        let title = arguments["title"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let start = date(arguments["start"])
        let end = date(arguments["end"])
        if start == nil, !(arguments["start"] ?? "").trimmingCharacters(in: .whitespaces).isEmpty {
            throw DeviceSourceError.badArgument("start time")
        }
        if end == nil, !(arguments["end"] ?? "").trimmingCharacters(in: .whitespaces).isEmpty {
            throw DeviceSourceError.badArgument("end time")
        }
        // A repeat Inglenook doesn't offer is refused with its reason, never guessed.
        let repeats: EventRepeat?
        switch EventRepeat.proposed(arguments, start: start, updating: true) {
        case .success(let wanted): repeats = wanted
        case .failure(let refusal): throw DeviceSourceError.invalid(refusal.message)
        }
        guard !title.isEmpty || start != nil || end != nil || repeats != nil else { throw DeviceSourceError.badArgument("change") }
        return Change(title: title.isEmpty ? nil : title, start: start, end: end, repeats: repeats)
    }

    /// Writes a brain's change to one occurrence, already found: only the fields it changes.
    private func apply(_ change: Change, to event: EKEvent, span: EventSpan) throws {
        guard event.calendar.allowsContentModifications else {
            throw DeviceSourceError.invalid("That event is in a calendar that can't be changed.")
        }
        let start: Date = event.startDate, end: Date = event.endDate
        var edit = EventEdit.proposed(title: change.title, start: change.start, end: change.end,
                                      to: (title: event.title ?? "", start: start, end: end, isAllDay: event.isAllDay))
        if let wanted = change.repeats, wanted != Self.repeatRule(of: event) { edit.repeats = wanted }
        guard !edit.isEmpty else { return }
        try check(edit, span: span, on: event)
        if let title = edit.title { event.title = title }
        if let times = edit.times {
            event.startDate = times.start
            event.endDate = times.end
        }
        if let repeats = edit.repeats { Self.setRepeat(repeats, on: event) }
        // This day only, unless the person tapped this and later ones.
        try store.save(event, span: Self.span(span), commit: true)
    }

    /// Refuses a change iOS can't make as asked: a new repeat on one day of a series, or one that
    /// ends before the event starts.
    private func check(_ edit: EventEdit, span: EventSpan, on event: EKEvent) throws {
        let repeats = event.hasRecurrenceRules || event.isDetached
        if let refusal = EventSpan.refusal(span: span, repeats: repeats, changesRepeat: edit.repeats != nil,
                                           title: event.title ?? "This event") {
            throw DeviceSourceError.invalid(refusal)
        }
        let start: Date = edit.times?.start ?? event.startDate
        if let until = edit.repeats?.until, until < Calendar.current.startOfDay(for: start) {
            throw DeviceSourceError.invalid("It would stop repeating before it starts, so nothing was changed.")
        }
    }

    private static func span(_ span: EventSpan) -> EKSpan {
        span == .futureEvents ? .futureEvents : .thisEvent
    }

    /// How an event repeats, as the form shows it. A rule Inglenook doesn't offer, or one that stops
    /// after a number of times, is `.other`, kept and never rewritten.
    static func repeatRule(of event: EKEvent) -> EventRepeat {
        guard let rule = event.recurrenceRules?.first else { return .never }
        if (rule.recurrenceEnd?.occurrenceCount ?? 0) > 0 || (event.recurrenceRules?.count ?? 0) > 1 { return EventRepeat(.other) }
        return EventRepeat(ReminderReader.repeatKind(of: rule), until: rule.recurrenceEnd?.endDate)
    }

    /// Sets the rule; `.never` takes it away. `.other` is never written.
    private static func setRepeat(_ repeats: EventRepeat, on event: EKEvent) {
        guard repeats.kind != .other else { return }
        let end = repeats.endMoment().map { EKRecurrenceEnd(end: $0) }
        event.recurrenceRules = rule(for: repeats.kind, end: end).map { [$0] }
    }

    /// An event's alarms as `EventAlert.plan` reads them.
    private static func alarmFacts(_ event: EKEvent) -> [ReminderAlarms.Alarm] {
        (event.alarms ?? []).map { alarm in
            if alarm.structuredLocation != nil { return ReminderAlarms.Alarm() }
            if let date = alarm.absoluteDate { return ReminderAlarms.Alarm(date: date) }
            return ReminderAlarms.Alarm(offset: alarm.relativeOffset)
        }
    }

    /// Gives the event these alerts, and keeps any at a set time or for a place.
    private static func setAlerts(_ alerts: [EventAlert], on event: EKEvent) {
        let alarms = event.alarms ?? []
        let plan = EventAlert.plan(alarmFacts(event), to: alerts)
        for index in plan.remove.sorted(by: >) { event.removeAlarm(alarms[index]) }
        for alert in plan.add { event.addAlarm(EKAlarm(relativeOffset: alert.offset)) }
    }

    func deleteEvent(_ arguments: [String: String]) throws -> String {
        guard calendarAllowed else { throw DeviceSourceError.notAllowed("your calendars") }
        guard let id = arguments["eventID"], !id.isEmpty else { throw DeviceSourceError.badArgument("event") }
        let event = try occurrence(id)
        let title = event.title ?? "the event"
        // This day only, unless the person tapped this and later ones: earlier days are always kept.
        let span = EventSpan(arguments: arguments)
        try store.remove(event, span: Self.span(span), commit: true)
        return span == .futureEvents ? "Deleted \(title), this and later ones" : "Deleted \(title)"
    }

    /// What an event held when it was deleted from Today, so Undo can add it back. Held in memory
    /// by the model for a few minutes and never stored (rule 6).
    struct EventCopy {
        let title: String
        let calendarID: String
        let start: Date
        let end: Date
        let isAllDay: Bool
        let location: String?
        let notes: String?
        let url: URL?
        let timeZone: TimeZone?
        let alarms: [EKAlarm]
        let availability: EKEventAvailability
        let hadGuests: Bool
    }

    /// A copy of the occurrence as it is now, taken just before a delete the person confirmed: the
    /// day being deleted, with any change made to that day alone, never the series' first day.
    func copyOfEvent(id: String) -> EventCopy? {
        guard let event = try? occurrence(id) else { return nil }
        return EventCopy(
            title: event.title ?? "Untitled", calendarID: event.calendar.calendarIdentifier,
            start: event.startDate, end: event.endDate, isAllDay: event.isAllDay,
            location: event.location, notes: event.notes, url: event.url, timeZone: event.timeZone,
            alarms: (event.alarms ?? []).compactMap { $0.copy() as? EKAlarm },
            availability: event.availability, hadGuests: event.hasAttendees)
    }

    /// Undo for a delete from Today: adds the event back to the calendar it was in, as one event.
    /// A repeating event comes back as the one occurrence that was deleted, as a one-off on that day
    /// with no repeat rule: iOS lets no app take a deleted day out of a series' exceptions, and a new
    /// rule would make a second series. Every other day is left as it is.
    /// Returns what was done and the new event's id.
    func restoreEvent(_ copy: EventCopy) throws -> (message: String, id: String) {
        guard calendarAllowed else { throw DeviceSourceError.notAllowed("your calendars") }
        guard let calendar = store.calendar(withIdentifier: copy.calendarID), calendar.allowsContentModifications else {
            throw DeviceSourceError.invalid("The calendar it was in can no longer be changed, so Inglenook couldn't add \(copy.title) back.")
        }
        let event = EKEvent(eventStore: store)
        event.title = copy.title
        event.calendar = calendar
        event.isAllDay = copy.isAllDay
        event.startDate = copy.start
        event.endDate = copy.end
        event.timeZone = copy.timeZone
        event.location = copy.location
        event.notes = copy.notes
        event.url = copy.url
        // A calendar that has no free and busy setting refuses one.
        if copy.availability != .notSupported { event.availability = copy.availability }
        for alarm in copy.alarms { event.addAlarm(alarm) }
        try store.save(event, span: .thisEvent, commit: true)
        let back = "Added \(copy.title) back to \(calendar.title)."
        return (copy.hadGuests ? back + " Its guests couldn't be added back: iOS lets no app set them." : back, CalendarReader.reference(of: event))
    }

    // MARK: Recently deleted (`DeletedEvents`)

    /// The same occurrence as it can be written down, for the vault: everything iOS shows of it but its guests. Nil when
    /// it can't be found.
    func keptCopy(id: String) -> DeletedEvent? {
        guard let event = try? occurrence(id) else { return nil }
        var place: KeptPlaceOnMap?
        if let spot = event.structuredLocation, let point = spot.geoLocation?.coordinate {
            place = KeptPlaceOnMap(name: spot.title ?? event.location ?? "", latitude: point.latitude, longitude: point.longitude, radius: spot.radius)
        }
        return DeletedEvent(title: event.title ?? "Untitled", calendarID: event.calendar.calendarIdentifier, calendarName: event.calendar.title,
                            start: event.startDate, end: event.endDate, isAllDay: event.isAllDay, timeZoneID: event.timeZone?.identifier,
                            location: event.location, place: place, notes: event.notes, url: event.url?.absoluteString,
                            alarms: (event.alarms ?? []).map(Self.keptAlarm), availability: event.availability.rawValue, hadGuests: event.hasAttendees,
                            wasOneOfSeries: event.hasRecurrenceRules || event.isDetached)
    }

    /// `EKAlarm` can't be encoded, so each is written down by hand.
    private static func keptAlarm(_ alarm: EKAlarm) -> KeptAlarm {
        #if os(macOS)
        // Only the Mac has alarms that send an email or open a file.
        guard alarm.type == .display || alarm.type == .audio else { return .unknown }
        #endif
        if let spot = alarm.structuredLocation {
            guard let point = spot.geoLocation?.coordinate, alarm.proximity != .none else { return .unknown }
            return .place(name: spot.title ?? "", latitude: point.latitude, longitude: point.longitude, radius: spot.radius, arriving: alarm.proximity == .enter)
        }
        if let date = alarm.absoluteDate { return .at(date) }
        return .before(seconds: -alarm.relativeOffset)
    }

    private static func spot(_ name: String, _ latitude: Double, _ longitude: Double, _ radius: Double) -> EKStructuredLocation {
        let spot = EKStructuredLocation(title: name)
        spot.geoLocation = CLLocation(latitude: latitude, longitude: longitude)
        spot.radius = radius
        return spot
    }

    private static func alarm(_ kept: KeptAlarm) -> EKAlarm? {
        switch kept {
        case .before(let seconds): return EKAlarm(relativeOffset: -seconds)
        case .at(let date): return EKAlarm(absoluteDate: date)
        case .place(let name, let latitude, let longitude, let radius, let arriving):
            let alarm = EKAlarm()
            alarm.structuredLocation = spot(name, latitude, longitude, radius)
            alarm.proximity = arriving ? .enter : .leave
            return alarm
        case .unknown: return nil
        }
    }

    /// Whether the calendar has an event of this name at this time already, such as one put back by hand.
    func holds(_ kept: DeletedEvent, in calendarID: String) -> Bool {
        guard calendarAllowed, let calendar = store.calendar(withIdentifier: calendarID) else { return false }
        let start = kept.times().start
        let near = store.predicateForEvents(withStart: start.addingTimeInterval(-60), end: start.addingTimeInterval(60), calendars: [calendar])
        return store.events(matching: near).contains {
            ($0.title ?? "Untitled") == kept.title && $0.isAllDay == kept.isAllDay && abs($0.startDate.timeIntervalSince(start)) < 1
        }
    }

    /// Adds an event from Recently deleted back, as one event. Throws, with nothing added, when it can't be.
    /// Returns what was done and the new event's id.
    func restore(_ kept: DeletedEvent, to calendarID: String) throws -> (message: String, id: String) {
        guard calendarAllowed else { throw DeviceSourceError.notAllowed("your calendars") }
        guard let calendar = store.calendar(withIdentifier: calendarID), calendar.allowsContentModifications else {
            throw DeviceSourceError.invalid("That calendar can't be changed. Choose another.")
        }
        let times = kept.times()
        let event = EKEvent(eventStore: store)
        event.title = kept.title
        event.calendar = calendar
        event.isAllDay = kept.isAllDay
        event.startDate = times.start
        event.endDate = times.end
        event.timeZone = kept.timeZoneID.flatMap(TimeZone.init(identifier:))
        // The one or the other: a place on the map writes its name as the location, and a location alone takes the map away.
        if let place = kept.place {
            event.structuredLocation = Self.spot(place.name, place.latitude, place.longitude, place.radius)
        } else {
            event.location = kept.location
        }
        event.notes = kept.notes
        event.url = kept.url.flatMap(URL.init(string:))
        // A calendar that has no free and busy setting, or not this one, refuses it.
        if let availability = EKEventAvailability(rawValue: kept.availability), Self.takes(availability, calendar) { event.availability = availability }
        for alarm in kept.alarms.compactMap(Self.alarm) { event.addAlarm(alarm) }
        do {
            try store.save(event, span: .thisEvent, commit: true)
        } catch {
            store.reset()
            throw error
        }
        return ("Added \(kept.title) back to \(calendar.title).", CalendarReader.reference(of: event))
    }

    private static func takes(_ availability: EKEventAvailability, _ calendar: EKCalendar) -> Bool {
        switch availability {
        case .busy: calendar.supportedEventAvailabilities.contains(.busy)
        case .free: calendar.supportedEventAvailabilities.contains(.free)
        case .tentative: calendar.supportedEventAvailabilities.contains(.tentative)
        case .unavailable: calendar.supportedEventAvailabilities.contains(.unavailable)
        default: false
        }
    }

    /// Returns what was done and the new reminder's id, so "Allow and tell me" can undo it.
    func createReminder(_ arguments: [String: String]) throws -> (message: String, id: String) {
        guard remindersAllowed else { throw DeviceSourceError.notAllowed("your reminders") }
        guard let title = arguments["title"], !title.isEmpty else { throw DeviceSourceError.badArgument("title") }
        let reminder = EKReminder(eventStore: store)
        reminder.title = title
        if let listName = arguments["list"],
           let list = store.calendars(for: .reminder).first(where: { $0.title.caseInsensitiveCompare(listName) == .orderedSame }) {
            reminder.calendar = list
        } else {
            reminder.calendar = store.defaultCalendarForNewReminders()
        }
        if let due = Self.date(arguments["due"]) {
            Self.setDue(due, hasTime: arguments["allDay"] != "true" && !ProposedDate.isDayOnly(arguments["due"]), on: reminder)
        }
        try store.save(reminder, commit: true)
        return ("Added reminder: \(title)", reminder.calendarItemIdentifier)
    }

    /// A change to a reminder that a brain proposed and the person confirmed: a new title, a new due
    /// date, or both. A reminder due on a day with no time stays that way.
    /// Returns what it was as well, to put it back.
    func updateReminder(_ arguments: [String: String]) throws -> (message: String, before: ReminderBefore) {
        guard remindersAllowed else { throw DeviceSourceError.notAllowed("your reminders") }
        guard let id = arguments["reminderID"], let reminder = store.calendarItem(withIdentifier: id) as? EKReminder else {
            throw DeviceSourceError.notFound
        }
        guard reminder.calendar.allowsContentModifications else {
            throw DeviceSourceError.invalid("That reminder is in a list that can't be changed.")
        }
        let title = arguments["title"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let due = Self.date(arguments["due"])
        if due == nil, !(arguments["due"] ?? "").trimmingCharacters(in: .whitespaces).isEmpty {
            throw DeviceSourceError.badArgument("due date")
        }
        guard !title.isEmpty || due != nil else { throw DeviceSourceError.badArgument("change") }
        let was = reminder.title ?? "the reminder"
        let then = ReminderFacts(reminder)
        if !title.isEmpty { reminder.title = title }
        if let due {
            let dayOnly = reminder.dueDateComponents.map { $0.hour == nil } ?? false
            Self.setDue(due, hasTime: ProposedDate.dueHasTime(arguments["due"], wasDayOnly: dayOnly), on: reminder)
        }
        try store.save(reminder, commit: true)
        return ("Changed \(was)", ReminderBefore(id: id, then: then, left: ReminderFacts(reminder)))
    }

    /// What a change to a reminder can write, for putting it back.
    struct ReminderFacts: Equatable {
        let title: String
        let due: Date?
        let hasTime: Bool

        init(_ reminder: EKReminder) {
            title = reminder.title ?? ""
            due = reminder.dueDateComponents.flatMap { Calendar.current.date(from: $0) }
            hasTime = reminder.dueDateComponents?.hour != nil
        }
    }

    /// A reminder as it was before a change made a moment ago, and as the change left it. In memory only.
    struct ReminderBefore {
        let id: String
        let then: ReminderFacts
        let left: ReminderFacts
    }

    /// Undoes a change made a moment ago. A reminder changed again since is left alone.
    func putBack(_ before: ReminderBefore) throws {
        guard remindersAllowed else { throw DeviceSourceError.notAllowed("your reminders") }
        guard let reminder = store.calendarItem(withIdentifier: before.id) as? EKReminder else { throw DeviceSourceError.notFound }
        guard ReminderFacts(reminder) == before.left else {
            throw DeviceSourceError.invalid("\(reminder.title ?? "That reminder") has been changed since, so Inglenook left it alone. Change it in To do.")
        }
        guard reminder.calendar.allowsContentModifications else { throw DeviceSourceError.invalid("That reminder is in a list that can't be changed.") }
        reminder.title = before.then.title
        if before.then.due != before.left.due || before.then.hasTime != before.left.hasTime {
            Self.setDue(before.then.due, hasTime: before.then.hasTime, on: reminder)
        }
        try store.save(reminder, commit: true)
    }

    func completeReminder(_ arguments: [String: String]) throws -> String {
        guard remindersAllowed else { throw DeviceSourceError.notAllowed("your reminders") }
        guard let id = arguments["reminderID"], let reminder = store.calendarItem(withIdentifier: id) as? EKReminder else {
            throw DeviceSourceError.notFound
        }
        reminder.isCompleted = true
        try store.save(reminder, commit: true)
        return "Ticked off \(reminder.title ?? "the reminder")"
    }

    // MARK: Adding by hand. The user's own action, so there is no brain and nothing to confirm.

    func writableEventCalendars() -> [CalendarInfo] {
        guard calendarAllowed else { return [] }
        return store.calendars(for: .event)
            .filter(\.allowsContentModifications)
            .map { CalendarInfo(id: $0.calendarIdentifier, title: $0.title, account: $0.source.title) }
            .sorted { ($0.account, $0.title) < ($1.account, $1.title) }
    }

    /// Whether an event is one of a series. Read as it is asked; nothing is kept. Whether it repeats
    /// belongs to the series, so the look-up by identifier alone answers it.
    func eventRepeats(id: String) -> Bool {
        guard calendarAllowed,
              let event = EventKitOccurrences(store: store).firstOccurrence(withIdentifier: EventOccurrenceRef(token: id).identifier)
        else { return false }
        return event.hasRecurrenceRules || event.isDetached
    }

    /// How an event repeats, its alerts and its notes, for the form, read as it opens. Nothing is kept.
    func eventExtras(id: String) -> (repeats: EventRepeat, alerts: [EventAlert], notes: String)? {
        guard let event = try? occurrence(id) else { return nil }
        return (Self.repeatRule(of: event), EventAlert.reading(Self.alarmFacts(event)), event.notes ?? "")
    }

    /// Whether the event a kept choice names is in the calendar. `cantTell` with Calendars not
    /// allowed, or when its day can't be told apart, so nothing is deleted on a guess.
    func lookForEvent(_ ref: EventOccurrenceRef) -> SeenHere.Look {
        guard calendarAllowed else { return .cantTell }
        guard store.event(withIdentifier: ref.identifier) != nil else { return .gone }
        guard ref.day != nil else { return .here }
        switch OccurrenceResolver.resolve(ref, in: EventKitOccurrences(store: store)) {
        case .success: return .here
        case .failure(let refusal): return refusal.reason == .gone ? .gone : .cantTell
        }
    }

    /// The title of the event a kept choice names, read live for What Inglenook knows.
    func eventTitle(of ref: EventOccurrenceRef) -> String? {
        guard calendarAllowed else { return nil }
        guard ref.day != nil else { return store.event(withIdentifier: ref.identifier).map { $0.title ?? "Untitled" } }
        return eventTitle(id: ref.token)
    }

    /// The calendar tagged for this person, or the device's default.
    func eventCalendarID(forPerson person: String?, personTags: [String: String]) -> String? {
        calendar(forPerson: person, personTags: personTags, type: .event)?.calendarIdentifier
            ?? store.defaultCalendarForNewEvents?.calendarIdentifier
    }

    /// A new event, or a change to the one with `id`. A change to a repeating event changes only
    /// that one occurrence, and only in a calendar that can be changed.
    /// - Parameter original: the event as the form opened on it, so only what was changed there is
    ///   written. Nil, for a form put back after a lock, compares with the event as it is now.
    /// - Parameter span: for a repeating event, this one or this and later ones, as the person chose.
    func saveEvent(_ draft: EventDraft, from original: EventDraft? = nil, calendarID: String?, id: String? = nil,
                   span: EventSpan = .thisEvent) throws -> String {
        guard calendarAllowed else { throw DeviceSourceError.notAllowed("your calendars") }
        if let problem = draft.problems.first { throw DeviceSourceError.invalid(problem) }
        return try save(draft, from: original, calendarID: calendarID, into: id.map { try occurrence($0) }, span: span)
    }

    /// An event as it was before a change on the form, and as the change left it. In memory only.
    struct EventEdited {
        let id: String
        let then: EventDraft
        let calendarID: String
        let left: EventDraft
    }

    /// A change from the form, with what it was: nil for one that repeats, or does now, which iOS can't undo day for day.
    func editEvent(_ draft: EventDraft, from original: EventDraft?, calendarID: String?, id: String, span: EventSpan) throws -> (message: String, before: EventEdited?) {
        guard calendarAllowed else { throw DeviceSourceError.notAllowed("your calendars") }
        if let problem = draft.problems.first { throw DeviceSourceError.invalid(problem) }
        let event = try occurrence(id)
        let isPlain = !event.hasRecurrenceRules && !event.isDetached
        let then = Self.draft(of: event), was = event.calendar.calendarIdentifier
        let message = try save(draft, from: original, calendarID: calendarID, into: event, span: span)
        guard isPlain, !event.hasRecurrenceRules else { return (message, nil) }
        return (message, EventEdited(id: CalendarReader.reference(of: event), then: then, calendarID: was, left: Self.draft(of: event)))
    }

    /// Undoes it. An event changed again since, here or anywhere else, is left alone.
    func putBack(_ before: EventEdited) throws {
        let event = try occurrence(before.id)
        let now = Self.draft(of: event)
        guard now == before.left else {
            throw DeviceSourceError.invalid("\(event.title ?? "That event") has been changed since, so Inglenook left it alone. Change it in Calendar.")
        }
        _ = try save(before.then, from: now, calendarID: before.calendarID, into: event, span: .thisEvent)
    }

    /// Change all copies, from the form: this day of each copy, each found on its own by its own
    /// identifier and occurrence date. A copy that can't be found is named and left; the rest change.
    /// Only what the form changed is written, so a place or a title that differs on another copy stays.
    /// - Parameters:
    ///   - original: the event as the form opened on it.
    ///   - leadCalendarID: the calendar picked in the form, for the copy the form opened.
    func saveEventCopies(_ draft: EventDraft, from original: EventDraft, copies: [CalendarCopy], leadID: String,
                         leadCalendarID: String?, title: String) throws -> CopiesOutcome {
        guard calendarAllowed else { throw DeviceSourceError.notAllowed("your calendars") }
        if let problem = draft.problems.first { throw DeviceSourceError.invalid(problem) }
        return OccurrenceCopies.each(copies, title: title, in: EventKitOccurrences(store: store)) { copy, event in
            _ = try save(draft, from: original, calendarID: copy.id == leadID ? leadCalendarID : copy.calendarID, into: event,
                         span: .thisEvent)
        }
    }

    /// Saves a new event, or a change to `existing`: one occurrence, already found.
    private func save(_ draft: EventDraft, from original: EventDraft?, calendarID: String?, into existing: EKEvent?,
                      span: EventSpan) throws -> String {
        let chosen = calendarID.flatMap { store.calendar(withIdentifier: $0) }
        // A change with no calendar picked stays where it is.
        guard let calendar = (chosen?.allowsContentModifications == true ? chosen : nil)
                ?? existing?.calendar ?? store.defaultCalendarForNewEvents else {
            throw DeviceSourceError.notFound
        }
        let event: EKEvent
        if let existing {
            guard existing.calendar.allowsContentModifications else {
                throw DeviceSourceError.invalid("That event is in a calendar that can't be changed.")
            }
            // A series can't go to another calendar from here: iOS would move every day of it.
            if existing.hasRecurrenceRules || existing.isDetached,
               existing.calendar.calendarIdentifier != calendar.calendarIdentifier {
                throw DeviceSourceError.invalid("\(existing.title ?? "This event") repeats, so Inglenook can't move it to another calendar. Move it in Calendar. Nothing was changed.")
            }
            event = existing
            // Only the fields changed on the form. The rest stays as the calendar has it now.
            let edit = EventEdit(draft, from: original ?? Self.draft(of: existing))
            try check(edit, span: span, on: existing)
            if let title = edit.title { event.title = title }
            if let times = edit.times { Self.set(times, on: event) }
            if let place = edit.location { event.location = place.isEmpty ? nil : place }
            if let notes = edit.notes { event.notes = notes.isEmpty ? nil : notes }
            if let alerts = edit.alerts { Self.setAlerts(alerts, on: event) }
            if let repeats = edit.repeats { Self.setRepeat(repeats, on: event) }
        } else {
            event = EKEvent(eventStore: store)
            event.title = draft.cleanTitle
            Self.set(EventEdit.Times(start: draft.start, end: draft.end, isAllDay: draft.isAllDay), on: event)
            let place = draft.location?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !place.isEmpty { event.location = place }
            let notes = draft.notes?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !notes.isEmpty { event.notes = notes }
            // The alerts chosen on the form.
            if let alerts = draft.alerts { Self.setAlerts(alerts, on: event) }
            if let repeats = draft.repeats, repeats.repeats { Self.setRepeat(repeats, on: event) }
        }
        if event.calendar?.calendarIdentifier != calendar.calendarIdentifier { event.calendar = calendar }
        try store.save(event, span: existing == nil ? .thisEvent : Self.span(span), commit: true)
        return existing == nil ? "Added \(draft.cleanTitle) to \(calendar.title)" : "Saved \(draft.cleanTitle)"
    }

    private static func set(_ times: EventEdit.Times, on event: EKEvent) {
        event.isAllDay = times.isAllDay
        event.startDate = times.start
        event.endDate = times.end
    }

    /// An event as the form would open on it.
    private static func draft(of event: EKEvent) -> EventDraft {
        EventDraft(title: event.title ?? "Untitled", start: event.startDate, end: event.endDate, isAllDay: event.isAllDay,
                   location: event.location ?? "", repeats: repeatRule(of: event),
                   alerts: EventAlert.reading(alarmFacts(event)), notes: event.notes ?? "")
    }

    /// The calendars whose events Inglenook may change or delete.
    func writableEventCalendarIDs() -> Set<String> {
        Set(writableEventCalendars().map(\.id))
    }

    // MARK: Reminders and chores by hand. Also the user's own action.

    /// Open reminders, and those ticked off since the start of today. Read live, never stored.
    func reminders(personTags: [String: String], now: Date = Date()) async -> [FamilyReminder] {
        guard remindersAllowed else { return [] }
        return await ReminderReader.current(store: store, personTags: personTags, now: now)
    }

    /// - Parameter end: when the repeats stop, carried over from the rule this one replaces.
    static func rule(for kind: ReminderRepeat, end: EKRecurrenceEnd? = nil) -> EKRecurrenceRule? {
        switch kind {
        case .never, .other: nil
        case .daily: EKRecurrenceRule(recurrenceWith: .daily, interval: 1, end: end)
        case .weekly: EKRecurrenceRule(recurrenceWith: .weekly, interval: 1, end: end)
        case .fortnightly: EKRecurrenceRule(recurrenceWith: .weekly, interval: 2, end: end)
        case .monthly: EKRecurrenceRule(recurrenceWith: .monthly, interval: 1, end: end)
        case .quarterly: EKRecurrenceRule(recurrenceWith: .monthly, interval: 3, end: end)
        case .yearly: EKRecurrenceRule(recurrenceWith: .yearly, interval: 1, end: end)
        }
    }

    /// The due time of a reminder that has one, or nil when it is due on a day or not at all.
    private static func dueTime(of reminder: EKReminder) -> Date? {
        guard let parts = reminder.dueDateComponents, parts.hour != nil else { return nil }
        return Calendar.current.date(from: parts)
    }

    /// Sets when a reminder is due, and moves its alarm with it: a due time alone doesn't ring
    /// (`ReminderAlarms`). An early alarm or one for a place, set in Apple's Reminders, is kept.
    private static func setDue(_ due: Date?, hasTime: Bool, on reminder: EKReminder) {
        let old = dueTime(of: reminder)
        let fields: Set<Calendar.Component> = hasTime ? [.year, .month, .day, .hour, .minute] : [.year, .month, .day]
        reminder.dueDateComponents = due.map { Calendar.current.dateComponents(fields, from: $0) }
        let alarms = reminder.alarms ?? []
        let plan = ReminderAlarms.plan(
            alarms.map { alarm in
                if alarm.structuredLocation != nil { return ReminderAlarms.Alarm() }
                if let date = alarm.absoluteDate { return ReminderAlarms.Alarm(date: date) }
                return ReminderAlarms.Alarm(offset: alarm.relativeOffset)
            },
            from: old, to: dueTime(of: reminder))
        for index in plan.remove { reminder.removeAlarm(alarms[index]) }
        if let time = plan.add { reminder.addAlarm(EKAlarm(absoluteDate: time)) }
    }

    func writableReminderLists() -> [CalendarInfo] {
        guard remindersAllowed else { return [] }
        return store.calendars(for: .reminder)
            .filter(\.allowsContentModifications)
            .map { CalendarInfo(id: $0.calendarIdentifier, title: $0.title, account: $0.source.title) }
            .sorted { ($0.account, $0.title) < ($1.account, $1.title) }
    }

    /// The list tagged for this person, or the device's default list.
    func reminderListID(forPerson person: String?, personTags: [String: String]) -> String? {
        guard remindersAllowed else { return nil }
        return calendar(forPerson: person, personTags: personTags, type: .reminder)?.calendarIdentifier
            ?? store.defaultCalendarForNewReminders()?.calendarIdentifier
    }

    /// Adds a reminder, or changes the one with `id`.
    /// - Parameter original: the reminder as the form opened on it, so only what was changed there
    ///   is written. Nil compares with the reminder as it is now.
    func saveReminder(_ draft: ReminderDraft, from original: ReminderDraft? = nil, listID: String?, id: String? = nil) throws -> String {
        _ = try writeReminder(draft, from: original, listID: listID, id: id)
        return (id == nil ? "Added " : "Changed ") + draft.cleanTitle
    }

    /// Adds a bill or a renewal, or changes one, in its own list in Reminders, which is made the
    /// first time. Returns what Inglenook's note on it is kept under.
    func saveDueReminder(_ draft: ReminderDraft, from original: ReminderDraft?, in list: DueList, id: String?) throws -> String {
        guard remindersAllowed else { throw DeviceSourceError.notAllowed("your reminders") }
        let listID = id == nil ? try dueListID(list) : nil
        let saved = try writeReminder(draft, from: original, listID: listID, id: id)
        return ReminderReader.reminder(from: saved, personTags: [:]).noteKey
    }

    /// Adds a reminder a brain drafted and the person confirmed: in `listID`, or in its due list,
    /// made the first time. Returns it as read back, so Undo has its id on this device and a bill's
    /// note its key.
    func addDraftedReminder(_ draft: ReminderDraft, listID: String?, in list: DueList? = nil) throws -> FamilyReminder {
        guard remindersAllowed else { throw DeviceSourceError.notAllowed("your reminders") }
        let chosen = try list.map { try dueListID($0) } ?? listID
        let saved = try writeReminder(draft, from: nil, listID: chosen, id: nil)
        return ReminderReader.reminder(from: saved, personTags: [:])
    }

    /// The list with this name that can be written to, or a new one in the same account as the
    /// device's usual list, so it syncs and can be shared as any list can.
    private func dueListID(_ list: DueList) throws -> String {
        if let found = store.calendars(for: .reminder).first(where: { DueList.named($0.title) == list && $0.allowsContentModifications }) {
            return found.calendarIdentifier
        }
        guard let source = store.defaultCalendarForNewReminders()?.source else { throw DeviceSourceError.notFound }
        let made = EKCalendar(for: .reminder, eventStore: store)
        made.title = list.title
        made.source = source
        try store.saveCalendar(made, commit: true)
        return made.calendarIdentifier
    }

    /// The names with a Reminders list of their own that Inglenook may write to, as tagged in
    /// Settings, People and invites. A name only on a calendar isn't one.
    func reminderListPeople(personTags: [String: String]) -> [String] {
        guard remindersAllowed else { return [] }
        let names = store.calendars(for: .reminder).filter(\.allowsContentModifications)
            .compactMap { personTags[$0.calendarIdentifier] }
        return Array(Set(names)).sorted()
    }

    /// A list for someone's chores, "Percy's chores", made beside the usual list the first time. One
    /// already called that is used rather than a second made. Only after the person confirmed a chore.
    func choreListID(titled title: String) throws -> String {
        guard remindersAllowed else { throw DeviceSourceError.notAllowed("your reminders") }
        if let found = store.calendars(for: .reminder).first(where: {
            $0.title.caseInsensitiveCompare(title) == .orderedSame && $0.allowsContentModifications
        }) {
            return found.calendarIdentifier
        }
        guard let source = store.defaultCalendarForNewReminders()?.source else { throw DeviceSourceError.notFound }
        let made = EKCalendar(for: .reminder, eventStore: store)
        made.title = title
        made.source = source
        try store.saveCalendar(made, commit: true)
        return made.calendarIdentifier
    }

    /// Makes a calendar or a reminders list called Private, for what is Only me: an ordinary one, so
    /// it shows in Apple's apps and its alerts ring. In iCloud where there is an iCloud account, else
    /// beside the usual one. Only on the user's tap.
    func makePrivate(list: Bool) throws -> String {
        guard list ? remindersAllowed : calendarAllowed else { throw DeviceSourceError.notAllowed(list ? "your reminders" : "your calendars") }
        let usual = list ? store.defaultCalendarForNewReminders()?.source : store.defaultCalendarForNewEvents?.source
        let iCloud = store.sources.first { $0.sourceType == .calDAV && $0.title.lowercased().contains("icloud") }
        guard let source = iCloud ?? usual else { throw DeviceSourceError.notFound }
        let made = EKCalendar(for: list ? .reminder : .event, eventStore: store)
        made.title = "Private"
        made.source = source
        try store.saveCalendar(made, commit: true)
        return made.calendarIdentifier
    }

    /// Where iOS puts a new event and a new reminder, which says something of whose device this is. Empty until allowed.
    func usualCalendarIDs() -> Set<String> {
        var usual: Set<String> = []
        if calendarAllowed, let id = store.defaultCalendarForNewEvents?.calendarIdentifier { usual.insert(id) }
        if remindersAllowed, let id = store.defaultCalendarForNewReminders()?.calendarIdentifier { usual.insert(id) }
        return usual
    }

    /// The calendars or lists that may be Only me: ones the user can write to, never a subscribed or
    /// birthday one. EventKit doesn't say whether one is shared, so the screen says where to look.
    func calendarsForOnlyMe(list: Bool) -> [CalendarInfo] {
        guard list ? remindersAllowed : calendarAllowed else { return [] }
        return store.calendars(for: list ? .reminder : .event).filter { list ? $0.allowsContentModifications : CalendarReader.mayChange($0) }
            .map { CalendarInfo(id: $0.calendarIdentifier, title: $0.title, account: $0.source.title) }
            .sorted { ($0.account, $0.title) < ($1.account, $1.title) }
    }

    /// Which of these notes have no reminder left on this device. Nil when that can't be told:
    /// Reminders can't be read, or none of the due lists is here, as after signing out of iCloud.
    func goneReminders(_ keys: [String]) -> [String]? {
        guard remindersAllowed, store.calendars(for: .reminder).contains(where: { DueList.named($0.title) != nil }) else { return nil }
        return keys.filter { key in
            store.calendarItem(withIdentifier: key) == nil && store.calendarItems(withExternalIdentifier: key).isEmpty
        }
    }

    private func writeReminder(_ draft: ReminderDraft, from original: ReminderDraft?, listID: String?, id: String?) throws -> EKReminder {
        guard remindersAllowed else { throw DeviceSourceError.notAllowed("your reminders") }
        if let problem = draft.problems.first { throw DeviceSourceError.invalid(problem) }

        let reminder: EKReminder
        if let id {
            guard let existing = store.calendarItem(withIdentifier: id) as? EKReminder else { throw DeviceSourceError.notFound }
            reminder = existing
        } else {
            reminder = EKReminder(eventStore: store)
        }
        let chosen = listID.flatMap { store.calendar(withIdentifier: $0) }
        if let list = chosen, list.allowsContentModifications {
            if reminder.calendar?.calendarIdentifier != list.calendarIdentifier { reminder.calendar = list }
        } else if reminder.calendar == nil {
            guard let list = store.defaultCalendarForNewReminders() else { throw DeviceSourceError.notFound }
            reminder.calendar = list
        }

        if id == nil {
            reminder.title = draft.cleanTitle
            Self.setDue(draft.due, hasTime: draft.dueHasTime, on: reminder)
            reminder.recurrenceRules = Self.rule(for: draft.repeats).map { [$0] }
        } else {
            // Only the fields changed on the form. A new title leaves the repeats and their end as they are.
            let edit = ReminderEdit(draft, from: original ?? ReminderDraft(of: ReminderReader.reminder(from: reminder, personTags: [:])))
            if let title = edit.title { reminder.title = title }
            if let due = edit.due { Self.setDue(due.date, hasTime: due.hasTime, on: reminder) }
            let rule = reminder.recurrenceRules?.first
            if let repeats = edit.repeats {
                reminder.recurrenceRules = Self.rule(for: repeats, end: rule?.recurrenceEnd).map { [$0] }
            } else if edit.movesDay, let rule {
                // "Every week" on a Monday, moved to a Tuesday, is every Tuesday from then. A rule
                // Inglenook can't describe is kept as it is.
                let kind = ReminderReader.repeatKind(of: rule)
                if let moved = Self.rule(for: kind, end: rule.recurrenceEnd) { reminder.recurrenceRules = [moved] }
            }
        }
        try store.save(reminder, commit: true)
        return reminder
    }

    func setReminder(id: String, done: Bool) throws {
        guard remindersAllowed else { throw DeviceSourceError.notAllowed("your reminders") }
        guard let reminder = store.calendarItem(withIdentifier: id) as? EKReminder else { throw DeviceSourceError.notFound }
        reminder.isCompleted = done
        try store.save(reminder, commit: true)
    }

    func deleteReminder(id: String) throws {
        guard remindersAllowed else { throw DeviceSourceError.notAllowed("your reminders") }
        guard let reminder = store.calendarItem(withIdentifier: id) as? EKReminder else { throw DeviceSourceError.notFound }
        try store.remove(reminder, commit: true)
    }

    /// What a reminder held when it was deleted by hand, so Undo can add it back. Held in memory by
    /// the model for a few minutes and never stored (rule 6).
    struct ReminderCopy {
        let title: String
        let listID: String
        let due: DateComponents?
        let start: DateComponents?
        let notes: String?
        let location: String?
        let url: URL?
        let timeZone: TimeZone?
        let priority: Int
        let alarms: [EKAlarm]
        let rules: [EKRecurrenceRule]
        let completed: Date?
    }

    func copyOfReminder(id: String) -> ReminderCopy? {
        guard remindersAllowed, let reminder = store.calendarItem(withIdentifier: id) as? EKReminder,
              let list = reminder.calendar else { return nil }
        return ReminderCopy(
            title: reminder.title ?? "Untitled", listID: list.calendarIdentifier,
            due: reminder.dueDateComponents, start: reminder.startDateComponents,
            notes: reminder.notes, location: reminder.location, url: reminder.url, timeZone: reminder.timeZone,
            priority: reminder.priority,
            alarms: (reminder.alarms ?? []).compactMap { $0.copy() as? EKAlarm },
            rules: (reminder.recurrenceRules ?? []).compactMap { $0.copy() as? EKRecurrenceRule },
            completed: reminder.isCompleted ? reminder.completionDate : nil)
    }

    /// Undo for a delete by hand: adds the reminder back to the list it was in, with its repeats.
    /// Tags, pictures and subtasks don't come back: iOS lets no app read them.
    func restoreReminder(_ copy: ReminderCopy) throws -> String {
        guard remindersAllowed else { throw DeviceSourceError.notAllowed("your reminders") }
        guard let list = store.calendar(withIdentifier: copy.listID), list.allowsContentModifications else {
            throw DeviceSourceError.invalid("The list it was in can no longer be changed, so Inglenook couldn't add \(copy.title) back.")
        }
        let reminder = EKReminder(eventStore: store)
        reminder.calendar = list
        reminder.title = copy.title
        reminder.startDateComponents = copy.start
        reminder.dueDateComponents = copy.due
        reminder.notes = copy.notes
        reminder.location = copy.location
        reminder.url = copy.url
        reminder.timeZone = copy.timeZone
        reminder.priority = copy.priority
        for alarm in copy.alarms { reminder.addAlarm(alarm) }
        reminder.recurrenceRules = copy.rules.isEmpty ? nil : copy.rules
        if let completed = copy.completed { reminder.completionDate = completed }
        try store.save(reminder, commit: true)
        return "Added \(copy.title) back to \(list.title)."
    }

    /// The same, written down for Recently deleted (`DeletedThings`).
    func keptReminder(id: String) -> DeletedReminderCopy? {
        guard let copy = copyOfReminder(id: id) else { return nil }
        return DeletedReminderCopy(title: copy.title, listID: copy.listID, listName: store.calendar(withIdentifier: copy.listID)?.title ?? "", due: copy.due,
                                   start: copy.start, notes: copy.notes, location: copy.location, url: copy.url?.absoluteString,
                                   timeZoneID: copy.timeZone?.identifier, priority: copy.priority, alarms: copy.alarms.map(Self.keptAlarm),
                                   repeats: copy.rules.map(Self.keptRepeat), completed: copy.completed)
    }

    /// Adds a reminder from Recently deleted back.
    /// - Parameter list: where to, when its own list has gone.
    func restoreReminder(_ kept: DeletedReminderCopy, to list: String?) throws -> String {
        try restoreReminder(ReminderCopy(
            title: kept.title, listID: list ?? kept.listID, due: kept.due, start: kept.start, notes: kept.notes, location: kept.location,
            url: kept.url.flatMap(URL.init(string:)), timeZone: kept.timeZoneID.flatMap(TimeZone.init(identifier:)), priority: kept.priority,
            alarms: kept.alarms.compactMap(Self.alarm), rules: kept.repeats.compactMap(Self.rule), completed: kept.completed))
    }

    private static func keptRepeat(_ rule: EKRecurrenceRule) -> KeptRepeat {
        func numbers(_ list: [NSNumber]?) -> [Int] { (list ?? []).map(\.intValue) }
        return KeptRepeat(frequency: rule.frequency.rawValue, interval: rule.interval,
                          weekdays: (rule.daysOfTheWeek ?? []).map { KeptRepeat.Weekday(day: $0.dayOfTheWeek.rawValue, week: $0.weekNumber) },
                          daysOfMonth: numbers(rule.daysOfTheMonth), months: numbers(rule.monthsOfTheYear), weeksOfYear: numbers(rule.weeksOfTheYear),
                          daysOfYear: numbers(rule.daysOfTheYear), positions: numbers(rule.setPositions), until: rule.recurrenceEnd?.endDate,
                          times: rule.recurrenceEnd.flatMap { $0.endDate == nil ? $0.occurrenceCount : nil })
    }

    private static func rule(_ kept: KeptRepeat) -> EKRecurrenceRule? {
        guard let frequency = EKRecurrenceFrequency(rawValue: kept.frequency), kept.interval > 0 else { return nil }
        func numbers(_ list: [Int]) -> [NSNumber]? { list.isEmpty ? nil : list.map { NSNumber(value: $0) } }
        let days = kept.weekdays.compactMap { day in EKWeekday(rawValue: day.day).map { EKRecurrenceDayOfWeek($0, weekNumber: day.week) } }
        let end = kept.until.map { EKRecurrenceEnd(end: $0) } ?? kept.times.flatMap { $0 > 0 ? EKRecurrenceEnd(occurrenceCount: $0) : nil }
        return EKRecurrenceRule(recurrenceWith: frequency, interval: kept.interval, daysOfTheWeek: days.isEmpty ? nil : days,
                                daysOfTheMonth: numbers(kept.daysOfMonth), monthsOfTheYear: numbers(kept.months), weeksOfTheYear: numbers(kept.weeksOfYear),
                                daysOfTheYear: numbers(kept.daysOfYear), setPositions: numbers(kept.positions), end: end)
    }

    /// What a form can change of a reminder, as it is now.
    struct ReminderNow: Equatable {
        let draft: ReminderDraft
        let listID: String?
    }

    func reminderNow(id: String) -> ReminderNow? {
        guard remindersAllowed, let reminder = store.calendarItem(withIdentifier: id) as? EKReminder else { return nil }
        return ReminderNow(draft: ReminderDraft(of: ReminderReader.reminder(from: reminder, personTags: [:])), listID: reminder.calendar?.calendarIdentifier)
    }

    /// Undoes a change made on the form a moment ago. A reminder changed again since is left alone.
    func putBack(_ before: ReminderCopy, over left: ReminderNow, id: String) throws {
        guard remindersAllowed else { throw DeviceSourceError.notAllowed("your reminders") }
        guard let reminder = store.calendarItem(withIdentifier: id) as? EKReminder else { throw DeviceSourceError.notFound }
        guard reminderNow(id: id) == left else {
            throw DeviceSourceError.invalid("\(reminder.title ?? "That reminder") has been changed since, so Inglenook left it alone. Change it in To do.")
        }
        if reminder.calendar?.calendarIdentifier != before.listID, let list = store.calendar(withIdentifier: before.listID), list.allowsContentModifications {
            reminder.calendar = list
        }
        reminder.title = before.title
        reminder.startDateComponents = before.start
        reminder.dueDateComponents = before.due
        for alarm in reminder.alarms ?? [] { reminder.removeAlarm(alarm) }
        for alarm in before.alarms { reminder.addAlarm(alarm) }
        reminder.recurrenceRules = before.rules.isEmpty ? nil : before.rules
        try store.save(reminder, commit: true)
    }

    // MARK: A Reminders list kept in step with the shopping list (ListBridge, docs/plans/meals.md section 7)

    /// The open reminders on one list. Throws when the list can't be read, so a failed read is
    /// never mistaken for an empty list.
    func openListItems(listID: String) async throws -> [OutsideItem] {
        guard remindersAllowed else { throw DeviceSourceError.notAllowed("your reminders") }
        guard let list = store.calendar(withIdentifier: listID) else { throw DeviceSourceError.notFound }
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: [list])
        let found: [OutsideItem]? = await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { reminders in
                // Copied to plain values here, so no EventKit object crosses to another thread.
                continuation.resume(returning: reminders?.prefix(500).map {
                    OutsideItem(id: $0.calendarItemIdentifier, text: $0.title ?? "")
                })
            }
        }
        guard let found else { throw DeviceSourceError.notFound }
        return found
    }

    /// Adds one line to the list and returns the reminder's id.
    func addListItem(_ text: String, listID: String) throws -> String {
        guard remindersAllowed else { throw DeviceSourceError.notAllowed("your reminders") }
        guard let list = store.calendar(withIdentifier: listID), list.allowsContentModifications else { throw DeviceSourceError.notFound }
        let reminder = EKReminder(eventStore: store)
        reminder.calendar = list
        reminder.title = text
        try store.save(reminder, commit: true)
        return reminder.calendarItemIdentifier
    }

    private func calendar(forPerson person: String?, personTags: [String: String], type: EKEntityType) -> EKCalendar? {
        guard let person, !person.isEmpty else { return nil }
        let ids = personTags.filter { $0.value.caseInsensitiveCompare(person) == .orderedSame }.map(\.key)
        return store.calendars(for: type).first { ids.contains($0.calendarIdentifier) && $0.allowsContentModifications }
    }

    /// Accepts "2026-12-09T17:00:00Z", "2026-12-09T17:00:00+00:00", "2026-12-09T17:00" in local
    /// time, or a date alone (`ProposedDate.parse`).
    static func date(_ text: String?) -> Date? {
        ProposedDate.parse(text)
    }
}

/// EventKit as an `OccurrenceStore`, so the app finds an occurrence with the same code the core
/// tests run against a fake calendar.
struct EventKitOccurrences: OccurrenceStore {
    let store: EKEventStore

    /// The only look-up by identifier alone for events. For a repeating event it gives the first day
    /// of the series, which `OccurrenceResolver` uses to learn that it repeats, and never acts on.
    func firstOccurrence(withIdentifier identifier: String) -> EKEvent? {
        store.event(withIdentifier: identifier)
    }

    func occurrences(from start: Date, to end: Date, calendarID: String?) -> [EKEvent] {
        var calendars: [EKCalendar]?
        if let calendarID {
            guard let calendar = store.calendar(withIdentifier: calendarID) else { return [] }
            calendars = [calendar]
        }
        return store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: calendars))
    }

    func facts(of event: EKEvent) -> OccurrenceFacts {
        OccurrenceFacts(identifier: event.eventIdentifier ?? event.calendarItemIdentifier,
                        occurrenceDate: event.occurrenceDate ?? event.startDate,
                        start: event.startDate, end: event.endDate, isAllDay: event.isAllDay,
                        repeats: event.hasRecurrenceRules || event.isDetached,
                        calendarID: event.calendar.calendarIdentifier, title: event.title ?? "Untitled")
    }
}
