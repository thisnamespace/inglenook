import Foundation
import InglenookCore

// What a guide filled in, put to use once it has been looked over. What is asked and filled in is `SetupGuide.swift`, in
// InglenookCore. No AI is asked anything.

extension AppModel {
    /// The goal, then the week's targets. Returns why not, or nil, and then nothing has changed.
    func useHealthGuide(_ filled: HealthGuide.Filled, request: HealthPlanRequest, looksBack: Bool) async -> String? {
        let mark = openMark
        if let problem = await startHealthPlan(request) { return problem }
        guard stillOpen(mark) else { return nil }
        await setHealthPlan { $0.targets = filled.targets }
        guard stillOpen(mark), looksBack != vault.healthPlan.reviewNudge else { return nil }
        await setPlanNudge(on: looksBack)
        return nil
    }

    /// Makes the plan and starts it. Returns why not, or nil.
    func useWorkoutGuide(_ answers: GuideAnswers, anyApply: Bool?, hasAsked: Bool, reminds: Bool) async -> String? {
        let mark = openMark
        do {
            let book = try WorkoutGuide.started(answers, over: vault.workouts, person: planPerson, anyApply: anyApply, hasAsked: hasAsked,
                                                at: Date(), calendar: .current)
            setWorkouts { $0 = book }
        } catch {
            return error.localizedDescription
        }
        workoutDesk.clear()
        await syncMovement()
        guard stillOpen(mark) else { return nil }
        await setWorkoutReminders { $0.isOn = reminds && !$0.days.isEmpty }
        return nil
    }

    // MARK: Everyday things

    /// What a guide may look at, so that it asks for nothing Inglenook knows.
    func guideWorld(for guide: EverydayGuide) -> GuideWorld {
        let titles = guide == .bills ? dueItems.map(\.title)
            : reminders.flatMap { one in [GuideWorld.key(one.title)] + (one.person.map { [GuideWorld.key(one.title, for: $0)] } ?? []) }
        return GuideWorld(vault: vault, months: moneyMonths, titles: titles, now: Date(), calendar: .current)
    }

    /// Puts what was ticked in place, a thing at a time. Returns what is done, so nothing is done twice if it is tried
    /// again, and why the rest isn't, if it isn't.
    func useEverydayGuide(_ items: [GuideItem]) async -> (done: Set<GuideItem.ID>, problem: String?) {
        let mark = openMark
        var next = vault
        var done = next.use(items, now: Date(), calendar: .current)
        if next != vault {
            update { $0 = next }
            syncMealsOutside()
        }
        var addedReminders = false
        defer { if addedReminders { Task { await refreshReminders() } } }
        for item in items where item.isOn && !done.contains(item.id) {
            guard stillOpen(mark) else { return (done, nil) }
            do {
                switch item.act {
                case .checkIn(let checkIn): await saveCheckIn(item.time.map(checkIn.moved) ?? checkIn)
                case .support(let features): for feature in features { await setExtraSupport(feature, on: true) }
                case .bins(let days):
                    try addBins(BinDays(collected: days.collected, bins: days.bins, minutes: item.time ?? days.minutes), turns: nil)
                    addedReminders = true
                case .bill(let extras, let repeats): try saveBill(title: item.title, due: item.day, extras: extras, repeats: repeats)
                case .budget(let category, let pence): try changeMoneyMonths { $0.setBudget(pence, for: category) }
                case .chore(let person, let repeats, let stars):
                    try addChore(item.title, for: person, repeats: repeats, stars: stars)
                    addedReminders = true
                case .morning(let level):
                    let at = item.time ?? vault.briefing.hour * 60 + vault.briefing.minute
                    await setBriefing(level: level, hour: at / 60, minute: at % 60)
                case .quiet: if let at = item.time { setEvening { $0.setQuiet(from: at) } }
                case .tomorrow: setEvening { $0.setTomorrow(at: item.time) }
                case .nudge(let kind): await setNudge(kind, on: true)
                case .dinner, .favourite, .replace, .collectStars, .travelBy, .travel, .spend, .homeForTea:
                    // The vault had no room, or it was there already.
                    break
                }
                done.insert(item.id)
            } catch {
                return (done, "\(item.title) couldn't be added. \(error.localizedDescription)")
            }
        }
        return (done, nil)
    }

    /// A child's chore, in their own list, which is made and marked as theirs if there isn't one.
    private func addChore(_ title: String, for person: String, repeats: ReminderRepeat, stars: Int) throws {
        guard canWriteReminders else { throw DeviceSourceError.remindersReadOnly }
        var listID: String?
        if sources.reminderListPeople(personTags: vault.personTags).contains(person) {
            listID = sources.reminderListID(forPerson: person, personTags: vault.personTags)
        } else {
            let made = try sources.choreListID(titled: ChoreBuild.listTitle(for: person))
            update { $0.personTags[made] = person }
            listID = made
        }
        let made = try sources.addDraftedReminder(ReminderDraft(title: title, due: Calendar.current.startOfDay(for: Date()), repeats: repeats), listID: listID)
        if vault.stars.collects(person) { setStars { $0.setValue(stars, for: made.id) } }
    }
}
