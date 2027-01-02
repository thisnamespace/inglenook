import Foundation
import InglenookCore

// Recently deleted, for everything but events and conversations (`DeletedThings`, Pip's decision, 2 Jan 2027). The person's
// own tap on Delete is enough where the thing can be put back and is on no one else's phone; `asksFirst` says when it isn't.
extension AppModel {
    /// What to ask before this goes, or nil where the tap on Delete is enough: it goes from someone else's phone too, or some of it
    /// can't be put back.
    func asksFirst(_ what: Deletion) -> String? {
        let sharing = vault.family?.sharing
        let isShared = switch what {
        case .recipe: sharing?.meals == true
        case .collection(let id), .collectionItem(_, let id): sharing?.collections.contains(id) == true
        case .first(let id): sharing?.firsts == true && vault.firsts.firsts.first { $0.id == id }?.justMe == false
        case .question(let id): sharing?.firsts == true && vault.firsts.questions.first { $0.id == id }?.justMe == false
        case .story(let id): sharing?.stories == true && vault.stories.story(id)?.justMe == false
        case .moment(let id): sharing?.stories == true && vault.stories.moment(id)?.justMe == false
        case .aim: sharing?.aims == true
        case .giftIdea, .giftPerson, .book, .visitor, .person: false
        }
        if isShared { return "It goes from the other adult's phone too. " + DeletedThings.beside }
        if saysNoCopyKept { return "Inglenook can't save just now, so it can't be put back." }
        return nil
    }

    /// Deletes some things of Inglenook's own, says so with Undo, and keeps them in Recently deleted for 30 days.
    func delete(_ what: [Deletion]) {
        guard state == .unlocked else { return }
        var gone: [DeletedThing] = []
        update { vault in gone = what.compactMap { vault.delete($0) } }
        guard !gone.isEmpty else { return }
        syncFamilyIfShared()
        putKeyboardAway()
        ResultDesk.shared.say(gone.count == 1 ? "Deleted \(gone[0].title)" : "Deleted \(gone.count) things", undo: {
            let said = gone.reversed().compactMap { self.putBackNow($0.id) }
            if let problem = said.first { ResultDesk.shared.say(problem, isProblem: true) }
        })
    }

    func delete(_ what: Deletion) { delete([what]) }

    /// Undo for something small that Recently deleted doesn't keep, such as food in the cupboard: `change` deletes it from `part`
    /// of the vault, and Undo puts that part back as it was, unless it has changed since.
    func deleteWithUndo<Part: Equatable>(_ name: String, from part: WritableKeyPath<Vault, Part>, _ change: () -> Void) {
        let before = vault[keyPath: part]
        change()
        let after = vault[keyPath: part]
        guard before != after else { return }
        putKeyboardAway()
        ResultDesk.shared.say("Deleted \(name)", undo: {
            guard self.state == .unlocked else { return }
            guard self.vault[keyPath: part] == after else {
                return _ = ResultDesk.shared.say("Something else has changed there since, so it wasn't put back.", isProblem: true)
            }
            self.update { $0[keyPath: part] = before }
        })
    }

    /// Puts one back at once. Returns why not, or nil when it is back. Not for a reminder, which iOS puts back.
    private func putBackNow(_ id: DeletedThing.ID) -> String? {
        guard state == .unlocked else { return nil }
        var problem: String?
        update { vault in
            // On a copy, so a refusal changes nothing.
            var next = vault
            do {
                try next.putBack(id)
                vault = next
            } catch {
                problem = error.localizedDescription
            }
        }
        if problem == nil { syncFamilyIfShared() }
        return problem
    }

    /// The person's own Put back, on the Recently deleted page.
    /// - Returns: what to say, and whether it is back.
    func putBack(_ thing: DeletedThing, inList list: String? = nil) async -> (words: String, isBack: Bool) {
        guard case .reminder(let copy) = thing.what else {
            if let problem = putBackNow(thing.id) { return (problem, false) }
            return ("\(thing.title) is back", true)
        }
        guard state == .unlocked, vault.deletedThings[thing.id] != nil else { return (PutBackProblem.gone.localizedDescription, false) }
        guard canWriteReminders else { return (DeviceSourceError.remindersReadOnly.localizedDescription, false) }
        do {
            let words = try sources.restoreReminder(copy, to: list)
            update { $0.deletedThings.remove(thing.id) }
            await refreshReminders()
            giveBackNote(copy.billNote, title: copy.title, listID: list ?? copy.listID)
            return (words, true)
        } catch {
            return (error.localizedDescription, false)
        }
    }

