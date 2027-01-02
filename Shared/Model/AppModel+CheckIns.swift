import Foundation
import InglenookCore
import UserNotifications
#if os(iOS)
import WidgetKit
#endif

/// Check-ins: questions Inglenook asks on the days they apply, kept in the vault, with the chain of
/// asks handed to iOS while unlocked. Plain code, no brain (rule 12). Your own tick needs no
/// validator; nothing a brain says can mark a check-in done (rule 4).
extension AppModel {
    /// The check-ins as they behave now: with an Extra support feature off, one that used it asks
    /// once or is a single question. `vault.checkIns` holds them as saved.
    var checkIns: [CheckIn] { vault.checkIns.map(vault.extraSupport.applied(to:)) }

    /// Those this device asks. The others are asked on another of the person's devices, and can still be
    /// answered here.
    var checkInsAskedHere: [CheckIn] { checkIns.filter { vault.asksHere($0) } }

    var extraSupport: ExtraSupport { vault.extraSupport }

    /// The setup question's answer, or the main switch: on turns on the recommended set.
    func setExtraSupport(on: Bool) async {
        update { $0.extraSupport = ExtraSupport(asked: true, features: on ? ExtraSupport.recommended : []) }
        await syncCheckIns()
    }

    func setExtraSupport(_ feature: ExtraSupportFeature, on: Bool) async {
        update { vault in
            vault.extraSupport.asked = true
            if on { vault.extraSupport.features.insert(feature) } else { vault.extraSupport.features.remove(feature) }
        }
        await syncCheckIns()
    }

    func checkInState(_ checkIn: CheckIn, now: Date = HomeClock.now) -> CheckInState {
        vault.checkInLog.state(of: checkIn, on: now, now: now, calendar: .current)
    }

    /// Due today, in the order of their first ask.
    var checkInsToday: [CheckIn] {
        let now = HomeClock.now
        return checkIns.filter { checkIn in
            if case .notDue = checkInState(checkIn, now: now) { return false }
            return true
        }.sorted { ($0.start, $0.id) < ($1.start, $1.id) }
    }

    /// Those asking now, which home shows even with check-ins off it.
    var checkInsAskingNow: [CheckIn] {
        let now = HomeClock.now
        let end = CheckInPlanner.lastEventEnds(events, calendar: .current)[CheckInPlanner.stamp(now, .current)]
        return checkInsToday.filter { vault.checkInLog.isAsking($0, lastEventEnd: end, now: now, calendar: .current) }
    }

    var checkInsTodayLine: String? {
        CheckInPlanner.todayLine(checkIns: checkIns, log: vault.checkInLog, now: HomeClock.now, calendar: .current)
    }

    /// The question to show. A reminder-backed check-in's title is read live, never kept.
    func checkInTitle(_ checkIn: CheckIn) -> String {
        switch checkIn.subject {
        case .own(let question): question
        case .reminder(let id): reminders.first { $0.id == id }?.title ?? "A reminder"
        }
    }

    func saveCheckIn(_ checkIn: CheckIn) async {
        // Saved before iOS asks about notifications, so a lock while its sheet is up loses nothing.
        update { vault in
            if let index = vault.checkIns.firstIndex(where: { $0.id == checkIn.id }) {
                vault.checkIns[index] = checkIn
            } else {
                vault.checkIns.append(checkIn)
            }
        }
        let mark = openMark
        if !isUITest { _ = await BriefingScheduler.requestPermission() }
        guard stillOpen(mark) else { return }
        await syncCheckIns()
    }

    /// Deletes the check-in and everything recorded for it.
    func deleteCheckIn(_ checkIn: CheckIn) async {
        update { vault in
            vault.checkIns.removeAll { $0.id == checkIn.id }
            vault.checkInLog.forget(checkIn.id)
            vault.suggestionSkips[checkIn.id] = nil
            vault.checkInTrials.removeAll { $0.checkInID == checkIn.id }
        }
        await syncCheckIns()
    }

    /// Done, Ask me later or Skip today, for today. Returns a sentence if it couldn't be recorded.
    @discardableResult
    func answer(_ answer: CheckInAnswer, for checkIn: CheckIn, now: Date = Date()) async -> String? {
        var log = vault.checkInLog
        do {
            try log.answer(answer, for: checkIn, now: now, calendar: .current)
        } catch CheckInError.alreadyDone {
            return "This was already marked done today."
        } catch {
            return "This check-in isn't due today."
        }
        update { $0.checkInLog = log }
        if !isUITest {
            CheckInScheduler.removeDelivered(checkIn, on: now)
            #if os(iOS)
            // Any answer stops the alarm, Ask me later included, even one given after the last time.
            await CheckInAlarmScheduler.cancel(checkInID: checkIn.id, day: CheckInPlanner.stamp(now, .current))
            #endif
        }
        await syncCheckIns()
        return nil
    }

