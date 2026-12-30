import InglenookCore
import SwiftUI

// Settings, Brain, Choose the model for me (Michael, 30 Dec 2026), the row under an answer that asks a stronger one, and
// what is kept about either. What is chosen, and why, is in the core (`SizeChooser`, `ModelSizing`).

/// The way in, on the Brain screen, once there is a key. It is also the offer: it starts off.
struct ModelChoosingLinkSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let kinds = model.sizableKinds
        if !kinds.isEmpty {
            let on = kinds.filter { model.choosesModel($0) }
            Section {
                NavigationLink { ModelChoosingView() } label: {
                    ValueRow(SizeWords.title, value: on.isEmpty ? "Off" : on.map(SizeWords.name).joined(separator: ", "))
                }
                .accessibilityIdentifier("model-sizes-link")
            } footer: {
                FooterText(on.isEmpty ? SizeWords.offer : "Easy questions go to a cheaper model and hard ones to a stronger one, always of the same company.")
            }
            .lookRows()
        }
    }
}

struct ModelChoosingView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let kinds = model.sizableKinds
        Form {
            if kinds.isEmpty {
                Section {
                    EmptyState(title: "No key yet", systemImage: "key",
                               message: "This is for Claude, ChatGPT or Gemini on your own key. Add a key in Settings, Brain, and you can switch it on here.")
                }
                .lookRows()
            } else {
                ForEach(kinds, id: \.self) { SizedCompanySection(kind: $0) }
                StartsBiggerSection()
                about
            }
            #if DEBUG
            Section {
                NavigationLink("Check sizes") { SizeCheckView() }.accessibilityIdentifier("size-check-link")
            } footer: {
                FooterText("In Debug builds only. Runs invented questions through Apple's on-device AI, to see whether it is good enough to help choose.")
            }
            .lookRows()
            #endif
        }
        .pushedTitle(SizeWords.title)
        .lookPage()
    }

    private var about: some View {
        Section {
            HowThisWorksLink("How it chooses", paragraphs: [
                "Inglenook looks at the words of your question on this device: whether it asks to find, change or reword something, to compare or plan, to weigh something up or do a sum. How long the conversation is counts too.",
                "Say \u{201C}think hard\u{201D} for the largest, or start with \u{201C}quick question\u{201D} for the smallest. After an answer, \u{201C}think harder about that\u{201D} asks the next one up.",
                "The small one can say it needs a bigger one, before it writes anything. Then the next one up gets the same question, once. That is a second line in the Sent log, and both are counted in Spending.",
                "It never moves a question to another company, or from this device to one. What is sent, what is taken out first and what you agreed to stay the same.",
                "Your spending limits always come first. The largest is chosen for you only while it has had less than \(SizeLimit.largestPart)% of the day's share.",
                "It is for what you ask in the conversation. Skills, Sit with me, photos, prices, web searches and anything with a model of its own keep the model you chose."
            ])
        }
        .lookRows()
    }
}

/// One company: on or off, and its three models.
private struct SizedCompanySection: View {
    @Environment(AppModel.self) private var model
    let kind: BrainKind

    var body: some View {
        let isOn = model.choosesModel(kind), name = SizeWords.name(kind)
        Section {
            Toggle("Choose for \(name)", isOn: Binding(get: { isOn }, set: { model.setChoosing($0, for: kind) }))
                .accessibilityIdentifier("choose-\(kind.rawValue)")
            if isOn {
                ForEach(ModelSize.allCases, id: \.self) { size in row(size) }
            }
        } header: {
            SectionHeader(name)
        } footer: {
            if isOn {
                FooterText("Small for finding, changing and rewording. Middle for comparing, a few days' plans and when it isn't clear. Large for hard choices, long plans and long sums.")
            } else {
                FooterText("Off: \(name) answers with the model you chose.")
            }
        }
        .lookRows()
    }

    @ViewBuilder private func row(_ size: ModelSize) -> some View {
        let vault = model.vault
        if let named = vault.sizing.model(size, kind) {
            VStack(alignment: .leading, spacing: 2) {
                Picker(size.name, selection: Binding(get: { named }, set: { pick($0, for: size) })) {
                    ForEach(offered(named, for: size), id: \.self) { Text($0).tag($0) }
                }
                .tint(Brand.inkMuted)
                .accessibilityIdentifier("size-\(kind.rawValue)-\(size.rawValue)")
                if vault.costAsker != .child {
                    Text(price(named))
                        .font(.footnote)
                        .foregroundStyle(Brand.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if vault.sizedModel(size, kind) == nil {
                NoticeRow("This key isn't offered \(named), so the model you chose answers instead.", kind: .warning)
            }
        }
    }

    /// The one in use, the standard one and what the company listed at the last key check.
    private func offered(_ named: String, for size: ModelSize) -> [String] {
        var all = [named]
        for other in [ModelSizes.standard(size, kind)].compactMap({ $0 }) + model.vault.offeredModels(for: kind) where !all.contains(other) { all.append(other) }
        return all
    }

    private func price(_ named: String) -> String {
        guard let price = model.vault.costs.price(named, kind: kind, on: CostDay(Date(), calendar: .current)) else {
            return "Price not known. Type it in Spending."
        }
        return "\(CostWords.price(price.rates.input)) read and \(CostWords.price(price.rates.output)) written, for a million tokens"
    }

    private func pick(_ named: String, for size: ModelSize) {
        model.update { $0.sizing.setModel(named, for: size, kind) }
    }
}

/// The kinds of question that start one size up: what is on, and one to offer.
private struct StartsBiggerSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let sizing = model.vault.sizing
        let on = JobKind.allCases.filter { sizing.biggerJobs.contains($0) }
        let offer = sizing.offer(learning: model.vault.policy.learning.mode(for: .modelSizes))
        if !on.isEmpty || offer != nil {
            Section {
                ForEach(on, id: \.self) { job in
                    Toggle(job.name, isOn: Binding(get: { true }, set: { isOn in model.update { $0.sizing.start(job, bigger: isOn) } }))
                }
                if let offer {
                    Text(SizeWords.why(sizing.count(offer)))
                        .fixedSize(horizontal: false, vertical: true)
                    Button(SizeWords.startBigger(offer)) { model.update { $0.sizing.start(offer, bigger: true) } }
                        .accessibilityIdentifier("start-bigger")
                    Button("Leave it as it is") { model.update { $0.sizing.start(offer, bigger: false) } }
                }
            } header: {
                SectionHeader("Starts one size up")
            } footer: {
                FooterText("Only what you say yes to. Inglenook never raises one by itself.")
            }
            .lookRows()
        }
    }
}

// MARK: Under an answer

/// Under the last answer, where a model was chosen for it: the next one up, and what it will probably cost.
struct StrongerRows: View {
    @Environment(AppModel.self) private var model
    let exchange: AppModel.Exchange
    let disabled: Bool

