import InglenookCore
import SwiftUI

// What came in the emails that matter, on the Capture sheet: by email, soonest first, with Add and Skip on each thing.
// Add opens the form that is there already, filled in, and only its Save adds anything (rule 4). A payment has no form, so
// its card shows all of it and the tap adds it. The rules are `EmailThing` and `EmailLines` in InglenookCore.

struct EmailThingsSections: View {
    @Environment(AppModel.self) private var model
    /// Opens a form over the sheet for one of them.
    let onForm: (EmailThing, CaptureForm.Kind) -> Void
    let onSay: (String, NoticeRow.Kind) -> Void

    var body: some View {
        let desk = model.savedEmails
        // Payments wait behind the money lock, as they do everywhere.
        let shown = desk.things.filter { $0.kind != .paid || !model.moneyIsLocked }
        let empty = EmailThing.empty(desk.read, things: desk.things)
        if desk.looking > 0 {
            Section { ProgressView("Apple's on-device brain is reading your emails") }
                .lookRows()
        }
        ForEach(EmailThing.groups(shown, emails: desk.read)) { group in
            Section {
                if let email = group.email { SavedEmailRow(email: email) }
                if group.email?.asksForMoney == true || group.things.contains(where: { $0.kind.isBill }) {
                    NoticeRow(EmailScrub.caution, kind: .warning)
                }
                ForEach(group.things) { thing in
                    EmailThingRow(thing: thing, onForm: { onForm(thing, $0) }, onSay: onSay)
                }
            } header: {
                SectionHeader(group.email == nil ? "From an email" : "From your email")
            }
            .lookRows()
        }
        if !empty.isEmpty {
            Section {
                ForEach(empty) { SavedEmailRow(email: $0) }
            } header: {
                SectionHeader("Nothing found to add")
            } footer: {
                FooterText("Have a look, in case something was missed.")
            }
            .lookRows()
        }
        if !desk.isEmpty {
            Section {
                Button("Skip the rest") { desk.skipAll() }
                    .accessibilityIdentifier("emails-skip-rest")
            } footer: {
                FooterText(footer(hidden: desk.things.count - shown.count))
            }
            .lookRows()
        }
    }

    private func footer(hidden: Int) -> String {
        let payments = hidden == 0 ? "" : hidden == 1 ? "1 payment can be added once money is unlocked. " : "\(hidden) payments can be added once money is unlocked. "
        return payments + "Nothing is added until you save it. What you leave stays here until Inglenook locks, and the emails are still in Mail."
    }
}

/// One thing, as the card for its kind.
private struct EmailThingRow: View {
    @Environment(AppModel.self) private var model
    let thing: EmailThing
    let onForm: (CaptureForm.Kind) -> Void
    let onSay: (String, NoticeRow.Kind) -> Void

    var body: some View {
        switch thing.kind {
        case .event, .toDo, .refund:
            if let draft = thing.draft {
                CaptureDraftRow(draft: draft) { onForm(.event($0)) } onReminder: { onForm(.reminder(reminder)) } onSkip: { skip() }
            } else {
                EmailPlainRow(thing: thing, onEvent: { onForm(.event(EditorSeed(draft: thing.undatedEvent(now: Date(), calendar: .current)))) },
                              onReminder: { onForm(.reminder(reminder)) }, onSkip: skip)
            }
        case .pay, .renews:
            EmailBillRow(thing: thing, onForm: { onForm(.bill($0)) }, onSkip: skip)
        case .paid:
            EmailPaymentRow(thing: thing, onSay: onSay, onSkip: skip)
        }
    }

    private var reminder: ReminderSeed {
        let filled = thing.reminder
        let person = thing.draft?.person ?? thing.who.flatMap { model.vault.people.contains($0) ? $0 : nil }
        return ReminderSeed(person: person, title: filled.title, due: filled.due, dueHasTime: filled.hasTime)
    }

    private func skip() { model.savedEmails.finish(thing) }
}

