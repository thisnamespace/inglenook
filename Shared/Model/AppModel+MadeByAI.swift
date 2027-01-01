import Foundation
import InglenookCore

/// What AI added, marked and listed for the family to look over (Michael, 27 Dec 2026). Each title is
/// read live from where the thing is, and only its identifier is kept (rule 6).
extension AppModel {
    /// Makes a change a brain proposed, once `ActionValidator` or the user's tap let it through, and
    /// lists what it added under Made by AI. With no brain behind it, nothing is listed.
    func performMarked(_ action: ProposedAction, from proposer: Proposer = .onDeviceBrain,
                       by: String?) async throws -> (message: String, undo: UndoStep?, made: AIMade.ID?) {
        let done = try await perform(action, from: proposer, by: by)
        guard let by, let ref = done.undo.flatMap(aiRef) else { return (done.message, done.undo, nil) }
        let item = AIMade(tool: action.tool, by: by, ref: ref, trait: AIMade.trait(of: action))
        update { $0.madeByAI.add(item) }
        return (done.message, done.undo, item.id)
    }

    /// Where what was just added is, from how it would be undone. Nil for a change that added nothing.
    private func aiRef(_ step: UndoStep) -> AIMade.Ref? {
        switch step {
        case .removeEvent(let id): return .event(id)
        case .removeSeries(let id): return .series(id)
        case .removeReminder(let id): return .reminder(id)
        case .reopenReminder, .putHomeBack, .putBackEvent, .putBackReminder, .restoreEvent: return nil
        case .forgetMemory(let id): return .memory(id)
        case .removeProfileTag(let profile, let field, let tag): return .tag(profile: profile, field: field, tag: tag)
        case .removeDish(let id): return .dish(id)
        case .deleteRecipe(let id): return .recipe(id)
        case .removeGroceryItems(let ids): return ids.isEmpty ? nil : .groceries(ids)
        case .restoreCollection(let id, let before):
            let had = Set(before?.items.map(\.id) ?? [])
            let now = vault.collections.collections.first { $0.id == id }?.items.map(\.id) ?? []
            return .collection(id, new: before == nil, items: now.filter { !had.contains($0) })
        case .restoreProfile(let id, let before):
            return .person(id, new: before == nil, tags: tagIDs(vault.profiles.profile(id)).subtracting(tagIDs(before)).sorted { $0.uuidString < $1.uuidString })
        }
    }

    private func tagIDs(_ profile: FamilyProfile?) -> Set<UUID> {
        guard let profile else { return [] }
        return Set(FamilyProfile.Field.allCases.flatMap { profile.tags($0).map(\.id) })
    }

    var reviewsTeach: Bool { vault.policy.learning.mode(for: .reviews) != .off }

    func decideMade(_ id: AIMade.ID, _ decision: AIMade.Decision) {
        let learns = reviewsTeach
        update { $0.madeByAI.decide(id, decision, learns: learns) }
    }

