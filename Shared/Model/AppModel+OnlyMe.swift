import Foundation
import InglenookCore

/// Only me (Michael, 26 Dec 2026): what is private stays on Today on this phone, marked, and off
/// everything anyone else may see. Every screen, notification and send that others may see reads these
/// and never `events` or `reminders`.
extension AppModel {
    var eventsForOthers: [FamilyEvent] { vault.eventsForOthers(events + dayDesk.covers) }
    var remindersForOthers: [FamilyReminder] { vault.onlyMe.forOthers(reminders) }
    /// Worked out from what others may see, so a clash never hints at something private.
    var clashesForOthers: [Clash] { ClashDetector.clashes(in: eventsForOthers) }

    /// A reminder's title for the Lock Screen, or nil when its list is Only me.
    func titleForOthers(_ reminder: FamilyReminder) -> String? {
        vault.onlyMe.isPrivate(reminder) ? nil : reminder.title
    }

    /// Makes a calendar or list called Private and marks it Only me.
    func makePrivate(list: Bool) async throws {
        guard list ? canWriteReminders : canWriteCalendar else {
            throw list ? DeviceSourceError.remindersReadOnly : DeviceSourceError.readOnly
        }
        let id = try sources.makePrivate(list: list)
        await setOnlyMe(id, on: true)
    }

    /// Marks a calendar or list, or takes the mark away. What is outside the lock changes at once.
    func setOnlyMe(_ calendarID: String, on: Bool) async {
        update { vault in
            if on { vault.onlyMe.calendars.insert(calendarID) } else { vault.onlyMe.calendars.remove(calendarID) }
        }
        await syncBriefing()
        await syncCheckIns()
    }

    func setOnlyMe(_ kind: OnlyMeKind, _ itemID: String, on: Bool) {
        update { vault in
            if on { vault.onlyMe.set(OnlyMeMark(kind: kind, itemID: itemID)) } else { vault.onlyMe.clear(kind, itemID) }
        }
    }

    /// Where "Only me" on an event puts it: the first private calendar that can be written to.
    var privateCalendarID: String? {
        sources.calendarsForOnlyMe(list: false).first { vault.onlyMe.calendars.contains($0.id) }?.id
    }
}
