import SwiftUI
import InglenookCore

// Web search's rows in Ask and its screen in Settings, Connections (Michael's decisions of 25 and
// 26 Dec 2026). A result shows the shop or site, a price only if the page gave one, the link and
// when it was seen. A link is the user's own tap (rule 1). Nothing here can make a change: a result
// has no Confirm, and Inglenook never buys.

/// Under a turn web search answered: its results, or Yes and Skip while it waits.
struct WebTurnRows: View {
    @Environment(AppModel.self) private var model
    let exchange: AppModel.Exchange
    let turn: WebTurn
    var disabled = false

    var body: some View {
        switch turn.stage {
        case .found(let results):
            if let answer = turn.answer { WebAnswerRow(answer: answer) }
            let links = WebSearch.links(results, answer: turn.answer)
            // "No price shown" only where another result has one.
            ForEach(links) { WebResultRow(result: $0, showsNoPrice: links.contains { $0.price != nil }) }
            if let sent = turn.sent {
                // Exactly what went, so nobody has to ask.
                Text("Searched for \u{201C}\(sent.text)\u{201D}" + (ShieldDetail.sentence(sent.removed).map { ". Names and contact details removed: \($0)." } ?? "."))
                    .font(.footnote)
                    .foregroundStyle(Brand.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .shallI:
            buttons(yes: "Search the web", no: "Don't search")
        case .blocked:
            buttons(yes: "Search anyway", no: "Skip it")
        case .otherBrain(let kind):
            buttons(yes: "Search with \(WebSearch.searcher(kind) ?? kind.name)", no: "Don't search")
        case .settled:
            EmptyView()
        }
    }

    @ViewBuilder private func buttons(yes: String, no: String) -> some View {
        Button(yes) { Task { await model.answerWebTurn(exchange.id, .yes) } }
            .disabled(disabled)
        Button(no) { Task { await model.answerWebTurn(exchange.id, .no) } }
            .disabled(disabled)
    }
}

/// The page the short answer came from and when it was seen. The answer's words are in the bubble
/// above, so they aren't said twice (Michael, 27 Dec 2026).
struct WebAnswerRow: View {
    let answer: WebAnswer

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("From \(answer.site), seen \(answer.seenAt.formatted(date: .abbreviated, time: .shortened))")
                .font(.footnote)
                .foregroundStyle(Brand.inkMuted)
            if let url = URL(string: answer.url), url.scheme?.lowercased() == "https" {
                Link(destination: url) {
                    Label("Open \(answer.site)", systemImage: "safari")
                }
                .accessibilityHint("Opens the page in your browser")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// One thing found. The shop and the price are plain code's reading of the reply, and the words
/// about it are a web page's, so they are shown and never acted on.
struct WebResultRow: View {
    let result: WebResult
    var showsNoPrice = true

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(result.shop)
                .font(.headline)
            Text(result.what)
            if result.price != nil || showsNoPrice {
                Text(result.price ?? "No price shown")
                    .foregroundStyle(result.price == nil ? Brand.inkMuted : Color.primary)
            }
            Text("Seen \(result.seenAt.formatted(date: .abbreviated, time: .shortened))" + (result.pageAge.map { ", page updated \($0)" } ?? ""))
                .font(.footnote)
                .foregroundStyle(Brand.inkMuted)
            if let url = URL(string: result.url), ["https", "http"].contains(url.scheme?.lowercased() ?? "") {
                Link(destination: url) {
                    Label("Open \(url.host ?? result.shop)", systemImage: "safari")
                }
                .accessibilityHint("Opens the page in your browser")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Settings, Connections, Web search. Switching on is a button under what is sent, naming the
/// company, never the plain Off and Read picker: that would skip the screen.
struct WebSearchSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var perQuestion = 3
    @State private var perDay = 20
    @State private var areaShown: String?
    @State private var areaProblem: String?
    @State private var findingArea = false

    private var ask: BrainKind { model.brain(for: .ask).kind }

    var body: some View {
        let settings = model.vault.webSearch
        let on = model.vault.webSearchOn
        let forAsk = on && settings.kind == ask
        Form {
            if forAsk {
                Section {
                    Label("On, with \(WebSearch.searcher(settings.kind) ?? settings.kind.name)", systemImage: "checkmark.circle")
                    Button("Switch off web search", role: .destructive) { model.switchOffWebSearch() }
                } footer: {
                    FooterText("Searches go to \(WebSearch.provider(settings.kind) ?? settings.kind.name), charged to your own key. Switching off sends nothing more; the Sent log keeps what went for 30 days.")
                }
                .lookRows()
                nearbySection(settings)
                capsSection(settings, kind: settings.kind, saved: true)
            } else if !WebSearch.supports(ask) {
                Section {
                    Text("\(ask.noun.prefix(1).uppercased() + ask.noun.dropFirst()) can't search the web. Claude, ChatGPT and Gemini on your own key can. Choose one for Questions, then come back here.")
                        .fixedSize(horizontal: false, vertical: true)
                    NavigationLink("Choose a brain") { BrainSettingsView() }
                    if on { Button("Switch off web search", role: .destructive) { model.switchOffWebSearch() } }
                }
                .lookRows()
            } else {
                if let again = WebSearch.askAgainReason(settings, ask: ask) {
                    Section {
                        Text(again).fixedSize(horizontal: false, vertical: true)
                    }
                    .lookRows()
                }
                Section {
                    ForEach(WebSearch.switchOnFacts(ask), id: \.self) { fact in
                        Text(fact).fixedSize(horizontal: false, vertical: true)
                    }
                } header: {
                    SectionHeader("What is sent, and to whom")
                }
                .lookRows()
                capsSection(settings, kind: ask, saved: false)
                Section {
                    Button(WebSearch.switchOnTitle(ask)) {
                        model.agreeToWebSearch(perQuestion: perQuestion, perDay: perDay)
                    }
                    .disabled(model.vault.brainKey(for: ask) == nil)
                    if on { Button("Switch off web search", role: .destructive) { model.switchOffWebSearch() } }
                } footer: {
                    FooterText(model.vault.brainKey(for: ask) == nil
                               ? "Add your \(WebSearch.searcher(ask) ?? ask.name) key in Settings, Brain first."
                               : "Off until you tap this. You can switch it off here at any time.")
                }
                .lookRows()
            }
        }
        .navigationTitle("Web search")
        .onAppear {
            perQuestion = settings.perQuestion
            perDay = settings.perDay
        }
        .lookPage()
    }

    /// What "near me" may say. Nothing until chosen, and it can show the exact words first.
    private func nearbySection(_ settings: WebSearchSettings) -> some View {
        Section {
            Picker("Searches near me may say", selection: Binding(get: { settings.nearby }, set: { level in
                model.setNearby(level)
                forgetArea()
            })) {
                ForEach(SearchAreaLevel.allCases) { Text($0.label).tag($0) }
            }
            .tint(Brand.inkMuted)
            if settings.nearby != .nothing {
                Picker("Worked out from", selection: Binding(get: { settings.nearbyFrom }, set: { source in
                    model.setNearby(from: source)
                    forgetArea()
                })) {
                    ForEach(SearchAreaSource.allCases) { Text($0.label).tag($0) }
                }
                .tint(Brand.inkMuted)
                Button(findingArea ? "Looking" : "Show me what it would say") { Task { await showArea() } }
                    .disabled(findingArea)
                if let areaShown { NoticeRow("\u{201C}Soft play near me\u{201D} would go as \u{201C}soft play near \(areaShown)\u{201D}.") }
                if let areaProblem { NoticeRow(areaProblem, kind: .warning) }
            }
        } header: {
            SectionHeader("Near me")
        } footer: {
            FooterText("Never your address, your full postcode or your exact location. Apple Maps works out the town from a point rounded to about a kilometre, and the search gets only the words you choose here. A search about a health need says your town at most.")
        }
        .lookRows()
    }

    private func forgetArea() {
        areaShown = nil
        areaProblem = nil
    }

    private func showArea() async {
        findingArea = true
        forgetArea()
        defer { findingArea = false }
        do {
            areaShown = try await model.searchArea().words(model.vault.webSearch.nearby)
            if areaShown == nil { areaProblem = "Apple Maps gave no town for there, so a search would say nothing." }
        } catch {
            areaProblem = error.localizedDescription
        }
    }

    @ViewBuilder private func capsSection(_ settings: WebSearchSettings, kind: BrainKind, saved: Bool) -> some View {
        Section {
            Picker("Searches a question", selection: Binding(
                get: { saved ? settings.perQuestion : perQuestion },
                set: { value in
                    perQuestion = value
                    if saved { model.setWebSearchCaps(perQuestion: value) }
                })) {
                ForEach(WebSearchSettings.perQuestionChoices, id: \.self) { Text("\($0)").tag($0) }
            }
            .tint(Brand.inkMuted)
            Picker("Searches a day", selection: Binding(
                get: { saved ? settings.perDay : perDay },
                set: { value in
                    perDay = value
                    if saved { model.setWebSearchCaps(perDay: value) }
                })) {
                ForEach(WebSearchSettings.perDayChoices, id: \.self) { Text("\($0)").tag($0) }
            }
            .tint(Brand.inkMuted)
            if saved {
                Text("\(settings.left(on: Date())) left today")
            }
        } header: {
            SectionHeader("Limits")
        } footer: {
            let shown = WebSearchSettings(kind: kind, perQuestion: saved ? settings.perQuestion : perQuestion,
                                          perDay: saved ? settings.perDay : perDay)
            FooterText(shown.capsText)
        }
        .lookRows()
    }
}
