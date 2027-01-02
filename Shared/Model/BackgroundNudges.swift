#if os(iOS)
import BackgroundTasks
import EventKit
import Foundation
import InglenookCore

/// Rebuilds the morning briefing and catches a clash added while Inglenook hasn't been opened.
/// iOS runs this as a background app refresh, when it chooses. Like the widget, it reads only the
/// calendar and reminders, live, and the small `LockScreenSettings` file: it never opens the vault,
/// runs a skill or asks a brain, and everything it schedules is worded at the briefing level. It
/// runs while the briefing is on; the clash check only while new-clash nudges are on too, which is
/// when that file holds the keys of clashes already seen.
enum BackgroundNudges {
    /// Also listed under `BGTaskSchedulerPermittedIdentifiers` in project.yml.
    static let identifier = "com.thisnamespace.inglenook.nudges"
    /// The soonest iOS may run the next check. iOS decides when it actually runs.
    static let interval: TimeInterval = 60 * 60

    /// Asks iOS for the next check, or cancels it when the briefing is off.
    static func schedule(settings: LockScreenSettings = LockScreenStore.load()) {
        let scheduler = BGTaskScheduler.shared
        guard settings.level != .off else {
            scheduler.cancel(taskRequestWithIdentifier: identifier)
            return
        }
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: interval)
        // Fails in the Simulator, which doesn't run background tasks, and with Background App
        // Refresh off. Either way there is simply no check until Inglenook is next opened.
        scheduler.submitTaskRequest(request) { _ in }
    }

    static func run(now: Date = Date()) async {
        let settings = LockScreenStore.load()
        schedule(settings: settings)
        guard settings.level != .off else { return }
        let calendar = Calendar.current
        // The same 7 days the app reads, so both see the same clashes.
        let start = calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: 7, to: start) ?? start
        let store = EKEventStore()
        // The calendars hidden in Inglenook are left out, as the app leaves them out.
        // Each event in no one's calendar goes to whoever "Who is it for?" chose, so clashes match the app's.
        let events = settings.withOwners(CalendarReader.events(store: store, from: start, to: end, personTags: settings.personTags,
                                                               hidden: settings.hidden, leavingOut: settings.onlyMe))
        let plan = CalendarReader.allowed ? NudgeBuilder.background(now: now, lockScreen: settings, events: events, calendar: calendar) : nil
        // A clash for a later day is said in the morning message. One before then comes by itself.
        let folded = DailyMessage.fold(plan?.nudges ?? [], briefing: BriefingSettings(level: settings.level, hour: settings.hour, minute: settings.minute),
                                       now: now, calendar: calendar)
        let morning = (settings.morning ?? LockScreenMorning()).updated(with: folded.notes, clashes: plan?.history.knownClashes)
        let isSaid = await rebuildBriefing(settings: settings, morning: morning, events: events, store: store, now: now, calendar: calendar)
        await WatchLink.shared.changed()
        guard let plan else { return }

        var taken = await NudgeScheduler.add(folded.alone, now: now, calendar: calendar)
        if isSaid { taken.formUnion(Set(plan.nudges.map(\.key)).subtracting(folded.alone.map(\.key))) }
        var history = plan.history
        // A nudge iOS didn't take, such as with notifications off, isn't remembered as sent. One an
        // earlier run set still is.
        let before = settings.clashNudges?.scheduled ?? [:]
        history.scheduled = history.scheduled.filter { $0.value <= now || taken.contains($0.key) || before[$0.key] != nil }

        // Read again just before writing, in case Inglenook changed the file meanwhile. If the
        // briefing or the switch went off, there is nothing to keep.
        var latest = LockScreenStore.load()
        guard latest.level == settings.level, latest.clashNudges != nil else { return }
        let old = latest
        latest.clashNudges = history
        if isSaid, latest.morning == settings.morning { latest.morning = morning.isEmpty ? nil : morning }
        if latest != old { LockScreenStore.save(latest) }
    }

    /// The next 7 mornings again, from what was read just now, so a morning isn't made from what
    /// was read when Inglenook was last opened. Chores only while Reminders are on in Inglenook;
    /// the evening's meal from the copy outside the lock, which holds names only at Titles, times
    /// and names. With calendar access gone, each morning says it can't read them.
    /// Returns whether iOS took them.
    static func rebuildBriefing(settings: LockScreenSettings, morning: LockScreenMorning, events: [FamilyEvent], store: EKEventStore, now: Date,
                                calendar: Calendar) async -> Bool {
        let chores: [FamilyReminder]? = settings.remindersReadable
            ? await ReminderReader.current(store: store, personTags: settings.personTags, now: now, leavingOut: settings.onlyMe) : nil
        // Read again after the wait, in case Inglenook turned the briefing off or changed it meanwhile.
        let latest = LockScreenStore.load()
        guard latest.level == settings.level, latest.hour == settings.hour, latest.minute == settings.minute else { return false }
        let leaveBy = LeaveByPlanner.times(fromLockScreen: latest.leaveBy, events: events)
        // Birthdays and the like up to three weeks ahead, never from a calendar that is Only me.
        let birthdays = Set(store.calendars(for: .event).filter { $0.type == .birthday }.map(\.calendarIdentifier))
        let far = calendar.date(byAdding: .day, value: Occasions.readAhead, to: now) ?? now
        let occasions = CalendarReader.events(store: store, from: now, to: far, personTags: [:], hidden: latest.hidden, leavingOut: latest.onlyMe)
            .filter { Occasions.kind(of: $0, birthdayCalendarIDs: birthdays) != nil }
        return await BriefingScheduler.reschedule(
            level: latest.level, hour: latest.hour, minute: latest.minute, events: events, leaveBy: leaveBy,
            weekCycle: latest.weekCycle, calendarsReadable: CalendarReader.allowed, chores: chores,
            remindersReadable: ReminderReader.allowed, meals: latest.meals, evening: latest.evening ?? .standard, occasions: occasions,
            birthdayCalendarIDs: birthdays, morning: morning, now: now, calendar: calendar)
    }
}
#endif
