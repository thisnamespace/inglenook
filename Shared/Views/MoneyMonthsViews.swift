import InglenookCore
import SwiftUI

// Monthly totals and budgets (Michael, 27 Dec 2026): the offer to keep a statement's totals, a page for
// each month, the budgets, "Time to share a statement", and the list in What Inglenook knows. The rules
// are `MoneyMonths` and `MoneyMonthPage` in InglenookCore, and all of it is read and written through
// `AppModel+Money.swift`, so nothing here has a figure while the money lock is closed. No AI is asked anything.

// MARK: Keeping a statement's totals

/// What was typed and kept for each statement on the sheet, by its place there. Dropped with the sheet.
struct KeepingTotals {
    struct Done {
        let text: String
        /// The categories it was kept with, so a later change can be offered.
        let corrections: [String: MoneyCategory]
        /// Each payment was kept, and not only the totals: the money lock was on.
        let withPayments: Bool
    }

    var names: [Int: String] = [:]
    var done: [Int: Done] = [:]
    var problems: [Int: String] = [:]
}

/// Under a statement just read: a name for the account, and one tap to keep the month's totals.
struct KeepTotalsSection: View {
    @Environment(AppModel.self) private var model
    /// One account's, oldest first.
    let statements: [Statement]
    /// The first one's place on the sheet.
    let index: Int
    /// Nothing else is on the sheet, so there is no need to say whose this is.
    let isOnly: Bool
    let corrections: [String: MoneyCategory]
    @Binding var keeping: KeepingTotals

    private var name: String { keeping.names[index] ?? "" }

    /// "Card, 12 statements, January 2025 to December 2025".
    private var whose: String {
        let days = statements.compactMap(\.first) + statements.compactMap(\.last)
        let count = statements.count == 1 ? "1 statement" : "\(statements.count) statements"
        guard let first = days.min(), let last = days.max() else { return count }
        let from = MoneyMonth(first).label, to = MoneyMonth(last).label
        return (statements[0].isCard ? "Card, " : "Account, ") + count + ", " + (from == to ? from : "\(from) to \(to)")
    }

    var body: some View {
        Section {
            if !isOnly || statements.count > 1 { Text(whose).foregroundStyle(Brand.inkMuted) }
            if let kept = model.moneyMonths {
                if let done = keeping.done[index] {
                    NoticeRow(done.text, kind: .done)
                    // The lock was set up after: these are still here, so nothing has to be read again.
                    if model.moneyLockIsOn, !done.withPayments {
                        Text("The money lock is on now, so each payment can be kept too.")
                        Button("Keep each payment too", systemImage: "tray.and.arrow.down", action: keep)
                            .accessibilityIdentifier("statement-keep-payments-\(index)")
                    } else if done.corrections != corrections {
                        Button("Keep your changed categories too", systemImage: "arrow.triangle.2.circlepath", action: keep)
                    }
                } else {
                    TextField("Such as Puffin card", text: Binding(get: { name }, set: { typed in
                        keeping.names[index] = typed
                        keeping.problems[index] = nil
                    }))
                    .accessibilityLabel("A name for this account")
                    .accessibilityIdentifier("statement-account-\(index)")
                    ForEach(kept.accounts.filter { $0 != name }, id: \.self) { account in
                        Button("Use \(account)") { keeping.names[index] = account }
                    }
                    if statements.count == 1, let notice = kept.notice(keeping: statements[0], as: name) { NoticeRow(notice, kind: .warning) }
                    Button("Keep the monthly totals", systemImage: "tray.and.arrow.down", action: keep)
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("statement-keep-\(index)")
                }
                if let problem = keeping.problems[index] { NoticeRow(problem, kind: .problem) }
                if !model.moneyLockIsOn {
                    NavigationLink("Set up the money lock to keep each payment") { MoneyLockView() }
                }
            }
        } header: {
            SectionHeader("Keep the monthly totals")
        } footer: {
            FooterText((model.moneyLockIsOn
                ? "Keeps every payment and each month's totals behind the money lock, on this device only, so you can look into any month later. Never an account number or the file. "
                : "Keeps one figure for each category in each month, the name you give, the days it covers and a scrambled mark that knows this statement again, and no payment. With the money lock on, each payment is kept too, so you can look into any month later. ")
                + "Name an account as your statements write it, so money moved between your own isn't counted as spending.")
        }
        .lookRows()
    }