    /// The thing's own name, read live. Nil when it has gone, or can't be read now.
    func madeTitle(_ item: AIMade) -> String? {
        switch item.ref {
        case .event(let id), .series(let id):
            return sources.eventTitle(of: EventOccurrenceRef(identifier: EventOccurrenceRef(token: id).identifier, day: nil))
        case .reminder(let id): return sources.reminderTitle(id: id)
        case .memory(let id): return vault.memory.first { $0.id == id }?.text
        case .tag(let person, let field, let tag):
            guard let profile = vault.profiles.profile(person), let tag = profile.tags(field).first(where: { $0.id == tag }) else { return nil }
            return "\(profile.name), \(field.phrase): \(tag.text)"
        case .person(let id, let new, let tags):
            guard let profile = vault.profiles.profile(id) else { return nil }
            let wanted = Set(tags)
            // Every allergy is named, so a wrong one is seen here.
            let words = FamilyProfile.Field.allCases.flatMap { field in profile.tags(field).filter { wanted.contains($0.id) }.map { (field, $0.text) } }
                .map { $0.0 == .allergies ? "\($0.1) (allergy)" : $0.1 }
            guard new || !words.isEmpty else { return nil }
            return words.isEmpty ? profile.name : "\(profile.name): \(words.joined(separator: ", "))"
        case .dish(let id):
            for meal in vault.meals.plan.meals {
                guard let dish = meal.dishes.first(where: { $0.id == id }) else { continue }
                let day = MealDay.date(meal.day, calendar: .current)?.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) ?? meal.day
                return "\(dish.title), \(day), \(meal.slot.label.lowercased())"
            }
            return nil
        case .recipe(let id): return vault.meals.recipes.first { $0.id == id }?.title
        case .groceries(let ids):
            let names = vault.meals.list.items.filter { ids.contains($0.id) }.map(\.name)
            return names.isEmpty ? nil : names.joined(separator: ", ")
        case .collection(let id, _, let things):
            guard let collection = vault.collections.collections.first(where: { $0.id == id }) else { return nil }
            let names = collection.items.filter { things.contains($0.id) }.map(\.name)
            let shown = names.prefix(5).joined(separator: ", ") + (names.count > 5 ? " and \(names.count - 5) more" : "")
            return names.isEmpty ? collection.name : "\(collection.name): \(shown)"
        }
    }

    /// Takes off the list what was deleted somewhere else. Nothing is learned from that.
    func forgetGoneMade() {
        let gone = vault.madeByAI.items.filter { item in
            if case .removed = item.decision { return false }
            switch item.ref {
            case .event, .series: guard sources.calendarAllowed else { return false }
            case .reminder: guard sources.remindersAllowed else { return false }
            default: break
            }
            return madeTitle(item) == nil
        }
        guard !gone.isEmpty else { return }
        update { $0.madeByAI.forget(Set(gone.map(\.id))) }
    }

    /// Deletes what AI added, on the person's own choice of a reason, and remembers the reason. Returns
    /// what went wrong, or nil.
    func removeMade(_ item: AIMade, because reason: AIMade.Reason) async -> String? {
        if let tool = ToolDescriptor.descriptor(item.tool), !vault.policy.allows(.write, on: tool.connector) {
            return "\(ConnectorManifest.manifest(for: tool.connector).name) isn't set to Read and write, so Inglenook can't remove it. Change that in Settings, Connections, or remove it yourself."
        }
        do {
            switch item.ref {
            case .event(let id):
                // Kept in Recently deleted, as any event deleted here is.
                _ = try keepingCopy(of: id, mayBeKept: true, goesUnkept: saysNoCopyKept) {
                    try sources.removeEvent(id: id)
                    return ""
                }
            case .series(let id): try sources.removeSeries(id: id)
            case .reminder(let id): try sources.deleteReminder(id: id)
            case .memory(let id): update { $0.memory.removeAll { $0.id == id } }
            case .tag(let person, let field, let tag): update { $0.profiles.removeTag(tag, from: field, for: person) }
            case .person(let id, let new, let tags):
                if new {
                    guard await mayDeleteProfile(id) else { return deleteRefusal(id) }
                    deleteProfile(id)
                } else {
                    update { vault in
                        for field in FamilyProfile.Field.allCases { for tag in tags { vault.profiles.removeTag(tag, from: field, for: id) } }
                    }
                }
            case .dish(let id): setMeals { $0.plan.remove(dish: id) }
            case .recipe(let id): deleteRecipe(id)
            case .groceries(let ids): setMeals { $0.list.removeUnticked(ids) }
            case .collection(let id, let new, let things):
                update { vault in
                    if new { vault.collections.delete(id) } else { for thing in things { vault.collections.deleteItem(thing, from: id) } }
                }
            }
        } catch {
            return error.localizedDescription
        }
        decideMade(item.id, .removed(reason))
        Task { await refresh() }
        return nil
    }
}
