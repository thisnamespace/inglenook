import InglenookCore
import SwiftUI

// Settings, Brain, Spending (Michael, 30 Dec 2026): what the person's own keys have used, by day and by what it
// was for, and the limits on it. All of it is `CostBook` in InglenookCore. The figures are Inglenook's own sum:
// the provider's page is the bill, and every screen with a figure says so.

extension AppModel {
    /// The brains with a key here, or with something counted.
    var spendingKinds: [BrainKind] {
        BrainKind.allCases.filter { $0.usesYourKey && (vault.ownBrainKey(for: $0) != nil || !vault.costs.counted(for: $0).isEmpty) }
    }
}

/// The way in, on the Brain screen, once there is a key to spend.
struct SpendingLinkSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if !model.spendingKinds.isEmpty {
            Section {
                NavigationLink { SpendingView() } label: {
                    ValueRow("Spending", value: value)
                }
                .accessibilityIdentifier("spending-link")
            } footer: {
                FooterText("What your own keys have used, and a limit for the month. Every question, search and photo sent to them counts.")
            }
            .lookRows()
        }
    }

    private var value: String {
        guard model.vault.costAsker != .child else { return "" }
        let brain = model.brain(for: .ask).kind
        guard let kind = model.spendingKinds.contains(brain) ? brain : model.spendingKinds.first else { return "" }
        let standing = model.vault.costs.standing(kind, now: Date(), calendar: .current)
        return standing.amount == nil ? "No limit set" : "\(CostWords.dollars(standing.spentToday.cost)) today"
    }
}

struct SpendingView: View {
    @Environment(AppModel.self) private var model
    /// The key looked at, when there are several.
    @State private var chosen: BrainKind?

    init(_ kind: BrainKind? = nil) { _chosen = State(initialValue: kind) }

    private var kind: BrainKind? {
        let kinds = model.spendingKinds
        if let chosen, kinds.contains(chosen) { return chosen }
        let ask = model.brain(for: .ask).kind
        return kinds.contains(ask) ? ask : kinds.first
    }

    var body: some View {
        List {
            if model.vault.costAsker == .child {
                // Never told of money.
                Section { Text("A grown-up looks after this part.") }.lookRows()
            } else if let kind {
                if model.spendingKinds.count > 1 {
                    Section {
                        Picker("Key", selection: Binding(get: { kind }, set: { chosen = $0 })) {
                            ForEach(model.spendingKinds, id: \.self) { Text(PriceCheck.searcher($0) ?? $0.name).tag($0) }
                        }
                        .tint(Brand.inkMuted)
                    }
                    .lookRows()
                }
                KeySpending(kind: kind)
            } else {
                Section {
                    EmptyState(title: "Nothing to spend", systemImage: "creditcard",
                               message: "Spending is for Claude, ChatGPT or Gemini on your own key. Add a key in Settings, Brain, and what it uses shows here.")
                }
                .lookRows()
            }
        }
        .lookPage()
        .navigationTitle("Spending")
    }
}

/// One key: the month, today, each day, and what it was for.
private struct KeySpending: View {
    @Environment(AppModel.self) private var model
    let kind: BrainKind

    var body: some View {
        let costs = model.vault.costs, standing = costs.standing(kind, now: Date(), calendar: .current)
        let from = standing.month.first, before = standing.month.next
        if let amount = standing.amount {
            month(standing, amount: amount)
            today(standing)
        } else {
            FirstLimitSection(kind: kind)
            if standing.spent.uses > 0 {
                Section {
                    ValueRow("This month", value: CostWords.sum(standing.spent))
                    ValueRow("Today", value: CostWords.sum(standing.spentToday))
                } header: {
                    SectionHeader("So far")
                }
                .lookRows()
            }
        }
        if let line = CostWords.cheaper(kind, book: costs, offered: model.vault.offeredModels(for: kind) + [kind.defaultModel], now: Date(), calendar: .current) {
            Section { NoticeRow(line).accessibilityIdentifier("spending-cheaper") }.lookRows()
        }
        if standing.spent.uses == 0 {
            Section {
                Text("Nothing used this month yet.").foregroundStyle(Brand.inkMuted)
            }
            .lookRows()
        } else {
            SavedByChoosingSection(kind: kind, from: from, before: before)
            features(costs.byFeature(kind, from: from, before: before))
            days(costs.byDay(kind, from: from, before: before), share: standing.share)
            models(costs.byModel(kind, from: from, before: before), today: standing.today)
        }
        earlier(costs, month: standing.month)
        about(costs)
    }

