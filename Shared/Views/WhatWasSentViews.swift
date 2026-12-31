import InglenookCore
import SwiftUI

// What was sent, one tap from the badge on an answer (Michael, 30 Dec 2026). The badge is still there on
// every answer, naming the brain and where the question went; the rest used to be small print under each.

/// The badge under an answer, which opens what was sent.
struct AnswerBadge: View {
    @Environment(AppModel.self) private var model
    let exchange: AppModel.Exchange
    let result: AppModel.AskResult
    @State private var showing = false

    /// The brain, unless plain code here or Apple Weather answered: then there is none to name.
    private var by: String? {
        AskAttribution.hasNoBrain(exchange) ? nil : AskAttribution.written(exchange)
    }

    var body: some View {
        Button { showing = true } label: {
            HStack(spacing: 6) {
                BoundaryBadge(leavesTo: result.sentTo, by: by)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Brand.inkMuted)
                    .accessibilityHidden(true)
            }
            // A finger's width, however small the badge is.
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows what was sent")
        .accessibilityIdentifier("what-was-sent")
        .sheet(isPresented: $showing) {
            WhatWasSentSheet(sent: WhatWasSent(exchange, result, asker: model.vault.costAsker, isPrivate: model.privateChat != nil)).talksInFront()
        }
    }
}

extension WhatWasSent {
    /// What went for one answer, from what the app saw happen, and what it cost. A child isn't told of money.
    @MainActor init(_ exchange: AppModel.Exchange, _ result: AppModel.AskResult, asker: CostAsker, isPrivate: Bool) {
        var sent = Self.sent(for: exchange, result, isPrivate: isPrivate)
        if let line = exchange.sized.flatMap(SizeWords.chose) { sent.lines.append(line) }
        if asker != .child { sent.cost = CostWords.answer(result.spent) }
        self = sent
    }

    @MainActor private static func sent(for exchange: AppModel.Exchange, _ result: AppModel.AskResult, isPrivate: Bool) -> WhatWasSent {
        if let sent = exchange.web?.sent, let kind = exchange.web?.searcher { return .webSearch(sent, with: kind, isPrivate: isPrivate) }
        if result.sentTo == ConnectorManifest.appleWeatherDestination { return .weather(named: exchange.weather?.named == true) }
        if exchange.weather != nil, result.sentTo != nil { return .placeNotFound }
        if HomeAbilitySession.shared.turns[exchange.id] != nil { return .home }
        if exchange.plainly, result.sentTo == ConnectorManifest.appleMapsDestination { return .dayOut(weather: result.sentSources?.contains(.weather) == true) }
        if result.sentTo == BBCNews.host { return .headlines }
        if exchange.plainly, let asked = result.sentSources, !Set(asked).isDisjoint(with: [.tflStatus, .nationalRail]) { return .running(asked) }
        if result.sentTo != nil, result.sawMail { return .mail }
        guard !AskAttribution.hasNoBrain(exchange), let brain = exchange.brain else { return .plainly }
        let sources = result.sentSources?.map { ConnectorManifest.manifest(for: $0).name }
        return .brain(AskFooterWords.words(.init(brain: brain.kind, outcome: .answered, sentTo: result.sentTo, hosts: brain.hosts, sources: sources)),
                      removed: result.removed)
    }
}

struct WhatWasSentSheet: View {
    let sent: WhatWasSent

    var body: some View {
        NavigationStack {
            List {
                if let words = sent.searched {
                    Section {
                        Text("\u{201C}\(words)\u{201D}")
                            .textSelection(.enabled)
                    } header: {
                        SectionHeader("Searched for")
                    }
                    .lookRows()
                }
                Section {
                    ForEach(sent.lines, id: \.self) { line in
                        Text(line).fixedSize(horizontal: false, vertical: true)
                    }
                    if sent.listedInSentLog { NavigationLink("Sent log") { LedgerView() } }
                }
                .lookRows()
                if let cost = sent.cost {
                    Section {
                        Text(cost).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("answer-cost")
                        NavigationLink(SettingsPlace.spending.title) { SpendingView() }
                    } header: {
                        SectionHeader("What it cost")
                    }
                    .lookRows()
                }
            }
            .lookPage()
            .navigationTitle("What was sent")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .wayOut(.close)
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 360)
        #else
        .presentationDetents([.medium, .large])
        #endif
    }
}