    private func keep() {
        do {
            let others = keeping.names.filter { $0.key != index }.map(\.value)
            let done = try model.keepStatements(statements, as: name, beside: others, corrections: corrections)
            keeping.done[index] = KeepingTotals.Done(text: done.text, corrections: corrections, withPayments: model.moneyLockIsOn)
            keeping.names[index] = done.account
            keeping.problems[index] = nil
            model.update { $0.statementReminder.answer(on: StatementDay(Date(), calendar: .current)) }
        } catch {
            keeping.problems[index] = error.localizedDescription
        }
    }
}

// MARK: A month

/// Each month's totals by category, against the month before and the budgets, with the bills due.
struct MoneyMonthsView: View {
    @Environment(AppModel.self) private var model
    @State private var chosen: MoneyMonth?
    @State private var sheet: MoneySheet?
    @State private var readingStatement = false
    @State private var budgeting = false
    @State private var confirmingDelete = false
    @State private var problem: String?
    @State private var door: MoneyDoor?
    /// A payment being typed, here so it outlasts its section, which goes while money is locked.
    @State private var payment = ""

    /// One month, when it was opened from a list of them.
    init(month: MoneyMonth? = nil) {
        _chosen = State(initialValue: month)
    }

    var body: some View {
        let today = StatementDay(Date(), calendar: .current)
        let bills = model.spendingBills
        List {
            if model.moneyLockIsOn { MoneyLockedSection(sheet: $sheet) }
            if let kept = model.moneyMonths {
                let soFar = model.spentSoFar
                let months = Set(kept.months + soFar.months + [MoneyMonth(today)]).sorted(by: >)
                let newest = (kept.months + soFar.months).max() ?? MoneyMonth(today)
                let month = chosen.flatMap { months.contains($0) ? $0 : nil } ?? newest
                let page = MoneyMonthPage(kept, month: month, today: today, soFar: soFar)
                summary(page, months: months)
                // Nothing in: the way to put something in comes next, and not under everything else.
                if page.isEmpty { adding(kept) }
                SpentAsksSections { door = $0 }
                let without = page.isEmpty ? [] : (model.keptPayments ?? .empty).withoutPayments(in: month, kept: kept)
                if let book = model.keptPayments, book.showsEach(in: month, kept: kept) {
                    if !without.isEmpty {
                        SpendingOffer(accounts: without) { readingStatement = true }
                        categories(page)
                    }
                    SpendingSections(month: month, book: book, kept: kept, bills: bills, open: { door = $0 }, without: without,
                                     compares: page.isLikeForLike && book.hasEach(in: month, kept: kept))
                } else {
                    if !page.rows.isEmpty { categories(page) }
                    // A month with nothing spent has no payments to go and get.
                    if !page.isEmpty, !model.moneyLockIsOn || !without.isEmpty { SpendingOffer { readingStatement = true } }
                }
                if !page.accounts.isEmpty || !page.missing.isEmpty { accounts(page) }
                due(bills, in: month)
                if model.moneyLockIsOn { AddPaymentSection(words: $payment) }
                // Once is enough where the totals alone are kept: the offer above has it.
                if !page.isEmpty { adding(kept, reads: !model.moneyLockIsOn || without.isEmpty) }
                if !page.isEmpty { deleting(month) }
            }
            Section {
                NavigationLink { MoneySavingsView() } label: { Label("Where you could save", systemImage: "magnifyingglass") }
            }
            .lookRows()
            StatementReminderPicker()
            SavePaymentsLink()
            CompanyLogosLink()
        }
        .pushedTitle("Months and budgets")
        .moneySheet($sheet)
        .navigationDestination(item: $door) { $0.destination }
        .sheet(isPresented: $readingStatement) { StatementView(bills: bills).talksInFront() }
        .sheet(isPresented: $budgeting) { MoneyBudgetsForm(kept: model.moneyMonths ?? .empty).talksInFront() }
        .lookPage()
    }