    /// Done on a check-in: a routine ticks the step showing and moves on; the last step, or a check-in
    /// with no steps, records Done for the day. Returns a sentence if it couldn't be recorded.
    @discardableResult
    func completeStep(_ checkIn: CheckIn, at: Date = Date(), now: Date = Date()) async -> String? {
        guard !checkIn.routineSteps.isEmpty else { return await answer(.done(at: at), for: checkIn, now: now) }
        var log = vault.checkInLog
        let finished: Bool
        do {
            finished = try log.completeStep(checkIn, at: at, now: now, calendar: .current)
        } catch CheckInError.alreadyDone {
            return "This was already marked done today."
        } catch {
            return "This check-in isn't due today."
        }
        update { $0.checkInLog = log }
        if finished, !isUITest { CheckInScheduler.removeDelivered(checkIn, on: now) }
        await syncCheckIns()
        return nil
    }

    /// "Breakfast, 2 of 3" while a routine waits today.
    func checkInStepLine(_ checkIn: CheckIn, now: Date = HomeClock.now) -> String? {
        guard let index = vault.checkInLog.currentStep(of: checkIn, now: now, calendar: .current) else { return nil }
        let steps = checkIn.routineSteps
        return "\(steps[index]), \(index + 1) of \(steps.count)"
    }

    func undoCheckIn(_ checkIn: CheckIn, now: Date = Date()) async {
        update { $0.checkInLog.undo(checkIn, now: now, calendar: .current) }
        await syncCheckIns()
    }

    /// A past day, by hand: done at a time, or missed. Labelled Added later.
    func correctCheckIn(_ checkIn: CheckIn, day: Date, doneAt: Date?) async {
        var log = vault.checkInLog
        guard (try? log.correct(checkIn, day: day, doneAt: doneAt, now: Date(), calendar: .current)) != nil else { return }
        update { $0.checkInLog = log }
    }

    /// The time the next ask after a later goes off: in 10, 30 or 60 minutes, or when the next
    /// event today ends.
    func afterNextEvent(now: Date = Date()) -> Date? {
        events.filter { !$0.isAllDay && $0.start > now && Calendar.current.isDate($0.start, inSameDayAs: now) }
            .min { $0.start < $1.start }?.end
    }

    /// Takes in a button pressed on a notification, once Inglenook is unlocked. An answer for a
    /// day that has passed is dropped: the day is closed.
    func takeCheckInResponse() async {
        guard state == .unlocked, let response = NotificationResponder.shared.pendingCheckIn else { return }
        NotificationResponder.shared.pendingCheckIn = nil
        guard let action = response.action,
              let checkIn = checkIns.first(where: { $0.id == response.checkInID }),
              response.day == CheckInPlanner.stamp(response.at, .current) else { return }
        switch action {
        case .done, .tick: await completeStep(checkIn, at: response.at, now: response.at)
        case .skip: await answer(.skip(at: response.at), for: checkIn, now: response.at)
        case .later: await answer(.later(until: response.at.addingTimeInterval(10 * 60)), for: checkIn, now: response.at)
        }
    }

    /// How long history is kept. A shorter time deletes the older days at once.
    func setCheckInHistory(_ length: CheckInHistoryLength) async {
        update { $0.checkInHistory = length }
        await syncCheckIns()
    }

    // MARK: Learning what works

    /// True when Learning what works is on in Extra support and learning from check-ins isn't Off
    /// in What Inglenook knows. Otherwise nothing is counted or offered, and no brain is shown counts.
    var checkInLearningOn: Bool {
        extraSupport.has(.learning) && vault.policy.learning.mode(for: .checkIns) != .off
    }

    /// The one change on offer for a check-in, if its history shows one, Not now isn't in force
    /// and no trial is running for it.
    func checkInSuggestion(_ checkIn: CheckIn, now: Date = Date()) -> CheckInSuggestion? {
        guard checkInLearningOn, checkInTrial(checkIn.id) == nil else { return nil }
        return CheckInPatterns.suggestion(checkIn, log: vault.checkInLog, skippedUntil: vault.suggestionSkips[checkIn.id],
                                          now: now, calendar: .current)
    }

