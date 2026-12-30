import Foundation
import InglenookCore
import Observation

/// What the days that matter hold while Inglenook is unlocked: the plain events the family sees in place of yours, and
/// what waits for an answer about one. In memory only, and gone at a lock (rule 6).
@MainActor
@Observable
final class DayDesk {
    /// The plain events taken out of `events`, for `eventsForOthers`.
    var covers: [FamilyEvent] = []
    var asks: [CoverAsk] = []
    /// What was just done about one, said once on Home.
    var note: String?
    /// Birthdays, dress-up days and the like up to three weeks ahead, and the ones others may see (`Occasions`).
    var occasions: [FamilyEvent] = []
    var occasionsForOthers: [FamilyEvent] = []
    /// The sitter's sheet, while someone else holds the phone. It takes the place of the whole app (`RootView`).
    var sitter: SitterPage?

    func clear() {
        covers = []
        asks = []
        note = nil
        sitter = nil
        occasions = []
        occasionsForOthers = []
    }
}

/// A plain event that no longer matches the real one, and needs a tap.
struct CoverAsk: Identifiable, Equatable {
    enum Kind: Equatable { case move(start: Date, end: Date, isAllDay: Bool), remove }
    let cover: FamilyCover
    let kind: Kind
    var id: UUID { cover.id }
}

/// Show the family as (`FamilyCover`): your own event kept Only me, and a plain one in the family's calendar.
extension AppModel {
    /// The calendars the family's one may be chosen from: ones Inglenook may change that aren't Only me.
    var familyCalendarChoices: [DeviceSources.CalendarInfo] {
        eventFormCalendars.filter { !vault.onlyMe.calendars.contains($0.id) }
    }

    /// The calendar the family shares, if it was chosen and is still here.
    var familyCalendar: DeviceSources.CalendarInfo? {
        familyCalendarChoices.first { $0.id == vault.daysThatMatter.familyCalendar }
    }

    /// Whether an event's screen offers it: one that is Only me already, or one that can be made so.
    func mayCover(_ event: FamilyEvent) -> Bool {
        guard canWriteCalendar else { return false }
        return vault.onlyMe.isPrivate(event) || (event.calendarMayChange && !event.hasCopies && !event.fromOthers)
    }

    /// Keeps the event Only me and puts the plain one in the family's calendar, on the person's own tap. The real one
    /// goes first, so if the second step fails the family sees nothing rather than too much. Throws what to say.
    func showFamily(_ event: FamilyEvent, as name: CoverName, in calendarID: String) async throws -> String {
        guard canWriteCalendar else { throw DeviceSourceError.readOnly }
        if let problem = CoverRules.problem(name, for: event) { throw DeviceSourceError.invalid(problem) }
        guard familyCalendarChoices.contains(where: { $0.id == calendarID }) else {
            throw DeviceSourceError.invalid("Choose the calendar your family shares.")
        }
        let mark = openMark
        var real = event
        if !vault.onlyMe.isPrivate(event) {
            if privateCalendarID == nil { try await makePrivate(list: false) }
            guard stillOpen(mark) else { throw LockedMeanwhile() }
            guard let own = privateCalendarID else { throw DeviceSourceError.notFound }
            real = try sources.keepPrivate(event.id, in: own, personTags: vault.personTags)
        }
        let draft = CoverRules.draft(name, for: real)
        let repeats = eventRepeats(id: real.id)
        let copy = try sources.addCover(draft, to: calendarID)
        update {
            $0.daysThatMatter.familyCalendar = calendarID
            $0.daysThatMatter.covers.set(FamilyCover(event: real.id, eventCalendar: real.calendarID, isOneOfMany: repeats, copy: copy,
                                                     calendar: calendarID, words: draft.cleanTitle, start: draft.start, end: draft.end,
                                                     isAllDay: draft.isAllDay))
        }
        await refresh()
        return "The family sees \u{201C}\(draft.cleanTitle)\u{201D}."
    }

    /// Changes the words alone. The real event is looked at again, so a word of it can't slip in.
    func renameCover(_ cover: FamilyCover, to name: CoverName, for event: FamilyEvent) async throws -> String {
        guard canWriteCalendar else { throw DeviceSourceError.readOnly }
        if let problem = CoverRules.problem(name, for: event) { throw DeviceSourceError.invalid(problem) }
        try sources.renameCover(cover.copy, to: name.words)
        update { vault in
            var changed = cover
            changed.words = name.words
            vault.daysThatMatter.covers.set(changed)
        }
        await refresh()
        return "The family sees \u{201C}\(name.words)\u{201D}."
    }