    @MainActor static func hasAny(_ exchange: AppModel.Exchange, model: AppModel) -> Bool {
        model.stronger(than: exchange) != nil || model.offersBigger(exchange) != nil || asksWhetherTo(exchange, model: model)
    }

    /// Inglenook has just said what a stronger one would cost, and asked.
    @MainActor private static func asksWhetherTo(_ exchange: AppModel.Exchange, model: AppModel) -> Bool {
        guard let live = model.liveOffer else { return false }
        return live.offer.kind == .overLimit && live.after == exchange.id && exchange.id == model.exchanges.last?.id
    }

    var body: some View {
        if Self.asksWhetherTo(exchange, model: model) {
            // The same as saying it.
            Button("Yes, ask it") { Task { await model.say("Yes") } }
                .disabled(disabled)
                .accessibilityIdentifier("stronger-yes")
        }
        if let next = model.stronger(than: exchange) {
            Button { Task { await model.tryStronger(exchange) } } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(SizeWords.tryStronger)
                    if let cost = model.strongerCost(exchange, next) {
                        Text(SizeWords.costs(cost))
                            .font(.footnote)
                            .foregroundStyle(Brand.inkMuted)
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            }
            .disabled(disabled)
            .accessibilityHint("Asks the same question of \(SizeWords.badge(next.settings.model, next.settings.kind) ?? next.settings.model)")
            .accessibilityIdentifier("try-stronger")
        }
        if let job = model.offersBigger(exchange) {
            Button(SizeWords.startBigger(job)) { model.update { $0.sizing.start(job, bigger: true) } }
                .disabled(disabled)
                .accessibilityIdentifier("always-stronger")
        }
    }
}

// MARK: What it came to, and what is kept

/// On the Spending screen: what choosing saved, or cost, this month.
struct SavedByChoosingSection: View {
    @Environment(AppModel.self) private var model
    let kind: BrainKind
    let from: CostDay
    let before: CostDay

    var body: some View {
        let saving = model.vault.sizing.saved(kind, from: from, before: before)
        if let line = SizeWords.saved(saving, own: ownModel) {
            Section {
                Text(line)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("saved-by-choosing")
                NavigationLink(SizeWords.title) { ModelChoosingView() }
            } header: {
                SectionHeader("Choosing the model")
            } footer: {
                FooterText(SizeWords.savedHow)
            }
            .lookRows()
        }
    }

    /// The model the conversation would use, where it is this company's.
    private var ownModel: String {
        let ask = model.brain(for: .ask)
        return ask.kind == kind ? ask.model : BrainRouting.models(for: kind, in: model.vault).first ?? kind.defaultModel
    }
}

/// What Inglenook knows: the counts, and Clear (rule 6).
struct SizesKnownSection: View {
    @Environment(AppModel.self) private var model
    @State private var confirming = false

    var body: some View {
        let sizing = model.vault.sizing
        if sizing.hasCounted {
            Section {
                ForEach(sizing.counted, id: \.self) { job in
                    ValueRow(job.name, value: Self.words(sizing.count(job)))
                }
                ForEach(JobKind.allCases.filter { sizing.biggerJobs.contains($0) }, id: \.self) { job in
                    ValueRow(job.name, value: "Starts one size up")
                }
                Button("Clear", role: .destructive) { confirming = true }
                    .accessibilityLabel("Clear what is kept about choosing a model")
                    .confirmationDialog("Clear every count?", isPresented: $confirming, titleVisibility: .visible) {
                        Button("Clear", role: .destructive) { model.update { $0.sizing.clear() } }
                    } message: {
                        Text("What choosing saved goes too, and every kind of question starts at its usual size again.")
                    }
            } header: {
                SectionHeader("Choosing the model")
            } footer: {
                FooterText("How many questions of each kind were asked, and how often you wanted a stronger model after. Never a question, or who asked. On this device only, and no AI sees it.")
            }
            .lookRows()
        }
    }

    private static func words(_ count: SizeCount) -> String {
        count.better == 0 ? "\(count.asked) asked" : "\(count.asked) asked, \(count.better) again"
    }
}
