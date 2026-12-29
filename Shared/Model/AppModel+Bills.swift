import Foundation
import InglenookCore

/// Bills and renewals (Michael, 26 Dec 2026). Each one is a reminder in Apple's Reminders, read
/// live. Its kind, price and notice are Inglenook's own note, in the vault, or with the money lock on
/// its price is in a locked file apart (`AppModel+Money.swift`). No brain, web search,
/// widget or Mac app is given a price (rule 6, and `BillsBoard` for the widget).
extension AppModel {
    /// Every open reminder in the due lists, with Inglenook's note on it.
    var dueItems: [DueItem] { DueRules.items(in: reminders, extras: billNotes) }

    /// The same without any list that is Only me, for nudges and the widget.
    var dueItemsForOthers: [DueItem] { DueRules.items(in: remindersForOthers, extras: billNotes) }

    /// What is inside its notice now, for Today and the Board. The words carry no amount.
    var billsComingUp: [DueLine] {
        let open = ticks.listed(reminders, now: Date())
        return DueRules.comingUp(Bills.only(DueRules.items(in: open, extras: billNotes)), now: Date(), calendar: .current)
    }

    /// The same for the Board, which is on show: nothing from a list that is Only me.
    var billsForBoard: [DueLine] {
        let open = ticks.listed(remindersForOthers, now: Date())
        return DueRules.comingUp(Bills.only(DueRules.items(in: open, extras: billNotes)), now: Date(), calendar: .current)
    }

    /// "Council tax, Tomorrow", for the row on To do. Nil with nothing ahead.
    var nextBillLine: String? {
        guard let next = BillsPage.build(dueItems, now: Date(), calendar: .current).next, let due = next.due else { return nil }
        return "\(next.title), \(Bills.when(due, now: Date(), calendar: .current))"
    }

    /// The person's own entry from the form, or one they ticked from a picture: a new reminder in
    /// its list, or a change to the one it came from. Needs Reminders set to Read and write.
    func saveBill(title: String, due: Date?, extras: DueExtras, changing existing: FamilyReminder? = nil) throws {
        guard canWriteReminders else { throw DeviceSourceError.remindersReadOnly }
        var draft = ReminderDraft(title: title, due: due, dueHasTime: existing?.dueHasTime ?? false,
                                  repeats: due == nil ? .never : DueRules.repeats(for: extras))
        var original: ReminderDraft?
        if let existing {
            original = ReminderDraft(title: existing.title, due: existing.due, dueHasTime: existing.dueHasTime, repeats: existing.repeats)
            // A repeat set in Reminders stays unless how often it is paid was changed here.
            let before = billNotes[existing.noteKey] ?? billNotes[existing.id]
            if due != nil, before?.kind == extras.kind, before?.price?.period == extras.price?.period { draft.repeats = existing.repeats }
        }
        var note = extras
        note.service = note.kind == .subscription ? draft.cleanTitle : nil
        let key = try sources.saveDueReminder(draft, from: original, in: .renewals, id: existing?.id)
        try keepBillNote(note, for: key, replacing: existing?.id)
        Task { await refreshReminders() }
    }

    /// Whether the person says a subscription is used. Kept on Inglenook's own note, never in Reminders.
    func setUse(_ use: SubscriptionUse?, of item: DueItem) throws {
        guard !moneyIsLocked, let reminder = reminders.first(where: { $0.id == item.id }) else { throw MoneyProblem.notOpen }
        var note = item.extras
        note.use = use
        try keepBillNote(note, for: reminder.noteKey)
    }

    /// Undo of a delete: the reminder is back under a new identifier, and its note goes with it.
    func attachBillNote(_ note: DueExtras, title: String, listID: String) {
        guard let back = reminders.first(where: { $0.title == title && $0.listID == listID && vault.due[$0.noteKey] == nil }) else { return }
        try? keepBillNote(note, for: back.noteKey)
    }

    /// Drops the note of a reminder that has gone from Reminders: Inglenook keeps nothing about it. Only
    /// one this device has seen, and a week after it went: it may only be late to arrive, on a new phone or
    /// after signing in to iCloud again (`Vault.forgetGoneBills`).
    func forgetGoneBills() {
        guard state == .unlocked, !isUITest, !vault.due.isEmpty || vault.seenHere.hasAny(.bill) else { return }
        let read = Set(reminders.flatMap { [$0.id, $0.noteKey] })
        // Only those not just read are looked for: ticked off before today, or gone.
        let gone = sources.goneReminders(vault.due.keys.filter { !read.contains($0) }).map { Set($0) }
        var next = vault
        let changed = next.forgetGoneBills { key in
            if read.contains(key) { return .here }
            guard let gone else { return .cantTell }
            return gone.contains(key) ? .gone : .here
        }
        if changed { update { $0 = next } }
    }

    /// A trip in the next 18 months that ends too close to a passport's date, or after it. Read
    /// from the calendar as the screen opens and kept nowhere.
    func passportWarning(for item: DueItem) -> String? {
        guard item.kind == .passport, let runsOut = item.due,
              let end = Calendar.current.date(byAdding: .month, value: 18, to: Date()) else { return nil }
        return PassportCheck.warning(runsOut: runsOut, events: events(from: Date(), to: end), now: Date(), calendar: .current)
    }

    func billNudges(level: BriefingLevel, now: Date) -> [Nudge] {
        guard vault.nudges.bills, remindersOn else { return [] }
        return BillNudges.build(dueItemsForOthers, briefing: BriefingSettings(level: level, hour: vault.briefing.hour, minute: vault.briefing.minute),
                                now: now, calendar: .current)
    }
}

/// Bills and renewals from "Ask AI to build it" (Michael, 27 Dec 2026). Each is a reminder in Bills
/// and renewals with Inglenook's note on its kind, written only after `ActionValidator` (rule 4). No
/// price is declared, so a brain can't send one, and the note has none.
extension AppModel {
    /// The card's words for a proposed bill, or why it can't be added.
    func billBuildSummary(_ action: ProposedAction, askedBy who: String) -> Result<String, PastedRefusal> {
        do {
            return .success(try billBuild(action).sentence())
        } catch {
            return .failure(PastedRefusal("\(who) \((error as? BillBuild.Problem)?.reason ?? "sent a bill Inglenook can't read")"))
        }
    }

    /// Adds a bill a brain proposed, once it was confirmed. Reached only after `ActionValidator` (rule 4).
    func performBillBuild(_ action: ProposedAction) async throws -> (message: String, undo: UndoStep?) {
        guard canWriteReminders else { throw DeviceSourceError.remindersReadOnly }
        do {
            let bill = try billBuild(action)
            let made = try sources.addDraftedReminder(bill.draft, listID: nil, in: .renewals)
            try keepBillNote(bill.extras, for: made.noteKey)
            Task { await refreshReminders() }
            // Undo deletes the reminder; its note goes with the next look for gone ones (`forgetGoneBills`).
            return ("Added \(made.title) to Bills and renewals. Add its price there if you want it counted.",
                    .removeReminder(id: made.id))
        } catch let problem as BillBuild.Problem {
            throw DeviceSourceError.invalid("The brain \(problem.reason).")
        }
    }

    /// Reads it, and refuses one already there.
    private func billBuild(_ action: ProposedAction) throws -> BillBuild {
        let bill = try BillBuild(from: action.arguments)
        guard !bill.isAlready(in: reminders) else { throw BillBuild.Problem.already }
        return bill
    }

    /// The line for the action log.
    static func describeBillBuild(_ arguments: [String: String]) -> String {
        "Add a bill: \(ProposalSentence.clean(arguments["title"] ?? ""))"
    }
}