    /// The user chose the change for good: it is made, and nothing else about the check-in changes.
    func accept(_ suggestion: CheckInSuggestion) async {
        guard let checkIn = vault.checkIns.first(where: { $0.id == suggestion.checkInID }),
              let changed = suggestion.change.applied(to: checkIn) else { return }
        await saveCheckIn(changed)
    }

    /// The user chose to try the change for 7 days. Returns a sentence if it couldn't start.
    @discardableResult
    func tryFor7Days(_ suggestion: CheckInSuggestion, now: Date = Date()) async -> String? {
        await startTrial(suggestion.change, checkInID: suggestion.checkInID, suggestedBy: nil, now: now)
    }

    /// Starts a 7 day trial of a change, from the user's own tap: on Inglenook's offer, or on Confirm
    /// under a brain's proposal. Returns a sentence if it couldn't start, otherwise nil.
    func startTrial(_ change: CheckInChange, checkInID: String, suggestedBy: String?, now: Date = Date()) async -> String? {
        guard let checkIn = vault.checkIns.first(where: { $0.id == checkInID }) else {
            return "That check-in has been deleted."
        }
        guard checkInTrial(checkInID) == nil else { return "A trial is already running for this check-in." }
        guard let started = CheckInTrials.start(change, on: checkIn, running: vault.checkInTrials, now: now,
                                                suggestedBy: suggestedBy) else {
            return "That change doesn't fit this check-in's times."
        }
        update { $0.checkInTrials.append(started.trial) }
        await saveCheckIn(started.checkIn)
        return nil
    }

    func checkInTrial(_ checkInID: String) -> CheckInTrial? {
        vault.checkInTrials.first { $0.checkInID == checkInID }
    }

    /// Keep, at the end of a trial or before: the change stays, and the trial is closed.
    func keep(_ trial: CheckInTrial) {
        update { $0.checkInTrials.removeAll { $0.checkInID == trial.checkInID } }
    }

    /// Go back: the check-in returns to what it was before the trial, and the trial is closed.
    func goBack(_ trial: CheckInTrial) async {
        update { $0.checkInTrials.removeAll { $0.checkInID == trial.checkInID } }
        guard let checkIn = vault.checkIns.first(where: { $0.id == trial.checkInID }) else { return }
        await saveCheckIn(trial.before.restored(in: checkIn))
    }

    /// A note and a planned length on one day. The user's own words, kept in the vault.
    func annotate(_ checkIn: CheckIn, day: String, note: String?, planned: Int?) {
        update { $0.checkInLog.annotate(checkIn.id, day: day, note: note, planned: planned) }
    }

    /// Deletes what was recorded for a past day. It stays as a bare Not marked.
    func clearDay(_ checkIn: CheckIn, day: String) {
        update { $0.checkInLog.clear(checkIn.id, day: day, now: Date(), calendar: .current) }
    }

    /// Deletes every past day of a check-in. Its history starts again today, so the deleted days
    /// aren't written up again as Not marked.
    func clearHistory(_ checkIn: CheckIn) async {
        let now = Date()
        update { vault in
            vault.checkInLog.clearHistory(checkIn.id, now: now, calendar: .current)
            if let index = vault.checkIns.firstIndex(where: { $0.id == checkIn.id }) {
                vault.checkIns[index].created = max(vault.checkIns[index].created, Calendar.current.startOfDay(for: now))
            }
            vault.checkInTrials.removeAll { $0.checkInID == checkIn.id }
            vault.suggestionSkips[checkIn.id] = nil
        }
        await syncCheckIns()
    }

    /// True when "Ask for a suggestion" can be offered: a brain is set up, learning from
    /// check-ins is on, and Check-ins is set to Read and write in Connections.
    var canAskForCheckInSuggestion: Bool {
        brainAvailable(for: .checkInSuggestions) && checkInLearningOn && vault.policy.allows(.write, on: .checkIns)
    }

    /// What a brain may be shown of check-ins: nothing unless Check-ins can be read. `ContextGate`
    /// then cuts it to the brain's visibility.
    func checkInContext() -> [ContextItem] {
        guard vault.policy.allows(.read, on: .checkIns) else { return [] }
        var titles: [String: String] = [:]
        for checkIn in checkIns { titles[checkIn.id] = checkInTitle(checkIn) }
        return CheckInLearning.contextItems(checkIns: checkIns, titles: titles, log: vault.checkInLog,
                                            trials: vault.checkInTrials, counting: checkInLearningOn, calendar: .current)
    }