    private func month(_ standing: CostStanding, amount: Int) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Text("\(CostWords.sum(standing.spent)) of \(CostWords.dollars(amount))").font(.title2.weight(.semibold))
                CostBar(standing.spent.cost, of: amount)
                Text(standing.isMonthUsed ? "The month's \(CostWords.dollars(amount)) is used. It starts again on \(standing.month.next.words)."
                     : CostWords.forecast(standing.forecast, amount: amount))
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("spending-month")
            NavigationLink("Limits") { SpendingLimitsView(kind: kind) }.accessibilityIdentifier("spending-limits")
        } header: {
            SectionHeader(standing.month.first.words + " to " + standing.month.next.adding(-1).words)
        }
        .lookRows()
    }

    private func today(_ standing: CostStanding) -> some View {
        let carriedOn = model.vault.costs.hasCarriedOn(kind, now: Date(), calendar: .current)
        return Section {
            NavigationLink { SpendingDayView(kind: kind, day: standing.today) } label: {
                VStack(alignment: .leading, spacing: 8) {
                    Text("\(CostWords.sum(standing.spentToday)) of \(CostWords.dollars(standing.share ?? 0))")
                    CostBar(standing.spentToday.cost, of: standing.share ?? 0)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
            }
            .accessibilityIdentifier("spending-today")
        } header: {
            SectionHeader("Today's share")
        } footer: {
            let days = standing.month.left(from: standing.today)
            FooterText("What was left this morning, over the \(days == 1 ? "last day" : "\(days) days left"). A quiet day leaves a little more for the rest."
                       + (carriedOn ? " You chose to carry on past it today." : ""))
        }
        .lookRows()
    }

    private func features(_ all: [CostPart<CostFeature>]) -> some View {
        let most = all.first?.sum.cost ?? 0
        return Section {
            ForEach(all) { one in
                CostRow(name: one.of.name, sum: one.sum, most: most)
            }
        } header: {
            SectionHeader("What it was for")
        }
        .lookRows()
    }

    private func days(_ all: [CostPart<CostDay>], share: Int?) -> some View {
        let most = max(all.map(\.sum.cost).max() ?? 0, share ?? 0)
        return Section {
            ForEach(all) { one in
                NavigationLink { SpendingDayView(kind: kind, day: one.of) } label: {
                    CostRow(name: one.of.words, sum: one.sum, most: most)
                }
            }
        } header: {
            SectionHeader("By day")
        } footer: {
            FooterText("Tap a day for each use.")
        }
        .lookRows()
    }

    private func models(_ all: [CostPart<String>], today: CostDay) -> some View {
        Section {
            ForEach(all) { one in
                VStack(alignment: .leading, spacing: 2) {
                    ValueRow(one.of.isEmpty ? "Earlier days" : one.of, value: CostWords.sum(one.sum))
                    if let price = model.vault.costs.price(one.of, kind: kind, on: today) {
                        Text("\(CostWords.price(price.rates.input)) read and \(CostWords.price(price.rates.output)) written, for a million tokens\(price.isTyped ? ", as you typed" : "")")
                            .font(.footnote)
                            .foregroundStyle(Brand.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if !one.of.isEmpty, model.vault.costs.price(one.of, kind: kind, on: today).map(\.isTyped) ?? true {
                    NavigationLink("Price of \(one.of)") { ModelPriceView(kind: kind, model: one.of) }
                }
            }
        } header: {
            SectionHeader("By model")
        }
        .lookRows()
    }

    @ViewBuilder private func earlier(_ costs: CostBook, month: CostMonth) -> some View {
        let months = Self.earlier(costs, kind: kind, month: month)
        if !months.isEmpty {
            Section {
                ForEach(months) { one in
                    ValueRow("\(one.of.first.words) to \(one.of.next.adding(-1).words)", value: CostWords.sum(one.sum))
                }
            } header: {
                SectionHeader("Earlier months")
            }
            .lookRows()
        }
    }

    private static func earlier(_ costs: CostBook, kind: BrainKind, month: CostMonth) -> [CostPart<CostMonth>] {
        let startDay = costs.limits(for: kind).startDay
        var found: [CostPart<CostMonth>] = []
        var at = month
        for _ in 1..<CostBook.months {
            at = CostMonth(holding: at.first.adding(-1), startDay: startDay)
            let sum = costs.sum(kind, from: at.first, before: at.next)
            if sum.uses > 0 { found.append(CostPart(at, sum)) }
        }
        return found
    }

    private func about(_ costs: CostBook) -> some View {
        Section {
            ForEach(CostWords.devices(costs.counted(for: kind)), id: \.self) { Text($0).fixedSize(horizontal: false, vertical: true) }
            if let bill = ModelPrices.bill(kind).flatMap(URL.init(string:)) {
                Link(destination: bill) { Label("Open \(PriceCheck.provider(kind) ?? kind.name)'s own page", systemImage: "safari") }
                    .accessibilityHint("Opens the page in your browser")
            }
            HowThisWorksLink("Where these figures come from", paragraphs: [
                CostWords.whoseSum(kind),
                "Each answer says how much it read and wrote, and how many searches it ran. When one is cut off and never says, Inglenook makes a careful guess and marks it with About.",
                "What is kept is the time, what it was for, the model, the tokens and the cost. Never a word of a question. Single uses go after \(CostBook.useDays) days and daily totals after \(CostBook.months) months.",
                "Your own devices add their totals together when they are kept in step. Each counts only what it used itself."
            ])
        } header: {
            SectionHeader("About these figures")
        } footer: {
            FooterText("Inglenook's own sum, in US dollars before tax. The provider's page is the bill.")
        }
        .lookRows()
    }
}

/// Until there is an amount: what one does, and the way to set it.
private struct FirstLimitSection: View {
    @Environment(AppModel.self) private var model
    let kind: BrainKind

    var body: some View {
        let name = PriceCheck.searcher(kind) ?? kind.name
        Section {
            Text("Set what your \(name) key may cost in a month. Inglenook shares it out over the days, tells you when today's share is used, and asks before it goes past it.")
                .fixedSize(horizontal: false, vertical: true)
            ForEach(CostLimits.offered, id: \.self) { dollars in
                Button("$\(dollars) a month") { model.setMonthLimit(dollars * 1_000_000, for: kind) }
                    .accessibilityIdentifier("spending-set-\(dollars)")
            }
            NavigationLink("Another amount") { SpendingLimitsView(kind: kind) }
        } header: {
            SectionHeader("A limit for the month")
        } footer: {
            FooterText(model.vault.webSearchOn && model.vault.webSearch.kind == kind
                       ? "Until you set one, web searches stop at \(model.vault.webSearch.perDay) a day, as before."
                       : "You can change it or take it off at any time. It stops only what Inglenook sends.")
        }
        .lookRows()
    }
}

extension AppModel {
    /// The month's amount, in millionths of a dollar, or nil for none.
    func setMonthLimit(_ amount: Int?, for kind: BrainKind) {
        var limits = vault.costs.limits(for: kind)
        limits = CostLimits(month: amount, startDay: limits.startDay, question: limits.question, conversation: limits.conversation)
        setCostLimits(limits, for: kind)
    }

    /// Only the person whose key it is: never a child.
    func setCostLimits(_ limits: CostLimits, for kind: BrainKind) {
        guard vault.costAsker == .owner else { return }
        update { $0.costs.setLimits(limits, for: kind) }
    }
}

/// The limits for one key.
struct SpendingLimitsView: View {
    @Environment(AppModel.self) private var model
    let kind: BrainKind
    @State private var typed = ""
    @State private var problem: String?

    private static let questions = [50_000, 100_000, 250_000, 500_000, 1_000_000, 2_000_000]
    private static let conversations = [500_000, 1_000_000, 1_500_000, 2_500_000, 5_000_000, 10_000_000]

    var body: some View {
        let limits = model.vault.costs.limits(for: kind)
        Form {
            if model.vault.costAsker == .child {
                Section { Text("A grown-up looks after this part.") }.lookRows()
            } else {
                month(limits)
                if limits.month != nil { starts(limits) }
                Section {
                    cap("One question", limits.question, limit: limits.questionLimit, offered: Self.questions, identifier: "limit-question") { cap in
                        save { $0.question = cap }
                    }
                    cap("One conversation", limits.conversation, limit: limits.conversationLimit, offered: Self.conversations, identifier: "limit-conversation") { cap in
                        save { $0.conversation = cap }
                    }
                } header: {
                    SectionHeader("Asks first above")
                } footer: {
                    FooterText("Something that will probably cost more than a question, such as fixing a long collection, says roughly how much first. A conversation costs more as it grows, because the whole of it is sent each time.")
                }
                .lookRows()
            }
        }
        .lookPage()
        .navigationTitle("Limits")
    }

    private func month(_ limits: CostLimits) -> some View {
        Section {
            ValueRow("Each month", value: limits.month.map(CostWords.dollars) ?? "No limit")
                .accessibilityIdentifier("limit-month")
            ForEach(CostLimits.offered.filter { $0 * 1_000_000 != limits.month }, id: \.self) { dollars in
                Button("$\(dollars)") { set(dollars * 1_000_000) }
                    .accessibilityLabel("$\(dollars) a month")
            }
            TextField("Another amount, such as 75", text: $typed)
                .accessibilityLabel("Another amount, in US dollars")
                .accessibilityIdentifier("limit-typed")
                #if os(iOS)
                .keyboardType(.decimalPad)
                .numberPadDone()
                #endif
            Button("Set this amount") {
                guard let amount = CostLimits.amount(typed: typed) else {
                    problem = "Type an amount in dollars, up to \(CostWords.dollars(CostLimits.most * 1_000_000))."
                    return
                }
                set(amount)
            }
            .disabled(typed.trimmingCharacters(in: .whitespaces).isEmpty)
            if let problem { NoticeRow(problem, kind: .problem) }
            if limits.month != nil { Button("Take the limit off", role: .destructive) { set(nil) } }
        } header: {
            SectionHeader("The month's amount")
        } footer: {
            FooterText("In US dollars, as \(PriceCheck.provider(kind) ?? kind.name) bills it, before tax. At the limit Inglenook stops and asks. It never cuts off an answer that is under way.")
        }
        .lookRows()
    }

    private func starts(_ limits: CostLimits) -> some View {
        Section {
            Picker("Starts on day", selection: Binding(get: { limits.startDay }, set: { day in save { $0.startDay = day } })) {
                ForEach(1...31, id: \.self) { Text("\($0)").tag($0) }
            }
            .tint(Brand.inkMuted)
            .accessibilityIdentifier("limit-start")
        } footer: {
            FooterText("The day of the month your credits renew. In a shorter month it starts on the last day.")
        }
        .lookRows()
    }

    private func cap(_ name: String, _ cap: CostCap, limit: Int?, offered: [Int], identifier: String, set: @escaping (CostCap) -> Void) -> some View {
        var amounts = offered
        if case .amount(let own) = cap, !amounts.contains(own) { amounts = (amounts + [own]).sorted() }
        var worked = "Worked out from the month"
        if cap == .fromTheMonth, let limit { worked = "\(CostWords.dollars(limit)), from the month" }
        return Picker(name, selection: Binding(get: { cap }, set: set)) {
            Text(worked).tag(CostCap.fromTheMonth)
            ForEach(amounts, id: \.self) { Text(CostWords.dollars($0)).tag(CostCap.amount($0)) }
            Text("Never").tag(CostCap.off)
        }
        .tint(Brand.inkMuted)
        .accessibilityIdentifier(identifier)
    }

    private func set(_ amount: Int?) {
        model.setMonthLimit(amount, for: kind)
        typed = ""
        problem = nil
    }

    private func save(_ change: (inout CostLimits) -> Void) {
        var limits = model.vault.costs.limits(for: kind)
        change(&limits)
        model.setCostLimits(limits, for: kind)
    }
}

/// The price of a model Inglenook doesn't know, typed from the provider's page.
struct ModelPriceView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let kind: BrainKind
    /// The model, as its provider names it.
    let name: String
    @State private var read = ""
    @State private var wrote = ""
    @State private var problem: String?

    init(kind: BrainKind, model name: String) {
        self.kind = kind
        self.name = name
    }

    var body: some View {
        let company = PriceCheck.provider(kind) ?? kind.name
        Form {
            Section {
                Text("Inglenook doesn't know what \(name) costs, so it can't count it. \(company)'s page has two prices for a million tokens: input is what it reads, and output is what it writes.")
                    .fixedSize(horizontal: false, vertical: true)
                if let page = ModelPrices.page(kind).flatMap(URL.init(string:)) {
                    Link(destination: page) { Label("Open \(company)'s prices", systemImage: "safari") }
                        .accessibilityHint("Opens the page in your browser")
                }
            }
            .lookRows()
            Section {
                field("Input, such as 2.50", label: "Input, in dollars for a million tokens", text: $read, identifier: "price-input")
                field("Output, such as 10", label: "Output, in dollars for a million tokens", text: $wrote, identifier: "price-output")
                Button("Save the price", action: save)
                    .disabled(read.isEmpty || wrote.isEmpty)
                if let problem { NoticeRow(problem, kind: .problem) }
                if model.vault.costs.typedPrice(name, kind: kind) != nil {
                    Button("Forget this price", role: .destructive) {
                        model.update { $0.costs.setPrice(nil, for: name, kind: kind) }
                        dismiss()
                    }
                }
            } header: {
                SectionHeader("Dollars for a million tokens")
            } footer: {
                FooterText("It counts from now on. What was used before stays as not known.")
            }
            .lookRows()
        }
        .numberPadDone()
        .lookPage()
        .navigationTitle(name)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .onAppear {
            guard read.isEmpty, let price = model.vault.costs.typedPrice(name, kind: kind) else { return }
            read = "\(Double(price.input) / 1_000_000)"
            wrote = "\(Double(price.output) / 1_000_000)"
        }
    }

    private func field(_ prompt: String, label: String, text: Binding<String>, identifier: String) -> some View {
        TextField(prompt, text: text)
            .accessibilityLabel(label)
            .accessibilityIdentifier(identifier)
            #if os(iOS)
            .keyboardType(.decimalPad)
            #endif
    }

    private func save() {
        guard let input = CostLimits.amount(typed: read, most: 1_000), let output = CostLimits.amount(typed: wrote, most: 1_000) else {
            problem = "Type both as dollars, such as 2.50 and 10."
            return
        }
        model.update { $0.costs.setPrice(TypedPrice(input: input, output: output), for: name, kind: kind) }
        dismiss()
    }
}

/// Each use on one day: when, what for, and what it cost.
struct SpendingDayView: View {
    @Environment(AppModel.self) private var model
    let kind: BrainKind
    let day: CostDay

    var body: some View {
        let costs = model.vault.costs, whole = costs.sum(kind, from: day, before: day.adding(1)), uses = costs.uses(of: kind, on: day)
        List {
            if model.vault.costAsker == .child {
                Section { Text("A grown-up looks after this part.") }.lookRows()
            } else if whole.uses == 0 {
                Section {
                    EmptyState(title: "Nothing used", systemImage: "creditcard", message: "Nothing was sent to this key on \(day.words).")
                }
                .lookRows()
            } else {
                Section {
                    ValueRow("The day", value: CostWords.sum(whole))
                    ForEach(costs.byFeature(kind, from: day, before: day.adding(1))) { ValueRow($0.of.name, value: CostWords.sum($0.sum)) }
                }
                .lookRows()
                if !uses.isEmpty {
                    Section {
                        ForEach(uses) { use in row(use) }
                    } header: {
                        SectionHeader("Each use on this device")
                    } footer: {
                        FooterText(uses.count < whole.uses ? "The rest of the day was used on your other devices, which send only their totals."
                                   : "No words of any question are kept with these.")
                    }
                    .lookRows()
                } else {
                    Section {
                        Text("Single uses are kept for \(CostBook.useDays) days, on the device that used them.").foregroundStyle(Brand.inkMuted)
                    }
                    .lookRows()
                }
            }
        }
        .lookPage()
        .navigationTitle(day.words)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private func row(_ use: CostUse) -> some View {
        let cost = CostWords.sum(CostSum(uses: 1, cost: use.cost ?? 0, estimates: use.isEstimate ? 1 : 0, unpriced: use.cost == nil ? 1 : 0))
        let searches = use.searches == 0 ? "" : use.searches == 1 ? ", 1 search" : ", \(use.searches) searches"
        return VStack(alignment: .leading, spacing: 2) {
            ValueRow(use.what.name, value: cost)
            Text("\(use.at.formatted(date: .omitted, time: .shortened)), \(use.model), \(use.tokensIn.formatted()) tokens read and \(use.tokensOut.formatted()) written\(searches)")
                .font(.footnote)
                .foregroundStyle(Brand.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A name, a figure and a bar against the largest of its kind.
private struct CostRow: View {
    let name: String
    let sum: CostSum
    let most: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ValueRow(name, value: CostWords.sum(sum))
            if most > 0 { CostBar(sum.cost, of: most) }
        }
        .accessibilityElement(children: .combine)
    }
}

/// How much of an amount is used. The words beside it say the same, so VoiceOver reads those.
private struct CostBar: View {
    let used: Int
    let amount: Int

    init(_ used: Int, of amount: Int) {
        self.used = used
        self.amount = amount
    }

    var body: some View {
        let isOver = used >= amount
        ProgressView(value: amount > 0 ? min(Double(used) / Double(amount), 1) : 1)
            .tint(isOver ? Brand.emberInk : Color.accentColor)
            .accessibilityHidden(true)
    }
}

/// What Inglenook knows: what has been counted, and Clear (rule 6).
struct CostsKnownSection: View {
    @Environment(AppModel.self) private var model
    @State private var confirming = false

    var body: some View {
        let costs = model.vault.costs, isChild = model.vault.costAsker == .child
        if !costs.isEmpty {
            Section {
                if !isChild {
                    ForEach(model.spendingKinds, id: \.self) { kind in
                        let standing = costs.standing(kind, now: Date(), calendar: .current)
                        NavigationLink { SpendingView(kind) } label: {
                            ValueRow("\(PriceCheck.searcher(kind) ?? kind.name) this month", value: CostWords.sum(standing.spent))
                        }
                    }
                }
                ValueRow("Single uses kept", value: "\(costs.uses.count)")
                if costs.hasCounted {
                    Button("Clear", role: .destructive) { confirming = true }
                        .accessibilityLabel("Clear what has been counted")
                        .confirmationDialog("Clear every use and total?", isPresented: $confirming, titleVisibility: .visible) {
                            Button("Clear", role: .destructive) { model.clearCosts() }
                        } message: {
                            Text("This month starts again from nothing, so the limits won't know what was used before. It can't be undone.")
                        }
                }
            } header: {
                SectionHeader("What your keys have used")
            } footer: {
                FooterText("The time, what it was for, the model, the tokens and the cost, never a word of a question. Single uses go after \(CostBook.useDays) days and daily totals after \(CostBook.months) months. Your own devices share the daily totals and the limits when they are kept in step, and Clear reaches them too. No AI sees any of it.")
            }
            .lookRows()
        }
    }
}
