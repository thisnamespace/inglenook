import InglenookCore
import SwiftUI

// Looking into a month (Michael, 29 Dec 2026): kinds of spending, then places, then each payment, and how much of
// it was planned. From the payments behind the money lock (`PaymentBook`), so nothing here shows while that is
// closed. Plain code, and no AI is shown any of it.

/// On a month's page, in place of its plain list of categories.
struct SpendingSections: View {
    let month: MoneyMonth
    let book: PaymentBook
    let kept: MoneyMonths
    let bills: [DueItem]
    let open: (MoneyDoor) -> Void
    /// Accounts that have only their totals this month, so nothing of theirs is here.
    var without: [String] = []
    /// Whether this month and the one before have the same accounts and days in, so more or less means something.
    var compares = true
    @State private var worked: Worked?

    struct Worked {
        let all: [Payment]
        let spending: SpendingMonth
        /// The person's words about a payment, by its id.
        let notes: [String: String]
    }

    private struct Asked: Hashable {
        let month: MoneyMonth
        let book: PaymentBook
        let kept: MoneyMonths
        let bills: [DueItem]
    }

    var body: some View {
        Group {
            if let worked {
                planned(worked)
                if !worked.spending.groups.isEmpty { groups(worked) }
                if !worked.spending.unplannedPlaces.isEmpty { unplanned(worked) }
                PlaceLogosLink(places: worked.spending.groups.flatMap(\.kinds).flatMap(\.places)) { open(.logos(month)) }
            } else {
                Section { ProgressView("Adding up") }.lookRows()
            }
        }
        .task(id: Asked(month: month, book: book, kept: kept, bills: bills)) {
            let made = await Self.work(month: month, book: book, kept: kept, bills: bills)
            if !Task.isCancelled { worked = made }
        }
    }

    /// Off the main thread, since a year of payments is thousands.
    static func work(month: MoneyMonth, book: PaymentBook, kept: MoneyMonths, bills: [DueItem]) async -> Worked {
        await Task.detached(priority: .userInitiated) {
            let all = book.everything(accounts: kept.accounts)
            return Worked(all: all, spending: SpendingMonth(all, month: month, bills: bills, kept: kept), notes: book.notes)
        }.value
    }

    private func planned(_ worked: Worked) -> some View {
        let split = worked.spending.split
        return Section {
            Text(split.text)
            ProgressView(value: split.share).accessibilityHidden(true)
            if !without.isEmpty { NoticeRow("Without \(without.formatted()), so this isn't the whole month.") }
            if worked.spending.unnamedRegulars > 0 {
                NoticeRow("\(MoneyText.pounds(worked.spending.unnamedRegulars)) of that is Direct Debits and standing orders that aren't in Bills yet. Say what they are when you read a statement, and they count as planned.")
            }
        } header: {
            SectionHeader("Planned and unplanned")
        } footer: {
            FooterText("Planned is anything in Bills, and what stays within a budget.")
        }
        .lookRows()
    }

    private func groups(_ worked: Worked) -> some View {
        Section {
            ForEach(worked.spending.groups) { group in
                MoneyDoorRow { open(.group(month, group.id)) } label: {
                    Marked(PlaceFace(group.group)) {
                        SpendingRow(name: group.group.label, pence: group.pence, before: compares ? group.before : nil, split: group.split)
                    }
                }
                .accessibilityIdentifier("spending-\(group.id)")
            }
        } header: {
            SectionHeader("Where it went")
        } footer: {
            FooterText("Open one for its places, and a place for each payment.")
        }
        .lookRows()
    }

    private func unplanned(_ worked: Worked) -> some View {
        Section {
            ForEach(worked.spending.unplannedPlaces) { place in
                MoneyDoorRow { open(.place(month, place)) } label: {
                    Marked(PlaceFace(place)) { ValueRow(place.name, value: place.text) }
                }
            }
        } header: {
            SectionHeader("Most of the unplanned")
        }
        .lookRows()
    }
}

/// Said on a month with only its totals, or only some accounts' payments. Totals kept before the money lock was on
/// have no payments anywhere, so the statements are the only place to get them, and the way to read one is here.
struct SpendingOffer: View {
    @Environment(AppModel.self) private var model
    /// Those with only their totals, when others have their payments. Empty for all of them.
    var accounts: [String] = []
    let read: () -> Void

