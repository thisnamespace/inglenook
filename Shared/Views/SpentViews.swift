import InglenookCore
import SwiftUI

// Payments as you spend (Michael, 26 Dec 2026): the switch and how to make the automation, what isn't on a statement
// yet, the two things Inglenook asks about one, and adding one by hand. The rules are `SpentPayment` and
// `SpentMatch.swift` in InglenookCore. Everything here but the switch is behind the money lock, and no AI is shown
// any of it.

// MARK: The switch

/// Settings, Save payments as you spend.
struct SavePaymentsView: View {
    @Environment(AppModel.self) private var model
    @State private var sheet: MoneySheet?
    @State private var problem: String?

    private static let steps = [
        "1. In the Shortcuts app, open Automation, tap the plus and choose Transaction. Some versions of iOS call it Wallet.",
        "2. Choose the cards you pay with.",
        "3. Choose Run Immediately, and turn off Notify When Run.",
        "4. Tap Next, choose New Blank Automation, and add the action Save a payment, from Inglenook.",
        "5. Tap each field, choose Shortcut Input, then tap it again to choose its part. Amount is Amount, Place is Merchant, and Card is Card or Pass."
    ]

    private static let facts = [
        "Inglenook can't read Wallet. Only what the automation hands over is saved: the amount, the place, the card's name and when.",
        "Until you next open Inglenook, a payment waits sealed on this device. At most 50 things wait, for 3 days, or fewer if you chose fewer in Capture. So open Inglenook every few days. If any were missed, Months and budgets says how many. Switching Capture or the money lock off switches this off too.",
        "Then they go behind the money lock. If money is locked, they wait sealed inside Inglenook for as long as it takes, and only unlocking money opens them.",
        "No notification or widget shows one, no AI sees one, and none goes in an encrypted copy, to your other devices or to your family.",
        "When you read a statement, each payment gives way to its line there, so nothing counts twice. Your note and the kind of place you chose stay.",
        "Another currency keeps its amount as written, and counts once a statement has it in pounds. A Direct Debit, or a card you didn't choose, shows when you read its statement."
    ]

    var body: some View {
        let needs = model.savingPaymentsNeeds
        List {
            Section {
                if model.savingPayments || needs.isEmpty {
                    Toggle("Save payments as you spend", isOn: Binding(get: { model.savingPayments }, set: { set($0) }))
                        .accessibilityIdentifier("save-payments")
                } else {
                    EmptyState(title: "See today's spending today", systemImage: "creditcard",
                               message: "Tap your card or phone to pay, and the amount and the place are in Inglenook when you next open it.")
                }
                if let problem { NoticeRow(problem, kind: .problem) }
            } footer: {
                FooterText("The Shortcuts app runs an automation when you pay with Apple Pay, and hands Inglenook the amount, the place and the card. Your statements fill in the rest.")
            }
            .lookRows()

            if !model.savingPayments, !needs.isEmpty {
                Section {
                    if needs.contains(.moneyLock) {
                        Text("Payments are only ever kept behind the money lock, so that must be on.")
                        NavigationLink("Set up the money lock") { MoneyLockView() }
                    }
                    if needs.contains(.capture) {
                        Text("Capture must be on. A payment is sealed with Capture's key until you open Inglenook.")
                        Button("Turn on Capture") { Task { await turnOnCapture() } }
                            .accessibilityIdentifier("save-payments-capture")
                    }
                    if needs.contains(.moneyOpen) {
                        Text("Money is locked. Unlock it to switch this on.")
                        Button("Unlock money", systemImage: "lock.open") { sheet = .unlock }
                    }
                } header: {
                    SectionHeader("First")
                }
                .lookRows()
            }

            Section {
                ForEach(Self.steps, id: \.self) { Text($0) }
            } header: {
                SectionHeader("Make the automation")
            } footer: {
                FooterText("Once is enough. Pay for something small, then open Inglenook: it's in Bills and renewals, Months and budgets. To stop, switch this off and delete the automation.")
            }
            .lookRows()

            Section {
                HowThisWorksLink("What is kept, and where", paragraphs: Self.facts)
            }
            .lookRows()
        }
        .pushedTitle("Save payments")
        .moneySheet($sheet)
        .lookPage()
    }