    /// A bill's note, with its amounts where the locked store still has them. It keeps a deleted bill's for a month.
    private func giveBackNote(_ note: DueExtras?, title: String, listID: String) {
        guard state == .unlocked, let note else { return }
        guard let open = moneyOpen else {
            // Written as it is: with money locked it still says where its amounts are.
            guard let back = reminders.first(where: { $0.title == title && $0.listID == listID && vault.due[$0.noteKey] == nil }) else { return }
            return update {
                $0.due[back.noteKey] = note
                $0.seenHere.saw(.bill, back.noteKey)
            }
        }
        attachBillNote(open.store.showing(["note": note])["note"] ?? note, title: title, listID: listID)
    }

    /// Keeps a reminder in Recently deleted, on the disk before it goes from Reminders. Nil when there is no copy.
    /// Throws, with nothing kept, when it can't be saved and the question hadn't said so.
    func keepBeforeDeleting(_ reminder: FamilyReminder, goesUnkept: Bool) throws -> DeletedThing.ID? {
        guard var copy = sources.keptReminder(id: reminder.id) else { return nil }
        // Only ever without its amounts while the money lock is on.
        let note = vault.due[reminder.noteKey] ?? vault.due[reminder.id]
        copy.billNote = moneyLockIsOn ? note.flatMap { MoneyStore.hiding(["note": $0])["note"] } : note
        let thing = DeletedThing(deletedAt: Date(), what: .reminder(copy), by: vault.profiles.owner)
        update { $0.deletedThings.keep(thing) }
        saveNow()
        guard saveProblem == nil || goesUnkept else {
            update { $0.deletedThings.remove(thing.id) }
            throw NoCopyKept()
        }
        return thing.id
    }

    /// Everything here that can be put back: events, conversations and the rest.
    var recentlyDeletedCount: Int {
        vault.deletedEvents.items.count + vault.conversations.recentlyDeleted.count + vault.deletedThings.newestFirst(for: vault.profiles.owner).count
    }

    func clearRecentlyDeleted() {
        update {
            $0.deletedEvents.clear()
            $0.conversations.emptyRecentlyDeleted()
            $0.deletedThings.clear(for: $0.profiles.owner)
        }
        // Pictures nothing points at now.
        dropUnusedPictures()
    }

    /// At each unlock: what has been there for its 30 days goes.
    func tidyDeletedThings(now: Date = Date()) {
        var kept = vault.deletedThings
        kept.tidy(now: now)
        if kept != vault.deletedThings { update { $0.deletedThings = kept } }
    }

    /// The other phone sees it soon, if anything of this kind is shared.
    private func syncFamilyIfShared() {
        guard let sharing = vault.family?.sharing else { return }
        if sharing.firsts || sharing.stories || sharing.aims || sharing.meals || !sharing.collections.isEmpty { syncFamilyIfOn() }
    }

    // MARK: Undo for an edit made on a form

    /// A change to an event from its form, with the way back where iOS has one: not for one that repeats.
    func changeEvent(_ draft: EventDraft, from original: EventDraft?, calendarID: String?, id: String, span: EventSpan) throws -> (words: String, undo: (() -> Void)?) {
        guard canWriteCalendar else { throw DeviceSourceError.readOnly }
        let changed = try sources.editEvent(draft, from: original, calendarID: calendarID, id: id, span: span)
        Task { await refresh() }
        return (changed.message, changed.before.map { before in { self.takeBack { try self.sources.putBack(before) } } })
    }

    /// The way back from a change to a reminder on its form, read before the change and after it.
    func undoForEdit(ofReminder id: String, _ change: () throws -> Void) throws -> (() -> Void)? {
        let before = sources.copyOfReminder(id: id), turns = choreTurns(id)
        try change()
        guard let before, let after = sources.reminderNow(id: id) else { return nil }
        return {
            self.takeBack {
                try self.sources.putBack(before, over: after, id: id)
                let key = self.reminders.first { $0.id == id }?.noteKey ?? id
                if self.choreTurns(id) != turns { self.changeHouse { $0.setTurns(turns, for: key) } }
            }
        }
    }

    private func takeBack(_ change: () throws -> Void) {
        guard state == .unlocked else { return }
        do {
            try change()
            ResultDesk.shared.say("Undone")
        } catch {
            ResultDesk.shared.say(error.localizedDescription, isProblem: true)
        }
        Task {
            await refresh()
            await refreshReminders()
        }
    }
}