    private func summary(_ page: MoneyMonthPage, months: [MoneyMonth]) -> some View {
        Section {
            if months.count > 1 {
                Picker("Month", selection: Binding(get: { page.month }, set: { chosen = $0 })) {
                    ForEach(months) { Text($0.label).tag($0) }
                }
                .accessibilityIdentifier("money-month")
                #if os(iOS)
                // A menu's value beside its label was cut to "Dece…2026" at the largest text (30 Dec 2026).
                .modifier(MonthPickerStyle())
                #endif
            }
            if page.isEmpty {
                EmptyState(title: "Nothing in for \(page.month.label) yet", systemImage: "chart.bar.doc.horizontal",
                           message: "Read a bank or card statement and choose to keep its totals. They show here by kind of spending, a month at a time.")
                if let upToDate = page.upToDate { Text(upToDate) }
            } else {
                Text(page.headline).font(.headline)
                if let upToDate = page.upToDate { Text(upToDate).accessibilityIdentifier("money-up-to-date") }
                if let against = page.against { Text(against).foregroundStyle(Brand.inkMuted) }
                ForEach(page.budgetLines, id: \.self) { NoticeRow($0) }
                ForEach(page.whySoFar, id: \.self) { NoticeRow($0) }
            }
        } header: {
            SectionHeader(page.isRunning && !page.isEmpty ? "This month so far, \(page.month.label)" : page.month.label)
        } footer: {
            if !page.isEmpty {
                FooterText("Refunds are taken off, and money moved between your own accounts isn't counted."
                    + (page.spentBefore != nil && !page.isLikeForLike ? " The two months don't have the same accounts and days in, so Inglenook doesn't say more or less." : ""))
            }
        }
        .lookRows()
    }

    private func categories(_ page: MoneyMonthPage) -> some View {
        Section {
            ForEach(page.rows) { row in
                Marked(PlaceFace(row.category)) {
                    VStack(alignment: .leading, spacing: 2) {
                        ValueRow(row.category.label, value: page.amount(row))
                        if let left = page.left(row) { Text(left).font(.footnote).foregroundStyle(Color.primary) }
                        if let against = page.against(row) { Text(against).font(.footnote).foregroundStyle(Brand.inkMuted) }
                    }
                }
                .accessibilityElement(children: .combine)
            }
        } header: {
            SectionHeader("By category")
        }
        .lookRows()
    }

    private func accounts(_ page: MoneyMonthPage) -> some View {
        Section {
            ForEach(page.accounts) { account in
                Marked(PlaceFace(account: account.name)) { Text(page.text(account)) }
            }
            ForEach(page.missing, id: \.self) { name in
                Marked(PlaceFace(account: name)) { Text("\(name), not in yet").foregroundStyle(Brand.inkMuted) }
            }
        } header: {
            SectionHeader("Whose statements are in")
        } footer: {
            FooterText("The days run from each statement's first line to its last.")
        }
        .lookRows()
    }

    @ViewBuilder private func due(_ bills: [DueItem], in month: MoneyMonth) -> some View {
        let due = MoneyMonthPage.due(bills, in: month, calendar: .current)
        if !due.isEmpty {
            Section {
                ForEach(due) { Text($0.text) }
            } header: {
                SectionHeader("Bills due")
            } footer: {
                FooterText("From Bills and renewals, as it has them now.")
            }
            .lookRows()
        }
    }

    private func adding(_ kept: MoneyMonths, reads: Bool = true) -> some View {
        Section {
            if reads { ReadStatementRows { readingStatement = true } }
            Button(kept.budgeted.isEmpty ? "Set a budget" : "Change your budgets", systemImage: "slider.horizontal.3") { budgeting = true }
                .accessibilityIdentifier("money-budgets")
        } footer: {
            FooterText("Only you add to this. Inglenook isn't connected to your bank, never pays or moves money, and gives no advice. No AI sees any of it.")
        }
        .lookRows()
    }

    private func deleting(_ month: MoneyMonth) -> some View {
        Section {
            Button("Delete \(month.label)", role: .destructive) { confirmingDelete = true }
                .confirmationDialog("Delete \(month.label)?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                    Button("Delete", role: .destructive) {
                        do {
                            try model.deleteMoneyMonth(month)
                            chosen = nil
                            problem = nil
                        } catch {
                            problem = error.localizedDescription
                        }
                    }
                } message: {
                    Text("Every account's totals and payments for the month go. Your budgets stay, and you can read its statements again.")
                }
            if let problem { NoticeRow(problem, kind: .problem) }
        }
        .lookRows()
    }
}

