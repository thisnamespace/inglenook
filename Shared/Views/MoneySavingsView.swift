import InglenookCore
import SwiftUI

/// Where you could save (Michael, 29 Dec 2026): what goes out each month, what the subscriptions come to and
/// which aren't used, and what is worth a look. Sums in plain code (`Savings`) from Bills and the monthly
/// totals: no brain sees any of it, and it says what is so, never what to do.
struct MoneySavingsView: View {
    @Environment(AppModel.self) private var model
    @State private var sheet: MoneySheet?
    @State private var problem: String?

    private var bills: [DueItem] {
        model.remindersOn ? DueRules.items(in: model.ticks.listed(model.reminders, now: Date()), extras: model.billNotes) : []
    }

    var body: some View {
        let today = StatementDay(Date(), calendar: .current)
        List {
            if model.moneyLockIsOn { MoneyLockedSection(sheet: $sheet) }
            if let kept = model.moneyMonths {
                let items = bills
                let ideas = Savings.fromBills(items) + Savings.fromMonths(kept, today: today)
                let subscriptions = items.filter { $0.kind == .subscription }
                if ideas.isEmpty, subscriptions.isEmpty, kept.months.isEmpty {
                    Section {
                        EmptyState(title: "Nothing to go on yet", systemImage: "magnifyingglass",
                                   message: "Read a bank or card statement in Bills and renewals. Inglenook asks what the regular payments are, and adds up the rest a month at a time.")
                    }
                    .lookRows()
                }
                if !ideas.isEmpty { worthALook(ideas) }
                if !subscriptions.isEmpty { using(subscriptions, total: SubscriptionReview.total(items)) }
                let paid = items.filter { [.bill, .subscription, .insurance].contains($0.kind) && $0.extras.use != .unused }
                if !paid.isEmpty { deals(paid) }
                let habits = MoneyHabits.lines(kept, today: today)
                if !habits.isEmpty { usual(habits) }
                if !kept.months.isEmpty { monthByMonth(kept, today: today) }
            }
        }
        .pushedTitle("Where you could save")
        .moneySheet($sheet)
        .lookPage()
    }

    private func worthALook(_ ideas: [SavingIdea]) -> some View {
        Section {
            if let headline = Savings.headline(ideas) { Text(headline).font(.headline) }
            ForEach(ideas) { NoticeRow($0.text) }
        } header: {
            SectionHeader("Worth a look")
        } footer: {
            FooterText("From what you've put in. Inglenook gives no advice and can't cancel anything: that is between you and whoever takes the money.")
        }
        .lookRows()
    }

    private func using(_ subscriptions: [DueItem], total: String?) -> some View {
        Section {
            if let total { Text(total) }
            ForEach(subscriptions) { item in
                Picker(selection: Binding(get: { item.extras.use }, set: { set($0, of: item) })) {
                    Text("Not said").tag(SubscriptionUse?.none)
                    ForEach(SubscriptionUse.allCases) { Text($0.label).tag(SubscriptionUse?.some($0)) }
                } label: {
                    Marked(PlaceFace(item)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title)
                            if let price = item.extras.price {
                                Text(SubscriptionReview.overAYear(price) ?? price.text).font(.footnote).foregroundStyle(Brand.inkMuted)
                            }
                        }
                    }
                }
                .tint(Brand.inkMuted)
            }
            if let problem { NoticeRow(problem, kind: .problem) }
        } header: {
            SectionHeader("Do you use them?")
        } footer: {
            FooterText("Once you say you're not using one, it is added up above until you stop it and delete it from Bills.")
        }
        .lookRows()
    }

    private func usual(_ habits: [String]) -> some View {
        Section {
            ForEach(habits, id: \.self) { Text($0) }
        } header: {
            SectionHeader("What's usual for you")
        } footer: {
            FooterText("From the monthly totals you've kept. Older statements make this better: a year shows the dear months, and two show what has changed.")
        }
        .lookRows()
    }

    private func deals(_ paid: [DueItem]) -> some View {
        Section {
            ForEach(paid) { item in
                NavigationLink { DealLookView(item: item) } label: {
                    Marked(PlaceFace(item)) { Text(item.title) }
                }
            }
        } header: {
            SectionHeader("Look for a better deal")
        } footer: {
            FooterText("Your AI searches the web for the kind of thing it is. You see the words before they go, and what you pay is never in them.")
        }
        .lookRows()
    }

    private func monthByMonth(_ kept: MoneyMonths, today: StatementDay) -> some View {
        let pages = Savings.bars(kept, today: today)
        let most = max(pages.map(\.spent).max() ?? 0, 1)
        return Section {
            if let average = Savings.average(kept, today: today) { Text(average) }
            ForEach(pages.reversed(), id: \.month) { page in
                NavigationLink { MoneyMonthsView(month: page.month) } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        ValueRow(page.month.label + (page.isSoFar ? ", so far" : ""), value: MoneyText.pounds(max(page.spent, 0)))
                        ProgressView(value: Double(max(page.spent, 0)), total: Double(most))
                            .accessibilityHidden(true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        } header: {
            SectionHeader("Spent each month")
        } footer: {
            FooterText("Money moved between your own accounts isn't counted.")
        }
        .lookRows()
    }

    private func set(_ use: SubscriptionUse?, of item: DueItem) {
        do {
            try model.setUse(use, of: item)
            problem = nil
        } catch {
            problem = error.localizedDescription
        }
    }
}

/// Under a statement: each payment that comes round and isn't in Bills, for the person to say what it is.
struct RegularPaymentsSection: View {
    @Environment(AppModel.self) private var model
    let found: [RegularPayment]
    let name: (RegularPayment) -> Void
    @State private var problem: String?

    var body: some View {
        if !found.isEmpty {
            Section {
                ForEach(found) { regular in
                    Marked(PlaceFace(payee: regular.payee)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(regular.payee)
                            Text(regular.text).foregroundStyle(Brand.inkMuted)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    if model.canWriteReminders {
                        Button("Say what it is", systemImage: "square.and.pencil") { name(regular) }
                            .accessibilityLabel("Say what \(regular.payee), \(regular.price.text), is")
                    }
                    Button("It isn't regular", systemImage: "xmark.circle") { settle(regular) }
                        .accessibilityLabel("\(regular.payee), \(regular.price.text), isn't regular")
                }
                AllowWritingRows(id: .reminders)
                if let problem { NoticeRow(problem, kind: .problem) }
            } header: {
                SectionHeader("What are these?")
            } footer: {
                FooterText("They come round, and aren't in Bills. Say what one is and it goes there under its real name, and Inglenook knows it on the next statement.")
            }
            .lookRows()
        }
    }

    private func settle(_ regular: RegularPayment) {
        do {
            try model.changeMoneyMonths { $0.settle(regular) }
            problem = nil
        } catch {
            problem = error.localizedDescription
        }
    }
}