    private func set(_ on: Bool) {
        problem = nil
        do { try model.setSavingPayments(on) } catch { problem = error.localizedDescription }
    }

    private func turnOnCapture() async {
        var grant = model.vault.policy.grant(for: .capture)
        grant.access = .read
        await model.setGrant(grant, for: .capture)
    }
}

/// On Months and budgets, the way to the switch.
struct SavePaymentsLink: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        #if os(iOS)
        Section {
            NavigationLink { SavePaymentsView() } label: { ValueRow("Save payments as you spend", value: model.savingPayments ? "On" : "Off") }
                .accessibilityIdentifier("money-save-payments")
        }
        .lookRows()
        #endif
    }
}

// MARK: On a month's page

/// What Inglenook asks about payments saved as they were spent, how many were missed, and the way to them all. Nothing
/// when there are none.
struct SpentAsksSections: View {
    @Environment(AppModel.self) private var model
    @State private var problem: String?

    var body: some View {
        if let book = model.keptPayments, let kept = model.moneyMonths, !book.spent.isEmpty || book.missed > 0 {
            let maybes = book.maybes(accounts: kept.accounts)
            let old = book.unmatched(kept: kept, today: StatementDay(Date(), calendar: .current))
            if !maybes.isEmpty {
                Section {
                    ForEach(maybes) { maybe in
                        Marked(PlaceFace(payee: maybe.spent.placeName)) { Text(maybe.text) }
                        Button("The same payment") { attempt { try model.isSamePayment(maybe) } }
                            .accessibilityHint(maybe.spent.placeName)
                        Button("Two payments") { attempt { try model.changePayments { $0.areTwo(maybe) } } }
                            .accessibilityHint(maybe.spent.placeName)
                    }
                } header: {
                    SectionHeader("Is this the same payment?")
                } footer: {
                    FooterText("The amount and the day fit, under another name. It's counted once until you say.")
                }
                .lookRows()
            }
            if !old.isEmpty {
                Section {
                    ForEach(old) { one in
                        Marked(PlaceFace(payee: one.placeName)) { Text("\(one.amountText) at \(one.placeName), \(MoneyText.day(one.day))") }
                        Button("Keep it") { attempt { try model.changePayments { $0.keep(one.id) } } }
                            .accessibilityHint(one.placeName)
                        Button("Remove it", role: .destructive) { attempt { try model.changePayments { $0.remove(one.id) } } }
                            .accessibilityHint(one.placeName)
                    }
                } header: {
                    SectionHeader("Was this refunded or cancelled?")
                } footer: {
                    FooterText("Two weeks on, no statement has it. A card that was declined can leave one too. If you keep it, it goes on counting.")
                }
                .lookRows()
            }
            Section {
                if !book.spent.isEmpty {
                    NavigationLink { SpentPaymentsView() } label: { ValueRow("Not on a statement yet", value: "\(book.spent.count)") }
                        .accessibilityIdentifier("money-spent")
                }
                if book.missed > 0 {
                    NoticeRow(book.missed == 1 ? "1 payment wasn't saved, because Inglenook's inbox was full or wasn't opened in time. Its statement will have it."
                              : "\(book.missed) payments weren't saved, because Inglenook's inbox was full or wasn't opened in time. Their statements will have them.", kind: .warning)
                    Button("OK") { attempt { try model.changePayments { $0.clearMissed() } } }
                        .accessibilityHint("Takes this line away")
                }
                if let problem { NoticeRow(problem, kind: .problem) }
            }
            .lookRows()
        }
    }

    private func attempt(_ change: () throws -> Void) {
        problem = nil
        do { try change() } catch { problem = error.localizedDescription }
    }
}

/// "£12 at the butcher's", typed or dictated, and read by plain code.
struct AddPaymentSection: View {
    @Environment(AppModel.self) private var model
    @State private var words = ""
    @State private var added: String?
    @State private var problem: String?
    @State private var there: String?