/// A budget for each category, all of them optional.
struct MoneyBudgetsForm: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    private let opened: [MoneyCategory: String]
    @State private var typed: [MoneyCategory: String]
    @State private var error: String?

    init(kept: MoneyMonths) {
        var start: [MoneyCategory: String] = [:]
        for category in kept.budgeted {
            start[category] = kept.budget(category).map { String(Price.pounds($0).dropFirst()) }
        }
        opened = start
        _typed = State(initialValue: start)
    }

    private static let categories = MoneyCategory.allCases.filter(\.isSpending)

    private func words(_ category: MoneyCategory) -> String { (typed[category] ?? "").trimmingCharacters(in: .whitespaces) }
    private func isWrong(_ category: MoneyCategory) -> Bool { !words(category).isEmpty && Bills.pence(from: words(category)) == nil }
    private var hasChanges: Bool { Self.categories.contains { words($0) != opened[$0] ?? "" } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(Self.categories) { category in
                        VStack(alignment: .leading, spacing: 4) {
                            Marked(PlaceFace(category)) { Text(category.label) }
                            TextField("No budget", text: Binding(get: { typed[category] ?? "" }, set: { typed[category] = $0 }))
                                .accessibilityLabel("\(category.label), pounds a month")
                                .accessibilityIdentifier("budget-\(category.rawValue)")
                                #if os(iOS)
                                .keyboardType(.decimalPad)
                                #endif
                            if isWrong(category) { NoticeRow("Type an amount such as 400.", kind: .warning) }
                        }
                    }
                } header: {
                    SectionHeader("Pounds a month")
                } footer: {
                    FooterText("Leave any of them empty. Each month then says what is left. It is only a figure to look at: nothing stops you spending, and nobody is told.")
                }
                .lookRows()
                if let error {
                    Section { NoticeRow(error, kind: .problem) }
                    .lookRows()
                }
            }
            .numberPadDone()
            .lookPage()
            // Locked while it was open: no figure stays on the screen, and what was typed is there once it is unlocked.
            .coversMoney()
            .navigationTitle("Budgets")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .wayOut(keeping: $typed, as: .budgets, title: { _ in "" }, withoutAmounts: { _ in nil })
            .saveButton(missing: model.moneyIsLocked ? "Unlock money first."
                            : Self.categories.contains { isWrong($0) } ? "Type each amount as a number, such as 400." : nil) {
                if hasChanges { save() } else { dismiss() }
            }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 520)
        #endif
    }

    private func save() {
        do {
            try model.changeMoneyMonths { kept in
                for category in Self.categories { kept.setBudget(Bills.pence(from: words(category)), for: category) }
            }
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: Time to share a statement

/// The quiet line on the bills screen, on the day chosen and for a week after. Inside Inglenook only, never a
/// notification, and with no figure in it, so it shows while money is locked too.
struct StatementReminderSection: View {
    @Environment(AppModel.self) private var model
    /// Reads one there.
    let read: () -> Void

    var body: some View {
        let today = StatementDay(Date(), calendar: .current)
        if model.vault.statementReminder.shows(on: today) {
            Section {
                if model.captureOn {
                    Button(StatementReminder.line, systemImage: "doc.text.magnifyingglass", action: read)
                } else {
                    Text(StatementReminder.line)
                    ReadStatementRows(read: read)
                }
                Button("Not now") { model.update { $0.statementReminder.answer(on: today) } }
                    .accessibilityHint("It isn't said again until next month")
            }
            .lookRows()
        }
    }
}

/// The same line on Home, which opens that screen.
struct HomeStatementCard: View {
    @Environment(AppModel.self) private var model
    let card: HomeCard?
    let now: Date
    let openBills: () -> Void

    var body: some View {
        let today = StatementDay(now, calendar: .current)
        if model.vault.statementReminder.shows(on: today) {
            HomeNote(card, title: StatementReminder.line, identifier: "home-statement", open: openBills,
                     also: [HomeNoteChoice("Not now", "clock") { model.update { $0.statementReminder.answer(on: today) } }])
        }
    }
}

/// Which day of the month the line shows, or Off.
private struct StatementReminderPicker: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section {
            Picker(StatementReminder.line, selection: Binding(
                get: { model.vault.statementReminder.day },
                set: { day in model.update { $0.statementReminder.set(day, today: StatementDay(Date(), calendar: .current)) } })) {
                Text("Off").tag(Int?.none)
                ForEach(Array(StatementReminder.days), id: \.self) { Text(StatementReminder.label($0)).tag(Int?.some($0)) }
            }
            .accessibilityIdentifier("statement-reminder")
        } footer: {
            FooterText("A line inside Inglenook each month from the day you choose, for a week or until you've kept a statement. Never a notification.")
        }
        .lookRows()
    }
}