/// Something to do or for the calendar whose day couldn't be read, and a refund to look out for.
private struct EmailPlainRow: View {
    @Environment(AppModel.self) private var model
    let thing: EmailThing
    let onEvent: () -> Void
    let onReminder: () -> Void
    let onSkip: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Label(thing.title, systemImage: thing.kind == .event ? "calendar" : "checklist").font(.headline)
                if let day = thing.day {
                    Text(Bills.when(day, now: Date(), calendar: .current))
                } else {
                    Text(thing.kind == .event ? "No day could be read. Choose it in the form." : "No day given.")
                }
                if thing.kind == .refund, let amount = thing.amountText, !model.moneyIsLocked { Text(amount) }
                if let who = thing.who { Text("For \(who)").font(.footnote).foregroundStyle(Brand.inkMuted) }
                if let line = thing.details.line { Text(line) }
                if let place = thing.details.place { Text("Where: \(place)") }
                Text("From: \(thing.line)").font(.footnote).foregroundStyle(Brand.inkMuted).lineLimit(3)
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            ConfirmSkipButtons(confirmTitle: thing.kind == .event ? "Add event" : "Add reminder",
                               onConfirm: thing.kind == .event ? onEvent : onReminder, onSkip: onSkip)
            if thing.kind == .event {
                Button("Add as a reminder", action: onReminder)
                    .buttonStyle(.borderless)
                    .frame(minHeight: 44)
            }
        }
        .padding(.vertical, 6)
    }
}

/// A bill, a renewal, a trial ending or a price that changes. One that is in Bills already is changed, not added twice.
private struct EmailBillRow: View {
    @Environment(AppModel.self) private var model
    let thing: EmailThing
    let onForm: (BillForm.Subject) -> Void
    let onSkip: () -> Void

    var body: some View {
        let now = Date(), showsPrices = !model.moneyIsLocked
        let match = model.billMatching(thing)
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Label(thing.title, systemImage: "sterlingsign.circle").font(.headline)
                Text((thing.dueKind ?? .bill).label)
                Text(thing.day.map { Bills.when($0, now: now, calendar: .current) } ?? "No day could be read.")
                if let amount = thing.amountText {
                    Text(showsPrices ? thing.price?.text ?? amount : "The amount shows once money is unlocked.")
                }
                Text("From: \(thing.line)").font(.footnote).foregroundStyle(Brand.inkMuted).lineLimit(3)
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            if let match {
                NoticeRow(match.alreadyLine(showsPrices: showsPrices, now: now, calendar: .current))
                if let differs = match.differenceLine(thing, now: now, calendar: .current) { NoticeRow(differs, kind: .warning) }
            }
            if let match, !match.isSettled {
                ConfirmSkipButtons(confirmTitle: "Change \(match.item.title)", onConfirm: { change(match) }, onSkip: onSkip)
                Button("Add as a new one") { onForm(BillForm.Subject(email: thing)) }
                    .buttonStyle(.borderless)
                    .frame(minHeight: 44)
            } else {
                ConfirmSkipButtons(confirmTitle: match == nil ? "Add to Bills" : "Add as a new one", onConfirm: { onForm(BillForm.Subject(email: thing)) }, onSkip: onSkip)
            }
        }
        .padding(.vertical, 6)
    }

    /// While money is locked its price stays as it is, since it can't be seen.
    private func change(_ match: EmailBillMatch) {
        onForm(BillForm.Subject(item: match.item, reminder: model.reminders.first { $0.id == match.item.id },
                                email: model.moneyIsLocked ? thing.withoutAmount : thing))
    }
}

/// A payment made, on show only while money is open. One that is saved already is never offered again.
private struct EmailPaymentRow: View {
    @Environment(AppModel.self) private var model
    let thing: EmailThing
    let onSay: (String, NoticeRow.Kind) -> Void
    let onSkip: () -> Void

    var body: some View {
        let there = model.paymentThere(thing)
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Label("Paid \(thing.title)", systemImage: "creditcard").font(.headline)
                Text(thing.amountText ?? "No amount could be read. Add it by hand in Months and budgets.")
                Text(thing.day.map { $0.formatted(.dateTime.weekday(.wide).day().month(.wide)) } ?? "No day given, so it is saved for today.")
                Text("From: \(thing.line)").font(.footnote).foregroundStyle(Brand.inkMuted).lineLimit(3)
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            if let there { NoticeRow(there) }
            if there == nil, thing.amountText != nil {
                ConfirmSkipButtons(confirmTitle: "Add payment", onConfirm: add, onSkip: onSkip)
            } else {
                Button("Skip", action: onSkip)
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)
            }
        }
        .padding(.vertical, 6)
    }

    private func add() {
        switch model.addPayment(thing) {
        case .added(let what):
            onSay(what, .done)
            onSkip()
        case .thereAlready(let what): onSay(what, .note)
        case .problem(let why): onSay(why, .problem)
        }
    }
}