    /// The card under Waiting for you for a brain's change: the check-in by name, read live, the
    /// change against what it is now, and what Inglenook has counted, with the counts. Refused when
    /// the check-in can't be found, the change can't apply, or a trial is already running.
    func checkInProposal(_ action: ProposedAction, askedBy who: String) -> Result<String, PastedRefusal> {
        guard let checkIn = vault.checkIns.first(where: { $0.id == action.arguments["checkInID"] }) else {
            return .failure(PastedRefusal("\(who) named a check-in Inglenook can't find"))
        }
        guard let change = CheckInChange.parse(action.arguments), change.applied(to: checkIn) != nil else {
            return .failure(PastedRefusal("\(who) suggested a change that doesn't fit that check-in's times"))
        }
        guard checkInTrial(checkIn.id) == nil else {
            return .failure(PastedRefusal("A trial is already running for that check-in"))
        }
        let counted = CheckInPatterns.lines(checkIn, log: vault.checkInLog, calendar: .current)
        let evidence = counted.isEmpty
            ? "Inglenook has fewer than \(CheckInPatterns.minimumEntries) days of this check-in to count."
            : "Counted by Inglenook: " + counted.joined(separator: " ")
        let title = ProposalSentence.clean(checkInTitle(checkIn))
        return .success("Try for \(CheckInTrial.days) days: \(title), \(change.sentence(for: checkIn)). \(evidence)")
    }

    /// A trial that has run its 7 days, waiting for Keep or Go back.
    var finishedTrials: [CheckInTrial] {
        let now = Date()
        return vault.checkInTrials.filter { $0.isOver(now: now, calendar: .current) }
    }

    /// Not now: the offer stays away for a month.
    func skip(_ suggestion: CheckInSuggestion, now: Date = Date()) {
        update { $0.suggestionSkips[suggestion.checkInID] = CheckInPatterns.skipUntil(from: now, calendar: .current) }
    }

    /// What may sit outside the vault now: the briefing's settings, and the check-ins due over the
    /// next days so the widget and Siri can mark one done. The question goes only at Titles, times
    /// and names; with the briefing off, nothing does.
    var lockScreenNow: LockScreenSettings {
        var outside = vault.lockScreenSettings
        guard outside.level != .off else { return outside }
        var titles: [String: String] = [:]
        for reminder in remindersForOthers { titles[reminder.id] = reminder.title }
        let items = CheckInPlanner.lockScreenItems(checkIns: checkIns, log: vault.checkInLog, level: outside.level,
                                                   titles: titles, now: Date(), days: CheckInScheduler.daysAhead, calendar: .current)
        outside.checkIns = items.isEmpty ? nil : items
        outside.leaveBy = LeaveByPlanner.lockScreenCopy(events: eventsForOthers, times: leaveByTimes, level: outside.level)
        // The next few days' meals, for the widget. Only at Titles, times and names (rule 10).
        outside.meals = vault.meals.lockScreenMeals(people: mealPeople, level: outside.level, now: Date(), calendar: .current)
        // While Apple Watch is on, its two switches, so the watch is kept up to date while Inglenook is locked.
        outside.watch = Self.offersWatch ? vault.lockScreenWatch : nil
        // What is due next, for the bills widget: days, and titles at Titles, times and names. Never an amount.
        outside.bills = remindersOn ? BillsBoard.outside(dueItemsForOthers, level: outside.level, now: Date(), calendar: .current) : nil
        // What the morning message says besides the day, so it can be set again while Inglenook is locked.
        outside.morning = morningOutside
        return outside
    }

    /// The asks to hand iOS, worded at the level allowed outside the lock: with the briefing off,
    /// a check-in says only that one is waiting. Each day's first ask comes before any repeat,
    /// and the last day planned says to open Inglenook to keep them coming.
    func plannedCheckInAsks(log: CheckInLog, now: Date = Date()) -> [CheckInAsk] {
        var titles: [String: String] = [:]
        for reminder in remindersForOthers { titles[reminder.id] = reminder.title }
        return CheckInPlanner.plan(checkIns: checkInsAskedHere, now: now, log: log, level: vault.lockScreenSettings.level,
                                   titles: titles,
                                   // Only the end times, for check-ins that wait for the day's last event.
                                   lastEventEnds: CheckInPlanner.lastEventEnds(events, calendar: .current),
                                   days: CheckInScheduler.daysAhead, alarms: checkInAlarmsReady, calendar: .current)
    }

    /// The last ask planned for each check-in, by its id, for "Planned until" in To do, Check-ins.
    var checkInsPlannedUntil: [String: Date] {
        CheckInPlanner.plannedUntil(plannedCheckInAsks(log: vault.checkInLog))
    }