    private var isBlank: Bool { words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        Section {
            TextField("£12 at the butcher's", text: $words, axis: .vertical)
                .lineLimit(1...4)
                .accessibilityLabel("A payment to add")
                .accessibilityIdentifier("payment-words")
                .onChange(of: words) {
                    there = nil
                    problem = nil
                    if !isBlank { added = nil }
                }
            if let there {
                NoticeRow(there, kind: .warning)
                Button("It's another one, add it too") { add(anyway: true) }
                Button("Leave it out") { words = "" }
            } else {
                Button("Add the payment", systemImage: "plus") { add() }
                    .disabled(isBlank)
                    .accessibilityIdentifier("payment-add")
            }
            if let added { NoticeRow(added, kind: .done) }
            if let problem { NoticeRow(problem, kind: .problem) }
        } header: {
            SectionHeader("Add one by hand")
        } footer: {
            FooterText("Say how much, where, and when if it wasn't today, such as \"I spent £4.50 at the bakery yesterday\". It's read on this device, no AI sees it, and it's kept behind the money lock.")
        }
        .lookRows()
    }

    private func add(anyway: Bool = false) {
        switch model.addTypedPayment(words, anyway: anyway) {
        case .added(let what):
            words = ""
            added = what
        case .problem(let why): problem = why
        case .thereAlready(let what): there = what
        }
    }
}

// MARK: Not on a statement yet

struct SpentPaymentsView: View {
    @Environment(AppModel.self) private var model
    @State private var sheet: MoneySheet?
    @State private var confirming = false
    @State private var problem: String?

    var body: some View {
        List {
            if model.moneyLockIsOn { MoneyLockedSection(sheet: $sheet) }
            if !model.moneyIsLocked {
                let spent = Array((model.keptPayments?.spent ?? []).reversed())
                let kinds = model.kinds(of: spent)
                Section {
                    if spent.isEmpty {
                        EmptyState(title: "Nothing waiting", systemImage: "creditcard",
                                   message: "A payment saved as you spend, or added by hand, is here until a statement has it.")
                    }
                    ForEach(spent) { one in
                        NavigationLink { SpentPaymentView(paymentID: one.id) } label: { SpentRow(one: one, category: kinds[one.id]) }
                    }
                    .onDelete { offsets in
                        let gone = offsets.map { spent[$0].id }
                        attempt { try model.changePayments { book in gone.forEach { book.remove($0) } } }
                    }
                    if let problem { NoticeRow(problem, kind: .problem) }
                } footer: {
                    if !spent.isEmpty {
                        FooterText("These count in their month's spending. When you read a statement, each gives way to its line there. An amount in another currency counts only then.")
                    }
                }
                .lookRows()
                if !spent.isEmpty {
                    Section {
                        Button("Delete all of these", role: .destructive) { confirming = true }
                            .confirmationDialog("Delete all of these?", isPresented: $confirming, titleVisibility: .visible) {
                                Button("Delete all", role: .destructive) { attempt { try model.changePayments { $0.removeSpent() } } }
                            } message: {
                                Text("They stop counting. A statement you read later still has them.")
                            }
                    }
                    .lookRows()
                }
            }
            SavePaymentsLink()
        }
        .pushedTitle("Not on a statement yet")
        .moneySheet($sheet)
        .lookPage()
    }

    private func attempt(_ change: () throws -> Void) {
        problem = nil
        do { try change() } catch { problem = error.localizedDescription }
    }
}

private struct SpentRow: View {
    let one: SpentPayment
    /// What kind of place it is counted as. Nil for one with no name to go by.
    let category: MoneyCategory?

    private var detail: String {
        if one.byHand { return MoneyText.day(one.day) + ". By hand" }
        let when = "\(MoneyText.day(one.day)), \(one.at.formatted(date: .omitted, time: .shortened))"
        return one.card.map { "\(when). \($0)" } ?? when
    }