// MARK: What Inglenook knows

/// Settings, Privacy, What Inglenook knows: every month kept, the budgets and the reminder, to open, export or
/// delete (rule 6). With money locked it says only that there may be some.
struct MoneyMonthsKnownSection: View {
    @Environment(AppModel.self) private var model
    @State private var confirming = false
    @State private var problem: String?

    var body: some View {
        let kept = model.moneyMonths
        let reminder = model.vault.statementReminder.day
        if kept == nil || kept?.isEmpty == false || reminder != nil {
            Section {
                if let kept {
                    ForEach(kept.months) { month in
                        NavigationLink { MoneyMonthsView(month: month) } label: {
                            Text(month.label)
                        }
                    }
                    .onDelete { offsets in
                        let months = offsets.map { kept.months[$0] }
                        do { try months.forEach(model.deleteMoneyMonth) } catch { problem = error.localizedDescription }
                    }
                    if !kept.budgeted.isEmpty {
                        NavigationLink { MoneyMonthsView() } label: { ValueRow("Budgets", value: "\(kept.budgeted.count)") }
                    }
                    if let book = model.keptPayments, !book.payments.isEmpty {
                        ValueRow("Payments kept", value: "\(book.payments.count)")
                        Button("Delete every payment, and keep the totals", role: .destructive) {
                            do { try model.deleteKeptPayments() } catch { problem = error.localizedDescription }
                        }
                    }
                    if kept.sortedCount > 0 {
                        ValueRow("Places you chose a category for", value: "\(kept.sortedCount)")
                        Button("Forget those choices") { change { $0.forgetSorted() } }
                    }
                    if kept.settledCount > 0 {
                        ValueRow("Payments you said aren't regular", value: "\(kept.settledCount)")
                        Button("Ask about them again") { change { $0.forgetSettled() } }
                    }
                } else {
                    NavigationLink("Unlock money to see monthly totals") { MoneyMonthsView() }
                }
                if let reminder {
                    ValueRow(StatementReminder.line, value: StatementReminder.label(reminder))
                    Button("Turn the reminder off") {
                        model.update { $0.statementReminder.set(nil, today: StatementDay(Date(), calendar: .current)) }
                    }
                }
                if let kept, !kept.isEmpty {
                    ShareLink("Export as a spreadsheet", item: kept.exportCSV(today: StatementDay(Date(), calendar: .current)))
                    Button("Delete every month and budget", role: .destructive) { confirming = true }
                        .confirmationDialog("Delete every month and budget?", isPresented: $confirming, titleVisibility: .visible) {
                            Button("Delete all", role: .destructive) {
                                change { $0 = .empty }
                                if model.keptPayments != nil { do { try model.deleteKeptPayments() } catch { problem = error.localizedDescription } }
                            }
                        } message: {
                            Text("Every payment kept, monthly total and budget goes and can't be brought back. Your bills stay.")
                        }
                }
                if let problem { NoticeRow(problem, kind: .problem) }
            } header: {
                SectionHeader("Monthly totals and budgets")
            } footer: {
                FooterText(kept == nil
                    ? "Behind the money lock. The day of the reminder isn't, since it holds no money."
                    : "One figure for each category in each month, from statements you chose to keep, with the name you gave each account, the days it covers and a scrambled mark so none counts twice. A payment you said isn't regular, and a place you chose a category for, are kept only as scrambled marks too. With the money lock on, every payment as well: its day, place and amount. On this device only, and no AI sees these. An export holds all of it but the marks, and goes only where you send it.")
            }
            .lookRows()
        }
    }

    private func change(_ change: (inout MoneyMonths) -> Void) {
        do {
            try model.changeMoneyMonths(change)
            problem = nil
        } catch {
            problem = error.localizedDescription
        }
    }
}

#if os(iOS)
/// The month picker as its own page at the accessibility sizes, where the value has a line to itself.
private struct MonthPickerStyle: ViewModifier {
    @Environment(\.dynamicTypeSize) private var size

    func body(content: Content) -> some View {
        if size.isAccessibilitySize { content.pickerStyle(.navigationLink) } else { content }
    }
}
#endif