    /// Takes the plain one off the family's calendar. A delete, so only ever on a tap, and checked as every delete is
    /// (rule 4). The real one is left alone.
    func removeCover(_ cover: FamilyCover) async -> String {
        let action = ProposedAction(tool: "calendar.delete", arguments: ["eventID": cover.copy])
        if case .denied(let reason) = ActionValidator.decide(action, policy: vault.policy, from: .onDeviceBrain) { return reason }
        do {
            _ = try await perform(action)
        } catch {
            return error.localizedDescription
        }
        forgetCover(cover)
        await refresh()
        return "Taken off the family's calendar."
    }

    /// Stops keeping the two together. What is in both calendars stays as it is.
    func forgetCover(_ cover: FamilyCover) {
        update { $0.daysThatMatter.covers.remove(cover.id) }
        dayDesk.asks.removeAll { $0.id == cover.id }
    }

    // MARK: In step

    /// Looks at each pair as Inglenook opens or something in it is saved. A plain one nobody has touched moves with the
    /// real one; anything else waits for a tap. Returns true when something in a calendar was moved.
    func syncCovers() -> Bool {
        guard state == .unlocked, !isUITest, vault.policy.allows(.read, on: .calendar), !vault.daysThatMatter.covers.items.isEmpty else { return false }
        var covers = vault.daysThatMatter.covers
        var asks: [CoverAsk] = []
        var moved = false
        covers.dropOld(now: Date())
        for cover in covers.items {
            let real = sources.look(for: cover.event, in: cover.eventCalendar, byDay: cover.isOneOfMany)
            let copy = sources.look(for: cover.copy, in: cover.calendar, byDay: false)
            let standsAlone = real.cancelled || (real.seen != .gone && real.seen != .cantTell && !vault.onlyMe.calendars.contains(real.calendar))
            let step = CoverRules.step(cover, real: real.seen, copy: copy.seen, standsAlone: standsAlone)
            guard case .here(let start, let end, let isAllDay) = real.seen else {
                if step == .askToRemove { asks.append(CoverAsk(cover: cover, kind: .remove)) }
                if step == .forget { covers.remove(cover.id) }
                continue
            }
            switch step {
            case .nothing:
                break
            case .move where canWriteCalendar:
                if let changed = moving(cover, start: start, end: end, isAllDay: isAllDay) {
                    covers.set(changed)
                    moved = true
                    dayDesk.note = "\u{201C}\(cover.words)\u{201D} moved with yours, in the family's calendar."
                }
            case .move, .askToMove:
                asks.append(CoverAsk(cover: cover, kind: .move(start: start, end: end, isAllDay: isAllDay)))
            case .settled:
                var changed = cover
                (changed.start, changed.end, changed.isAllDay, changed.leftAt) = (start, end, isAllDay, nil)
                covers.set(changed)
            case .askToRemove:
                asks.append(CoverAsk(cover: cover, kind: .remove))
            case .forget:
                covers.remove(cover.id)
            }
        }
        dayDesk.asks = asks
        if covers != vault.daysThatMatter.covers { update { $0.daysThatMatter.covers = covers } }
        return moved
    }

    private func moving(_ cover: FamilyCover, start: Date, end: Date, isAllDay: Bool) -> FamilyCover? {
        guard let id = try? sources.moveCover(cover.copy, start: start, end: end, isAllDay: isAllDay) else { return nil }
        var changed = cover
        (changed.copy, changed.start, changed.end, changed.isAllDay, changed.leftAt) = (id, start, end, isAllDay, nil)
        return changed
    }

    /// Yes to what a card asked: moves the plain one, or takes it off.
    func answerCover(_ ask: CoverAsk) async -> String {
        switch ask.kind {
        case .remove:
            return await removeCover(ask.cover)
        case .move(let start, let end, let isAllDay):
            guard canWriteCalendar else { return DeviceSourceError.readOnly.localizedDescription }
            guard let changed = moving(ask.cover, start: start, end: end, isAllDay: isAllDay) else {
                return "Inglenook couldn't move it. Move it in Calendar, or take it off."
            }
            update { $0.daysThatMatter.covers.set(changed) }
            await refresh()
            return "Moved in the family's calendar."
        }
    }

    /// Leave it: the plain one stays as it is, and isn't asked about again until the real one moves again.
    func leaveCover(_ ask: CoverAsk) {
        switch ask.kind {
        case .remove:
            forgetCover(ask.cover)
        case .move(let start, _, _):
            update { vault in
                var left = ask.cover
                left.leftAt = start
                vault.daysThatMatter.covers.set(left)
            }
            dayDesk.asks.removeAll { $0.id == ask.id }
        }
    }
}
