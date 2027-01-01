import Foundation
import InglenookCore

// Recently deleted events (`DeletedEvents`, Michael's decision, 1 Jan 2027). The order of the steps is the point of this
// file: an event is copied, the copy is on the disk, and only then does the event go. Putting one back is the other way
// round: it is in the calendar before its copy goes. So whatever stops part-way, there is never neither.
extension AppModel {
    /// No copy could be saved, and the question hadn't said so, so nothing was deleted.
    struct NoCopyKept: LocalizedError {
        var errorDescription: String? { "Inglenook couldn't keep a copy, so nothing was deleted. Delete it again and it goes without one." }
    }

    /// What one delete did.
    struct GoneEvent {
        let message: String
        /// Its place in Recently deleted. Nil where it has none.
        let kept: DeletedEvent.ID?
        /// The copy is on the disk, so it can be put back later.
        let isKept: Bool
        /// It was one that is kept: not this and later ones, nor the plain event the family sees in place of yours.
        let mayBeKept: Bool
    }

    // MARK: Before a delete

    /// Nothing can be saved just now, which the question before a delete then says.
    var saysNoCopyKept: Bool { saveProblem != nil }

    /// Whether the whole of an event could be copied, for a yes in words (`SpokenYes`).
    func canKeepCopy(of id: String) -> Bool { !saysNoCopyKept && !isCover(id) && sources.keptCopy(id: id) != nil }

    /// Said in the question before a delete: where the event goes, and what of it can't be put back. Nil for one that
    /// isn't kept and needs no word about it.
    func whatComesBack(_ ids: [String]) -> String? {
        let ids = ids.filter { !isCover($0) }
        guard !ids.isEmpty else { return nil }
        #if DEBUG
        // The seeded events are in no calendar to be copied from.
        if isUITest, TodaySeed.isOn {
            return DeletedEvents.question(events.filter { ids.contains($0.id) }.map {
                DeletedEvent(title: $0.title, calendarID: $0.calendarID, calendarName: $0.calendarTitle, start: $0.start, end: $0.end,
                             wasOneOfSeries: TodaySeed.repeats($0.id))
            }, canKeep: true)
        }
        #endif
        let copies = ids.compactMap { sources.keptCopy(id: $0) }
        return DeletedEvents.question(copies, canKeep: !saysNoCopyKept && copies.count == ids.count)
    }

    /// The plain event the family sees in place of one of yours is Inglenook's own, and is made again, not put back.
    private func isCover(_ id: String) -> Bool {
        let event = EventOccurrenceRef(token: id).identifier
        return vault.daysThatMatter.covers.items.contains { EventOccurrenceRef(token: $0.copy).identifier == event }
    }

    /// Copies each event into the vault and waits for it to be on the disk. Throws, with nothing kept, when it can't be
    /// saved. One that can't be found is left out: its delete says so.
    /// - Parameter goesUnkept: the question had said that there would be no copy, so the delete goes on all the same.
    func keepBeforeDeleting(_ ids: [String], goesUnkept: Bool) throws -> [String: DeletedEvent.ID] {
        guard state == .unlocked else { throw LockedMeanwhile() }
        var copies: [(id: String, event: DeletedEvent)] = []
        for id in ids where !isCover(id) && !copies.contains(where: { $0.id == id }) {
            guard var copy = sources.keptCopy(id: id) else { continue }
            copy.ownerProfile = vault.eventOwners.entry(for: id)?.profile
            copies.append((id, copy))
        }
        guard !copies.isEmpty else { return [:] }
        update { vault in for copy in copies { vault.deletedEvents.keep(copy.event) } }
        // `update` saves a moment later. This has to be on the disk before the calendar changes.
        saveNow()
        guard saveProblem == nil || goesUnkept else {
            dropKept(copies.map(\.event.id))
            throw NoCopyKept()
        }
        return Dictionary(copies.map { ($0.id, $0.event.id) }) { first, _ in first }
    }

    /// For a delete that didn't happen: the event is still in the calendar.
    func dropKept(_ ids: [DeletedEvent.ID]) {
        guard state == .unlocked, !ids.isEmpty else { return }
        update { vault in for id in ids { vault.deletedEvents.remove(id) } }
    }

    // MARK: Deleting

    /// One `calendar.delete`, already checked by `ActionValidator`. The one way to it, so none goes uncopied.
    func deleteOneEvent(_ action: ProposedAction, goesUnkept: Bool) throws -> GoneEvent {
        let id = action.arguments["eventID"] ?? "", span = EventSpan(arguments: action.arguments)
        let repeats = eventRepeats(id: id)
        let gone = try keepingCopy(of: id, mayBeKept: span == .thisEvent && !isCover(id), goesUnkept: goesUnkept) {
            try sources.deleteEvent(action.arguments)
        }
        forgetEventOwner(deleted: id, span: span, repeats: repeats)
        return gone
    }

    func keepingCopy(of id: String, mayBeKept: Bool, goesUnkept: Bool, _ delete: () throws -> String) throws -> GoneEvent {
        let kept = mayBeKept ? try keepBeforeDeleting([id], goesUnkept: goesUnkept)[id] : nil
        let words: String
        do {
            words = try delete()
        } catch {
            dropKept([kept].compactMap { $0 })
            throw error
        }
        let isKept = kept != nil && saveProblem == nil
        return GoneEvent(message: DeletedEvents.said(words, kept: isKept ? 1 : 0, of: mayBeKept ? 1 : 0), kept: kept, isKept: isKept, mayBeKept: mayBeKept)
    }

