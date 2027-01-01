import InglenookCore
import SwiftUI

/// Where you could save (Michael, 29 Dec 2026): what goes out each month, what the subscriptions come to and
/// which aren't used, and what is worth a look. Sums in plain code (`Savings`) from Bills and the monthly
/// totals: no brain sees any of it, and it says what is so, never what to do.
struct MoneySavingsView: View {
    @Environment(AppModel.self) private var model
    @State private var sheet: MoneySheet?
    @State private var problem: String?
    @State private var reading = false
    @State private var adding: BillForm.Subject?
    @State private var door: MoneyDoor?

    var body: some View {
        let today = StatementDay(Date(), calendar: .current)
        List {
            if model.moneyLockIsOn { MoneyLockedSection(sheet: $sheet) }
            if let kept = model.moneyMonths {
                let items = model.spendingBills
                let ideas = Savings.fromBills(items) + Savings.fromMonths(kept, today: today)
                let subscriptions = items.filter { $0.kind == .subscription }
                if ideas.isEmpty, subscriptions.isEmpty, kept.months.isEmpty {
                    Section {
                        EmptyState(title: "Nothing to go on yet", systemImage: "magnifyingglass",
                                   message: "Read a bank or card statement. Inglenook asks what the regular payments are, and adds up the rest a month at a time.")
                        starting
                    }
                    .lookRows()
                }
                if !ideas.isEmpty { worthALook(ideas) }
                if !subscriptions.isEmpty { using(subscriptions, total: SubscriptionReview.total(items)) }
                let paid = items.filter { [.bill, .subscription, .insurance].contains($0.kind) && $0.extras.use != .unused && DealSearch.hasDeals($0) }
                if !paid.isEmpty { deals(paid) }
                let habits = MoneyHabits.lines(kept, today: today)
                if !habits.isEmpty { usual(habits) }
                if !kept.months.isEmpty { monthByMonth(kept, today: today) }
                // Some bills, and no statement yet: this is what more to look at would come from.
                if kept.months.isEmpty, !ideas.isEmpty || !subscriptions.isEmpty {
                    Section { starting } footer: {
                        FooterText("Keep a statement's totals and this also shows fees, and each month side by side.")
                    }
                    .lookRows()
                }
            }
        }
        .pushedTitle("Where you could save")
        .moneySheet($sheet)
        .navigationDestination(item: $door) { $0.destination }
        .sheet(isPresented: $reading) { StatementView(bills: model.spendingBills).talksInFront() }
        .sheet(item: $adding) { BillForm(subject: $0).talksInFront() }
        .lookPage()
    }

    /// The two ways to put something in.
    @ViewBuilder private var starting: some View {
        ReadStatementRows { reading = true }
        if model.canWriteReminders {
            Button("Add a bill or subscription", systemImage: "plus") { adding = BillForm.Subject() }
                .accessibilityIdentifier("savings-add")
        }
    }

    private func worthALook(_ ideas: [SavingIdea]) -> some View {
        Section {
            if let headline = Savings.headline(ideas) { Text(headline).font(.headline) }
            ForEach(ideas) { NoticeRow($0.text) }
        } header: {
            SectionHeader("Worth a look")
        } footer: {
            FooterText("From what you've put in. Inglenook gives no advice and can't cancel anything.")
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
            FooterText("It is added up above until you delete it from Bills.")
        }
        .lookRows()
    }

    private func usual(_ habits: [String]) -> some View {
        Section {
            ForEach(habits, id: \.self) { Text($0) }
        } header: {
            SectionHeader("What's usual for you")
        } footer: {
            FooterText("From the monthly totals you've kept. A year shows the dear months.")
        }
        .lookRows()
    }

    private func deals(_ paid: [DueItem]) -> some View {
        Section {
            ForEach(paid) { item in
                MoneyDoorRow { door = .deal(item) } label: {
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
                MoneyDoorRow { door = .month(page.month) } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        ValueRow(page.month.label + (page.isSoFar ? ", so far" : ""), value: MoneyText.net(page.spent))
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
                            Text(model.moneyWords(regular.place))
                            Text(model.moneyWords(regular.text)).foregroundStyle(Brand.inkMuted)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    // A row that is an element of its own isn't reached by the cover over its screen (`MoneyCovered`), so
                    // once money locks it goes by itself, and so do the buttons that name its amount.
                    .accessibilityHidden(model.moneyIsLocked)
                    if model.canWriteReminders {
                        Button("Say what it is", systemImage: "square.and.pencil") { name(regular) }
                            .accessibilityLabel(model.moneyIsLocked ? "Say what it is" : "Say what \(regular.place), \(regular.price.text), is")
                            .accessibilityHidden(model.moneyIsLocked)
                    }
                    Button("It isn't regular", systemImage: "xmark.circle") { settle(regular) }
                        .accessibilityLabel(model.moneyIsLocked ? "It isn't regular" : "\(regular.place), \(regular.price.text), isn't regular")
                        .accessibilityHidden(model.moneyIsLocked)
                }
                AllowWritingRows(id: .reminders)
                if let problem { NoticeRow(problem, kind: .problem) }
            } header: {
                SectionHeader("What are these?")
            } footer: {
                FooterText("They come round, and aren't in Bills. Say what one is and it goes there.")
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