    var body: some View {
        Marked(PlaceFace(payee: one.placeName, category: category)) {
            VStack(alignment: .leading, spacing: 2) {
                ValueRow(one.placeName, value: one.amountText)
                Text(detail).font(.footnote).foregroundStyle(Brand.inkMuted)
                if let note = one.note { Text(note).font(.footnote).foregroundStyle(Color.primary) }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// One of them: what kind of place, a note, and Delete.
struct SpentPaymentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let paymentID: UUID
    @State private var note = ""
    @State private var problem: String?

    var body: some View {
        List {
            if let book = model.keptPayments, let kept = model.moneyMonths, let one = book.spent.first(where: { $0.id == paymentID }) {
                let kind = book.kind(of: one, kept: kept, bills: model.dueItems)
                Section { SpentRow(one: one, category: kind) }
                    .lookRows()
                if let kind {
                    PlaceLookSection(name: one.placeName, payee: one.placeName, category: kind,
                                     payments: book.everything(accounts: kept.accounts))
                    Section {
                        Picker("Kind of place", selection: Binding(get: { kind }, set: { choose($0, for: one) })) {
                            ForEach(MoneyCategory.allCases) { Label($0.label, systemImage: $0.symbol).tag($0) }
                        }
                        .tint(Brand.inkMuted)
                    } footer: {
                        FooterText("It counts for every payment here, and stays when a statement has this one.")
                    }
                    .lookRows()
                }
                Section {
                    TextField("What it was for", text: $note, axis: .vertical)
                        .lineLimit(1...4)
                        .accessibilityLabel("Note")
                        .accessibilityIdentifier("spent-note")
                    if note.trimmingCharacters(in: .whitespacesAndNewlines) != one.note ?? "" {
                        Button("Save the note") { attempt { try model.changePayments { $0.setNote(note, for: paymentID) } } }
                    }
                } header: {
                    SectionHeader("Note")
                }
                .lookRows()
                Section {
                    Button("Delete this payment", role: .destructive) {
                        attempt {
                            try model.changePayments { $0.remove(paymentID) }
                            dismiss()
                        }
                    }
                    if let problem { NoticeRow(problem, kind: .problem) }
                } footer: {
                    FooterText("It stops counting. A statement you read later still has it.")
                }
                .lookRows()
            } else {
                Section {
                    NoticeRow(model.moneyIsLocked ? "Money is locked. Go back to unlock it." : "This payment isn't here any more.", kind: .warning)
                }
                .lookRows()
            }
        }
        .onAppear { note = model.keptPayments?.spent.first { $0.id == paymentID }?.note ?? "" }
        .pushedTitle("Payment")
        .lookPage()
    }

    private func choose(_ kind: MoneyCategory, for one: SpentPayment) {
        attempt { try model.sortPlaces([PaymentKey.payee(one.placeName): kind], bills: model.dueItems) }
    }

    private func attempt(_ change: () throws -> Void) {
        problem = nil
        do { try change() } catch { problem = error.localizedDescription }
    }
}

// MARK: What Inglenook knows

/// Settings, What Inglenook knows: payments on no statement yet, and those that wait for money to be unlocked, to see
/// or delete (rule 6).
struct SpentKnownSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let waiting = model.vault.moneyLock?.paymentsWaitingCount ?? 0
        let spent = model.keptPayments?.spent.count ?? 0
        if waiting > 0 || spent > 0 || model.savingPayments {
            Section {
                if model.moneyIsLocked {
                    NavigationLink("Unlock money to see payments as you spend") { SpentPaymentsView() }
                } else {
                    NavigationLink { SpentPaymentsView() } label: { ValueRow("Not on a statement yet", value: "\(spent)") }
                }
                if waiting > 0 {
                    ValueRow("Waiting for money to be unlocked", value: "\(waiting)")
                    Button("Delete those unread", role: .destructive) { model.deletePaymentsWaiting() }
                }
            } header: {
                SectionHeader("Payments as you spend")
            } footer: {
                FooterText("The day and time, the place, the amount and the card's name, with any note of yours, from the automation you made in Shortcuts or typed by you. Behind the money lock, on this device only, until a statement has them. No AI sees these.")
            }
            .lookRows()
        }
    }
}
