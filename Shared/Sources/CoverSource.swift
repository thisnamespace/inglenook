import EventKit
import Foundation
import InglenookCore

/// The calendar's side of Show the family as: the plain event the family sees, written with a name and a time and
/// nothing else, and the real one kept in a calendar that is Only me (`FamilyCover`). Only on the person's own tap,
/// but for a move that keeps the plain one in step (`CoverRules.step`).
extension DeviceSources {
    /// Adds the plain event and returns its id. The draft holds no notes, place or alert, and none is written.
    func addCover(_ draft: EventDraft, to calendarID: String) throws -> String {
        guard calendarAllowed else { throw DeviceSourceError.notAllowed("your calendars") }
        guard let calendar = store.calendar(withIdentifier: calendarID), CalendarReader.mayChange(calendar) else {
            throw DeviceSourceError.invalid("The family's calendar can't be changed from here. Choose another.")
        }
        let event = EKEvent(eventStore: store)
        event.title = draft.cleanTitle
        event.isAllDay = draft.isAllDay
        event.startDate = draft.start
        event.endDate = draft.end
        event.calendar = calendar
        try store.save(event, span: .thisEvent, commit: true)
        return CalendarReader.reference(of: event)
    }

    /// Moves the plain event, and changes nothing else about it. Returns its id, which carries its day.
    func moveCover(_ id: String, start: Date, end: Date, isAllDay: Bool) throws -> String {
        let event = try occurrence(id)
        guard event.calendar.allowsContentModifications else { throw DeviceSourceError.readOnly }
        event.isAllDay = isAllDay
        event.startDate = start
        event.endDate = end
        try store.save(event, span: .thisEvent, commit: true)
        return CalendarReader.reference(of: event)
    }

    /// Changes what the family sees it called.
    func renameCover(_ id: String, to words: String) throws {
        let event = try occurrence(id)
        guard event.calendar.allowsContentModifications else { throw DeviceSourceError.readOnly }
        event.title = words
        try store.save(event, span: .thisEvent, commit: true)
    }

    /// Moves an event into a calendar that is Only me and returns it as it is there. A series can't go: iOS would move
    /// every day of it, and an invitation belongs to whoever sent it.
    func keepPrivate(_ id: String, in calendarID: String, personTags: [String: String]) throws -> FamilyEvent {
        let event = try occurrence(id)
        guard event.calendar.calendarIdentifier != calendarID else { return CalendarReader.read([event], personTags: personTags)[0] }
        guard !event.hasRecurrenceRules, !event.isDetached else {
            throw DeviceSourceError.invalid("It repeats, so Inglenook can't move it. Move it to a calendar that is Only me in Apple's Calendar first. Nothing was changed.")
        }
        guard event.calendar.allowsContentModifications, let calendar = store.calendar(withIdentifier: calendarID), calendar.allowsContentModifications else {
            throw DeviceSourceError.invalid("That event is in a calendar that can't be changed. Nothing was changed.")
        }
        event.calendar = calendar
        try store.save(event, span: .thisEvent, commit: true)
        return CalendarReader.read([event], personTags: personTags)[0]
    }

    /// One of the two, as it is now. A calendar that isn't on this device any more says nothing about its events.
    func look(for id: String, in calendarID: String, byDay: Bool) -> (seen: CoverRules.Seen, cancelled: Bool, calendar: String) {
        guard calendarAllowed, store.calendar(withIdentifier: calendarID) != nil else { return (.cantTell, false, calendarID) }
        let token = EventOccurrenceRef(token: id)
        switch lookForEvent(byDay ? token : EventOccurrenceRef(identifier: token.identifier, day: nil)) {
        case .cantTell: return (.cantTell, false, calendarID)
        case .gone: return (.gone, false, calendarID)
        case .here:
            guard let event = try? occurrence(id) else { return (.cantTell, false, calendarID) }
            return (.here(start: event.startDate, end: event.endDate, isAllDay: event.isAllDay), event.status == .canceled,
                    event.calendar.calendarIdentifier)
        }
    }
}