    /// Tidy's events: all copied and saved once, then all deleted in one go.
    func deleteSeveralEvents(_ ids: [String]) async throws -> String {
        let mark = openMark
        // By the event alone, so one named twice isn't kept twice.
        let events = Array(Set(ids.map { EventOccurrenceRef(token: $0).identifier }))
        let kept = try keepBeforeDeleting(events, goesUnkept: saysNoCopyKept)
        let gone: (message: String, removed: Set<String>)
        do {
            gone = try await sources.deleteEvents(ids)
        } catch {
            if stillOpen(mark) { dropKept(Array(kept.values)) }
            throw error
        }
        // Locked meanwhile: what is kept of one that stayed in the calendar does no harm, and goes after its 30 days.
        guard stillOpen(mark) else { return gone.message }
        // Some are held back, such as one that repeats.
        dropKept(kept.filter { !gone.removed.contains($0.key) }.map(\.value))
        let left = saveProblem == nil ? kept.values.filter { vault.deletedEvents[$0] != nil }.count : 0
        return DeletedEvents.said(gone.message, kept: left, of: gone.removed.count)
    }

    // MARK: Putting back

    enum PutBackOutcome: Equatable {
        case done(String)
        /// The same event is in that calendar already.
        case alreadyThere
        /// Its calendar has gone or can't be changed, so another is chosen first.
        case needsCalendar
        case refused(String)
    }

    /// The person's own tap. Nothing here waits, so a second tap finds the entry gone and adds no second event.
    func putBack(_ id: DeletedEvent.ID, in calendarID: String? = nil) -> PutBackOutcome {
        guard state == .unlocked, let event = vault.deletedEvents[id] else { return .refused("It isn't in Recently deleted any more.") }
        guard canWriteCalendar else { return .refused(DeviceSourceError.readOnly.localizedDescription) }
        let calendar = calendarID ?? event.calendarID
        guard eventFormCalendars.contains(where: { $0.id == calendar }) else { return .needsCalendar }
        guard !sources.holds(event, in: calendar) else { return .alreadyThere }
        do {
            let made = try sources.restore(event, to: calendar)
            giveBack(event.ownerProfile, to: made.id)
            putBackEvents.insert(id)
            update { $0.deletedEvents.remove(id) }
            Task { await refresh() }
            return .done(made.message)
        } catch {
            return .refused(error.localizedDescription)
        }
    }

    /// Undo, from the copy in memory, which has its alerts as iOS made them. Its entry goes once the event is back, and one
    /// put back from Recently deleted meanwhile isn't added again.
    func undoDelete(_ copy: DeviceSources.EventCopy, kept: DeletedEvent.ID?) throws -> String {
        if let kept, putBackEvents.contains(kept) { return "\(copy.title) has been put back already." }
        let made = try sources.restoreEvent(copy)
        guard let kept else { return made.message }
        putBackEvents.insert(kept)
        if let event = vault.deletedEvents[kept] {
            giveBack(event.ownerProfile, to: made.id)
            update { $0.deletedEvents.remove(kept) }
        }
        return made.message
    }

    /// Who it was for is theirs again, where that person is still in People.
    private func giveBack(_ owner: FamilyProfile.ID?, to event: String) {
        guard let owner, vault.profiles.profile(owner) != nil else { return }
        update { $0.chooseEventOwner(owner, for: event, wholeSeries: true) }
    }

    /// At each unlock: what has been there for its 30 days goes.
    func tidyDeletedEvents(now: Date = Date()) {
        var kept = vault.deletedEvents
        kept.tidy(now: now)
        if kept != vault.deletedEvents { update { $0.deletedEvents = kept } }
    }
}

#if DEBUG
/// "-InglenookSeedDeleted" beside "-InglenookSeedBoard": three invented events in Recently deleted. "-InglenookOpenSettings"
/// opens `deletedevents`, the list, and `deletedevent`, the one with the most that can't be put back.
enum DeletedEventsSeed {
    static let isOn = BoardSeed.isOn && ProcessInfo.processInfo.arguments.contains("-InglenookSeedDeleted")

    static func vault(_ fresh: Vault, now: Date) -> Vault {
        var vault = fresh
        let calendar = Calendar.current
        func day(_ days: Int, hour: Int) -> Date {
            let day = calendar.date(byAdding: .day, value: days, to: now) ?? now
            return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day) ?? day
        }
        vault.policy.set(Grant(access: .readWrite), for: .calendar)
        vault.deletedEvents.keep(DeletedEvent(title: "Bin day", calendarID: "seed-gone", calendarName: "Family", start: day(3, hour: 0), end: day(3, hour: 1),
                                              isAllDay: true, deletedAt: day(-9, hour: 10)))
        vault.deletedEvents.keep(DeletedEvent(title: "Dentist", calendarID: "seed-gone", calendarName: "Family", start: day(5, hour: 9), end: day(5, hour: 10),
                                              location: "4 Thimble Row", deletedAt: day(-2, hour: 10)))
        vault.deletedEvents.keep(DeletedEvent(title: "Percy's birthday party at the sports hall", calendarID: "seed-gone", calendarName: "Sam",
                                              start: day(8, hour: 14), end: day(8, hour: 16), location: "Sports hall", alarms: [.unknown], hadGuests: true,
                                              wasOneOfSeries: true, deletedAt: day(-1, hour: 10)))
        return vault
    }
}
#endif
