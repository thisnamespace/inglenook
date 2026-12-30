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
    @State private var worked: Worked?

    struct Worked {
        let all: [Payment]
        let spending: SpendingMonth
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
                groups(worked)
                if !worked.spending.unplannedPlaces.isEmpty { unplanned(worked) }
            } else {
                Section { ProgressView("Adding up") }.lookRows()
            }
        }
        .task(id: Asked(month: month, book: book, kept: kept, bills: bills)) {
            let month = month, book = book, kept = kept, bills = bills
            let made = await Task.detached(priority: .userInitiated) {
                let all = book.all(accounts: kept.accounts)
                return Worked(all: all, spending: SpendingMonth(all, month: month, bills: bills, kept: kept))
            }.value
            if !Task.isCancelled { worked = made }
        }
    }

    private func planned(_ worked: Worked) -> some View {
        let split = worked.spending.split
        return Section {
            Text(split.text)
            ProgressView(value: split.share).accessibilityHidden(true)
            if worked.spending.unnamedRegulars > 0 {
                NoticeRow("\(MoneyText.pounds(worked.spending.unnamedRegulars)) of that is Direct Debits and standing orders that aren't in Bills yet. Say what they are when you read a statement, and they count as planned.")
            }
        } header: {
            SectionHeader("Planned and unplanned")
        } footer: {
            FooterText("Planned is anything in Bills, and what stays within a budget. The rest is unplanned, with whatever went over a budget.")
        }
        .lookRows()
    }

    private func groups(_ worked: Worked) -> some View {
        Section {
            ForEach(worked.spending.groups) { group in
                NavigationLink { SpendingGroupView(groupID: group.id, worked: $worked, bills: bills) } label: {
                    SpendingRow(name: group.group.label, pence: group.pence, before: group.before, split: group.split)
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
                NavigationLink { SpendingPlaceView(start: place, worked: $worked, bills: bills) } label: { ValueRow(place.payee, value: place.text) }
            }
        } header: {
            SectionHeader("Most of the unplanned")
        }
        .lookRows()
    }
}

/// Said under a month with only its totals.
struct SpendingOffer: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section {
            if model.moneyLockIsOn {
                Text("Only this month's totals are kept. Read its statements again to look into each payment.")
            } else {
                NavigationLink("Set up the money lock to keep each payment") { MoneyLockView() }
            }
        } footer: {
            FooterText("Then you can go from food to a shop to each payment, and see what was planned, in any month.")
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
            ValueRow(name, value: (pence < 0 ? "-" : "") + MoneyText.pounds(pence))
            if split.total > 0 { Text(split.text).font(.footnote).foregroundStyle(Color.primary) }
            if let change { Text(change).font(.footnote).foregroundStyle(Brand.inkMuted) }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Food: food shopping and eating out, each with its places.
// The month's sums are worked out again on the month's page after a change, and these read them from there, so
// a place moved to another category leaves Food at once (30 Dec 2026: it stayed, with the old totals).
struct SpendingGroupView: View {
    let groupID: SpendingMonth.Group.ID
    @Binding var worked: SpendingSections.Worked?
    let bills: [DueItem]

    var body: some View {
        if let worked, let group = worked.spending.groups.first(where: { $0.id == groupID }) {
            list(group, worked)
        } else {
            List { Section { Text("Nothing is here this month now.") }.lookRows() }.lookPage()
        }
    }

    private func list(_ group: SpendingMonth.Group, _ worked: SpendingSections.Worked) -> some View {
        List {
            Section { SpendingRow(name: worked.spending.month.label, pence: group.pence, before: group.before, split: group.split) }
                .lookRows()
            ForEach(group.kinds) { kind in
                Section {
                    ForEach(kind.places) { place in
                        NavigationLink { SpendingPlaceView(start: place, worked: $worked, bills: bills) } label: { ValueRow(place.payee, value: place.text) }
                    }
                } header: {
                    SectionHeader("\(kind.category.label), \(MoneyText.pounds(kind.pence))")
                }
                .lookRows()
            }
        }
        .pushedTitle(group.group.label)
        .lookPage()
    }
}

/// One place: its payments in the month, what it came to in others, and its category to change.
struct SpendingPlaceView: View {
    @Environment(AppModel.self) private var model
    /// The place as it was when opened, until the month is worked out again.
    let start: PlaceTotal
    @Binding var worked: SpendingSections.Worked?
    let bills: [DueItem]
    @State private var problem: String?

    /// The place as the month now has it, in whichever category it is in.
    private var place: PlaceTotal {
        let all = (worked?.spending.groups ?? []).flatMap(\.kinds).flatMap(\.places) + (worked?.spending.unplannedPlaces ?? [])
        return all.first { $0.key == start.key } ?? start
    }

    var body: some View {
        if let worked { page(worked) } else { ProgressView("Adding up") }
    }

    private func page(_ worked: SpendingSections.Worked) -> some View {
        let place = place
        let history = SpendingMonth.history(of: place.key, in: worked.all)
        return List {
            Section {
                ForEach(worked.spending.payments(to: place)) { payment in
                    VStack(alignment: .leading, spacing: 2) {
                        ValueRow(MoneyText.day(payment.day), value: MoneyText.payment(payment.pence))
                        if let account = payment.origin.account { Text(account).font(.footnote).foregroundStyle(Brand.inkMuted) }
                    }
                    .accessibilityElement(children: .combine)
                }
            } header: {
                SectionHeader(worked.spending.month.label)
            }
            .lookRows()
            Section {
                Picker("Kind of place", selection: Binding(get: { place.category }, set: { choose($0) })) {
                    ForEach(MoneyCategory.allCases) { Text($0.label).tag($0) }
                }
                .tint(Brand.inkMuted)
                if let problem { NoticeRow(problem, kind: .problem) }
            } footer: {
                FooterText("It counts for every payment here, in every month you've kept.")
            }
            .lookRows()
            if history.count > 1 {
                Section {
                    ForEach(history, id: \.month) { one in
                        ValueRow(one.month.label, value: MoneyText.pounds(one.pence) + (one.times == 1 ? ", once" : ", \(one.times) times"))
                    }
                } header: {
                    SectionHeader("Each month")
                }
                .lookRows()
            }
        }
        .pushedTitle(place.payee)
        .lookPage()
    }

    private func choose(_ category: MoneyCategory) {
        do {
            // It stays open, showing the new category, while the month is worked out again behind it.
            try model.sortPlaces([start.key: category], bills: bills)
        } catch {
            problem = error.localizedDescription
        }
    }
}