    var body: some View {
        Section {
            if model.moneyLockIsOn {
                Text(accounts.isEmpty ? "Only this month's totals are kept, and not its payments. Read its statements again to look into each payment."
                    : "Only the totals are kept for \(accounts.formatted()) this month. Read \(accounts.count == 1 ? "its statement" : "their statements") again to look into each payment.")
                    .accessibilityIdentifier("money-read-again")
                ReadStatementRows(read: read)
            } else {
                NavigationLink("Set up the money lock to keep each payment") { MoneyLockView() }
            }
        } footer: {
            FooterText(model.moneyLockIsOn
                ? "Give the account the same name as before, so nothing is counted twice."
                : "Then you can see each payment, and what was planned, in any month.")
        }
        .lookRows()
    }
}

private struct SpendingRow: View {
    let name: String
    let pence: Int
    let before: Int?
    let split: PlannedSplit

    private var change: String? {
        guard let before else { return nil }
        let more = pence - before
        return abs(more) < 100 ? "The same as the month before" : "\(MoneyText.pounds(more)) \(more > 0 ? "more" : "less") than the month before"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ValueRow(name, value: MoneyText.net(pence))
            if split.total > 0 { Text(split.text).font(.footnote).foregroundStyle(Color.primary) }
            if let change { Text(change).font(.footnote).foregroundStyle(Brand.inkMuted) }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Works the month out again from what is kept now, as the month's page does, so a page pushed from it follows a
/// change made on it (30 Dec 2026: a place moved to Shopping stayed under Food, with the old totals). Nil while
/// money is locked, so nothing shows then.
private struct LiveSpending: ViewModifier {
    @Environment(AppModel.self) private var model
    let month: MoneyMonth
    @Binding var worked: SpendingSections.Worked?

    private struct Asked: Hashable {
        let book: PaymentBook?
        let kept: MoneyMonths?
        let bills: [DueItem]
    }

    func body(content: Content) -> some View {
        content.task(id: Asked(book: model.keptPayments, kept: model.moneyMonths, bills: model.spendingBills)) {
            guard let book = model.keptPayments, let kept = model.moneyMonths else { worked = nil; return }
            let made = await SpendingSections.work(month: month, book: book, kept: kept, bills: model.spendingBills)
            if !Task.isCancelled { worked = made }
        }
    }
}

extension AppModel {
    /// The bills a month's spending is set against, as the month's page lists them.
    var spendingBills: [DueItem] {
        remindersOn ? DueRules.items(in: ticks.stillToDo(reminders), extras: billNotes) : []
    }
}

/// Food: food shopping and eating out, each with its places.
struct SpendingGroupView: View {
    @Environment(AppModel.self) private var model
    let month: MoneyMonth
    let groupID: SpendingMonth.Group.ID
    @State private var worked: SpendingSections.Worked?
    @State private var door: MoneyDoor?

    var body: some View {
        page
            .modifier(LiveSpending(month: month, worked: $worked))
            .navigationDestination(item: $door) { $0.destination }
            .coversMoney()
    }

    @ViewBuilder private var page: some View {
        if let worked, let group = worked.spending.groups.first(where: { $0.id == groupID }) {
            list(group, worked)
        } else if worked != nil {
            List { Section { Text("Nothing is here this month now.") }.lookRows() }.lookPage()
        } else {
            ProgressView("Adding up").frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// As on the month's page: "less than the month before" only when the two have the same accounts and days in.
    private var compares: Bool {
        guard let kept = model.moneyMonths else { return false }
        return model.keptPayments?.hasEach(in: month, kept: kept) == true
            && MoneyMonthPage(kept, month: month, today: StatementDay(Date(), calendar: .current), soFar: model.spentSoFar).isLikeForLike
    }

    private func list(_ group: SpendingMonth.Group, _ worked: SpendingSections.Worked) -> some View {
        List {
            Section { SpendingRow(name: worked.spending.month.label, pence: group.pence, before: compares ? group.before : nil, split: group.split) }
                .lookRows()
            ForEach(group.kinds) { kind in
                Section {
                    ForEach(kind.places) { place in
                        MoneyDoorRow { door = .place(month, place) } label: {
                            Marked(PlaceFace(place)) { ValueRow(model.moneyWords(place.name), value: model.moneyWords(place.text)) }
                        }
                    }
                } header: {
                    // With a budget, what was set beside what went (30 Dec 2026: the £400 showed nowhere here).
                    Marked(PlaceFace(kind.category)) {
                        SectionHeader(model.moneyIsLocked ? kind.category.label : "\(kind.category.label), \(MoneyText.net(kind.pence))"
                            + (model.moneyMonths?.budget(kind.category).map { " of \(MoneyText.pounds($0))" } ?? ""))
                    }
                }
                .lookRows()
            }
        }
        .pushedTitle(group.group.label)
        .lookPage()
    }
}

/// Logos for the month's places that have none (`PlaceLogosView`), with the month worked out afresh.
struct MonthPlaceLogosView: View {
    let month: MoneyMonth
    @State private var worked: SpendingSections.Worked?

    var body: some View {
        Group {
            if let worked {
                PlaceLogosView(places: worked.spending.groups.flatMap(\.kinds).flatMap(\.places), payments: worked.all)
            } else {
                ProgressView("Adding up").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .modifier(LiveSpending(month: month, worked: $worked))
        .coversMoney()
    }
}

/// One place: its payments in the month, what it came to in others, and its category to change.
struct SpendingPlaceView: View {
    @Environment(AppModel.self) private var model
    let month: MoneyMonth
    /// The place as it was when opened, until the month is worked out again.
    let start: PlaceTotal
    @State private var worked: SpendingSections.Worked?
    @State private var problem: String?

    /// The place as the month now has it, in whichever category it is in.
    private var place: PlaceTotal {
        let all = (worked?.spending.groups ?? []).flatMap(\.kinds).flatMap(\.places) + (worked?.spending.unplannedPlaces ?? [])
        return all.first { $0.key == start.key } ?? start
    }

    var body: some View {
        Group {
            if let worked { page(worked) } else { ProgressView("Adding up").frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .modifier(LiveSpending(month: month, worked: $worked))
        .coversMoney()
    }

    private func page(_ worked: SpendingSections.Worked) -> some View {
        let place = place
        let history = SpendingMonth.history(of: place.key, in: worked.all)
        return List {
            Section {
                ForEach(worked.spending.payments(to: place)) { payment in
                    VStack(alignment: .leading, spacing: 2) {
                        ValueRow(MoneyText.day(payment.day), value: model.moneyWords(MoneyText.payment(payment.pence, from: place.category)))
                        if let account = payment.origin.account { Text(model.moneyWords(account)).font(.footnote).foregroundStyle(Brand.inkMuted) }
                        if payment.origin.isSpent { Text("Not on a statement yet").font(.footnote).foregroundStyle(Brand.inkMuted) }
                        if let note = worked.notes[payment.id] { Text(model.moneyWords(note)).font(.footnote).foregroundStyle(Color.primary) }
                    }
                    .accessibilityElement(children: .combine)
                }
            } header: {
                SectionHeader(worked.spending.month.label)
            }
            .lookRows()
            PlaceLookSection(name: place.name, payee: place.payee, category: place.category)
            Section {
                Picker("Kind of place", selection: Binding(get: { place.category }, set: { choose($0) })) {
                    ForEach(MoneyCategory.allCases) { Label($0.label, systemImage: $0.symbol).tag($0) }
                }
                .tint(Brand.inkMuted)
                if let problem { NoticeRow(problem, kind: .problem) }
            } footer: {
                FooterText("It counts for every payment here, in every month you've kept.")
            }
            .lookRows()
            if history.count > 1 {
                Section {
                    ForEach(history) { ValueRow($0.month.label, value: $0.text) }
                } header: {
                    SectionHeader("Each month")
                }
                .lookRows()
            }
        }
        .pushedTitle(place.name)
        .lookPage()
    }

    private func choose(_ category: MoneyCategory) {
        do {
            // It stays open, showing the new category, while the month is worked out again behind it.
            try model.sortPlaces([start.key: category], bills: model.spendingBills)
        } catch {
            problem = error.localizedDescription
        }
    }
}