    /// False when notifications are off for Inglenook, so no check-in can ask. True in UI tests.
    func checkInNotificationsAllowed() async -> Bool {
        guard !isUITest else { return true }
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        return status == .authorized || status == .provisional
    }

    /// Writes the small file outside the vault again, if what may sit there changed, and has the
    /// widget read it. Nothing while locked: what goes there comes from the vault.
    func syncLockScreenFile() {
        guard state == .unlocked, !isUITest else { return }
        let outside = lockScreenNow
        guard outside != LockScreenStore.load() else { return }
        LockScreenStore.save(outside)
        #if os(iOS)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }

    /// Takes in Done pressed while locked, closes past days, takes in chores ticked in Reminders,
    /// and hands iOS the asks to come.
    func syncCheckIns() async {
        guard state == .unlocked else { return }
        let mark = openMark
        let now = Date(), calendar = Calendar.current
        var log = vault.checkInLog
        // The ledger first, so a day ticked from the lock screen isn't closed as Not marked.
        let ticked = CheckInLedgerStore.take()
        if !ticked.isEmpty {
            log.absorb(ledger: ticked, checkIns: checkIns, now: now, calendar: calendar)
            if log != vault.checkInLog { update { $0.checkInLog = log } }
            CheckInLedgerStore.clearTaken()
        }
        log.absorb(reminders: remindersOn ? reminders : [], checkIns: checkIns, now: now, calendar: calendar)
        // A day is closed by the device that asked: another may not have heard the answer yet.
        log.close(checkIns: checkInsAskedHere, now: now, calendar: calendar, keepDays: vault.checkInHistory.days)
        if log != vault.checkInLog { update { $0.checkInLog = log } }
        guard !isUITest else { return }

        var titles: [String: String] = [:]
        for reminder in reminders { titles[reminder.id] = reminder.title }
        let asks = plannedCheckInAsks(log: log, now: now)
        for checkIn in checkInsAskedHere {
            log.noteAsks(asks.filter { $0.checkInID == checkIn.id }.map(\.fire), for: checkIn, now: now, calendar: calendar)
        }
        if log != vault.checkInLog { update { $0.checkInLog = log } }
        // Before the clips, which can take a while to make: an answer should stop an alarm at once.
        syncCheckInAlarms(now: now)
        let routines = Set(checkIns.filter { $0.routineSteps.count > 1 }.map(\.id))
        // The spoken clips for voice steps, worded at the same level. Made here, while unlocked;
        // one no longer wanted, as when its check-in is deleted, is removed.
        var sounds: [String: String] = [:]
        #if os(iOS)
        let clips = CheckInPlanner.clips(checkIns: checkInsAskedHere, level: vault.lockScreenSettings.level, titles: titles) + workoutClips
        let made = await CheckInClipStore.sync(clips, voice: VoiceLibrary.voice(saved: vault.voice.identifier))
        guard stillOpen(mark) else { return }
        for clip in clips where made.contains(clip.file) {
            sounds[CheckInScheduler.soundKey(clip.checkInID, clip.step)] = clip.file
        }
        #endif
        for checkIn in checkInsAskedHere {
            guard let chime = checkIn.chime, chime.url != nil else { continue }
            // The first step's sound, and that of a spoken one with no clip.
            for step in CheckInStep.allCases where sounds[CheckInScheduler.soundKey(checkIn.id, step)] == nil {
                sounds[CheckInScheduler.soundKey(checkIn.id, step)] = chime.file
            }
        }
        // The nudges to move are planned first, into the room these asks leave, so the asks always fit. Not
        // taken away and put back: a lock part-way would leave none until Inglenook was next opened.
        await syncMovement()
        let pending = await CheckInScheduler.reschedule(asks, routines: routines, sounds: sounds, calendar: calendar, now: now)
        // Locked meanwhile: the vault in memory is empty, and the file written from it would empty
        // the widget. The next unlock writes it again.
        guard stillOpen(mark) else { return }
        // The widget and Siri see the same list: what is still waiting, and nothing once answered.
        let outside = lockScreenNow
        if outside != LockScreenStore.load() {
            LockScreenStore.save(outside)
            #if os(iOS)
            WidgetCenter.shared.reloadAllTimelines()
            #endif
        }
        InglenookShortcuts.updateAppShortcutParameters()
        // The asks were just replaced, so the first notification's line goes on again if it was on one.
        await placeOutsideHint()
        #if DEBUG
        print("Inglenook: \(asks.count) check-in asks scheduled, \(pending) requests pending in all")
        #endif
    }
}
