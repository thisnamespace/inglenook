import EventKit
import Foundation
import InglenookCore

extension DeviceSources {
    /// Adds a day out the person chose, to the calendar new events go in, and gives its id so one Undo takes it
    /// back. The alerts are Calendar's own, at most two.
    func addDayOut(_ draft: EventDraft, alertsAt: [Date]) throws -> (message: String, id: String) {
        guard calendarAllowed else { throw DeviceSourceError.notAllowed("your calendars") }
        if let problem = draft.problems.first { throw DeviceSourceError.invalid(problem) }
        guard let calendar = store.defaultCalendarForNewEvents, calendar.allowsContentModifications else { throw DeviceSourceError.notFound }
        let event = EKEvent(eventStore: store)
        event.title = draft.cleanTitle
        event.startDate = draft.start
        event.endDate = draft.end
        if let place = draft.location, !place.isEmpty { event.location = place }
        if let notes = draft.notes, !notes.isEmpty { event.notes = notes }
        event.calendar = calendar
        for date in alertsAt.prefix(EventAlert.most) { event.addAlarm(EKAlarm(relativeOffset: date.timeIntervalSince(draft.start))) }
        try store.save(event, span: .thisEvent, commit: true)
        return ("Added \(draft.cleanTitle) to \(calendar.title)", CalendarReader.reference(of: event))
    }
}
