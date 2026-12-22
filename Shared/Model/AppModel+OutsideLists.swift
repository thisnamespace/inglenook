import Foundation
import InglenookCore

// Meals and groceries, step 5b (docs/plans/meals.md, section 7): keeping the shopping list in step
// with a list outside Inglenook, so the family can add by voice. `ListBridge` in InglenookCore
// works out what to change; this carries it out. It runs only while Inglenook is unlocked, since
// the list is in the vault. Nothing here is a brain's doing: it is the user's own standing choice,
// made in Settings, Meals, Add by voice.
extension AppModel {
    /// What stands in the way of a Reminders list being kept in step, or nil.
    var remindersListProblem: String? {
        if !canWriteReminders { return "Set Reminders to read and write in Settings, Connections, to keep a list in step." }
        if !sources.remindersAllowed { return "iOS hasn't given Inglenook access to your reminders. You can change this in the Settings app." }
        return nil
    }

    /// Connects, changes or disconnects an outside list, then brings it in step.
    func setOutsideList(_ kind: OutsideListKind, listID: String?, name: String, access: OutsideListAccess) async {
        setMeals { book in
            if let listID, !listID.isEmpty {
                book.setOutsideList(kind, listID: listID, name: name, access: access)
            } else {
                book.removeOutsideList(kind)
            }
        }
        outsideListNotes[kind.rawValue] = nil
        await refreshReminders()
        await syncOutsideLists()
    }

    /// Pulls new and ticked items from each outside list that is on, then pushes Inglenook's own.
    /// A list that can't be read is left alone and said so; Inglenook carries on with its own copy.
    func syncOutsideLists() async {
        guard state == .unlocked, !isUITest, !syncingOutsideLists else { return }
        syncingOutsideLists = true
        defer { syncingOutsideLists = false }
        for entry in vault.meals.outsideLists where entry.access != .off {
            switch entry.kind {
            case .reminders: await syncRemindersList(entry)
            case .homeAssistant: break
            }
        }
    }

    private func syncRemindersList(_ entry: OutsideList) async {
        let key = entry.kind.rawValue
        if let problem = remindersListProblem {
            outsideListNotes[key] = problem
            return
        }
        let open: [OutsideItem]
        do {
            open = try await sources.openListItems(listID: entry.listID)
        } catch {
            outsideListNotes[key] = "The \(entry.name) list couldn't be read, so nothing was changed. Pick the list again in Settings, Meals, Add by voice."
            return
        }
        // The vault may have locked, or the list been changed, while Reminders was read.
        guard state == .unlocked, let current = vault.meals.outsideList(entry.kind), current.listID == entry.listID,
              current.access != .off else { return }
        let plan = ListBridge.plan(for: current, open: open, list: vault.meals.list)
        var failed = 0
        for id in plan.completeOutside {
            do { try sources.setReminder(id: id, done: true) } catch { failed += 1 }
        }
        var added: [UUID: String] = [:]
        for item in plan.addOutside {
            do { added[item.id] = try sources.addListItem(item.line, listID: current.listID) } catch { failed += 1 }
        }
        if !plan.isEmpty {
            setMeals { book in
                guard var link = book.outsideList(entry.kind) else { return }
                ListBridge.apply(plan, to: &link, list: &book.list, added: added)
                book.outsideLists.removeAll { $0.kind == entry.kind }
                book.outsideLists.append(link)
                book.outsideLists.sort { $0.kind.rawValue < $1.kind.rawValue }
            }
        }
        outsideListNotes[key] = failed == 0
            ? "In step with \(current.name) at \(Date().formatted(date: .omitted, time: .shortened))."
            : "\(failed) \(failed == 1 ? "change" : "changes") couldn't be written to \(current.name). Inglenook will try again."
    }
}
