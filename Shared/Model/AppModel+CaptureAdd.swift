import Foundation
import InglenookCore

// Capture's Add all (Pip's decision, 2 Jan 2027, rule 4): one tap adds everything ticked on the list, each of which was on the
// screen with the line it came from, and one Undo takes them all back. Anything unclear starts unticked (`CaptureTicks`).
extension AppModel {
    struct CaptureAdded {
        /// The ones added, to take off the list.
        var drafts: [CaptureDraft] = []
        /// Why each of the others couldn't be, for one line.
        var problems: [String] = []
        fileprivate var steps: [UndoStep] = []

        var words: String {
            func count(_ kind: CaptureDraft.Kind) -> Int { drafts.filter { $0.kind == kind }.count }
            return CaptureTicks.said(events: count(.event), reminders: count(.reminder), shopping: count(.shopping))
        }
    }

    /// Adds the ticked drafts. Each event and reminder still passes `ActionValidator` as `.capture`. Shopping goes on Inglenook's own
    /// list as it does when it is typed there, whatever Meals lets an AI do.
    func addCaptured(_ drafts: [CaptureDraft]) -> CaptureAdded {
        var done = CaptureAdded()
        guard state == .unlocked else { return done }
        for draft in drafts where draft.kind != .shopping {
            if case .denied(let why) = ActionValidator.decide(draft.action, policy: vault.policy, from: .capture) {
                note(why, in: &done)
                continue
            }
            do {
                done.steps.append(draft.kind == .event ? try addCapturedEvent(draft) : .removeReminder(id: try addCapturedReminder(draft)))
                done.drafts.append(draft)
            } catch {
                note("\(draft.title) wasn't added. \(error.localizedDescription)", in: &done)
            }
        }
        let shopping = drafts.filter { $0.kind == .shopping }
        if !shopping.isEmpty {
            if vault.policy.allows(.read, on: .capture) {
                var added: [UUID] = []
                setMeals { added = $0.list.add(shopping.map(\.title), reason: .added(by: nil)).added }
                done.steps.append(.removeGroceryItems(ids: added))
                done.drafts += shopping
            } else {
                note("Capture is off.", in: &done)
            }
        }
        if !done.drafts.isEmpty { Task { await refresh() } }
        return done
    }

    /// Undo for Add all: everything it added goes, last first. Returns what couldn't be taken back, or nil.
    func takeBack(_ added: CaptureAdded) async -> String? {
        var problem: String?
        for step in added.steps.reversed() {
            let said = await undo(DoneForYou(summary: added.words, undo: step))
            if said != "Undone." { problem = said }
        }
        return problem
    }

    private func addCapturedReminder(_ draft: CaptureDraft) throws -> String {
        var arguments = draft.action.arguments
        arguments["title"] = draft.reminderTitle
        return try sources.createReminder(arguments).id
    }

    /// The event as the form would open on it, with what to bring in its notes, and its place.
    private func addCapturedEvent(_ draft: CaptureDraft) throws -> UndoStep {
        let found = FoundDay(draft, on: Date(), calendar: .current)
        let filled = EventMatcher.newDraft(draft.eventDraft, found: found, calendar: .current)
        var arguments = draft.action.arguments
        if let notes = filled.notes, !notes.isEmpty { arguments["notes"] = notes }
        let made = try sources.createEvent(arguments, personTags: vault.personTags, place: filled.location)
        guard let id = made.id else { throw DeviceSourceError.notFound }
        return .removeEvent(id: id)
    }

    private func note(_ problem: String, in done: inout CaptureAdded) {
        if !done.problems.contains(problem) { done.problems.append(problem) }
    }
}
