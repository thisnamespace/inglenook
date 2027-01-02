import InglenookCore
import SwiftUI

// What was sent, one tap from the badge on an answer (Michael, 30 Dec 2026). The badge is still there on
// every answer, naming the brain and where the question went; the rest used to be small print under each.

/// The badge under an answer, which opens what was sent.
struct AnswerBadge: View {
    let exchange: AppModel.Exchange
    let result: AppModel.AskResult
    /// The sheet hangs from the whole thread (`showsWhatWasSent`). On the badge it went as soon as its row did.
    let open: () -> Void

    /// The brain, unless plain code here or Apple Weather answered: then there is none to name.
    private var by: String? {
        AskAttribution.hasNoBrain(exchange) ? nil : AskAttribution.written(exchange)
    }

    /// "Claude Sonnet 5.6": all that the badge shows of a brain's answer. Where it went is a tap away.
    private var short: String? {
        guard !AskAttribution.hasNoBrain(exchange), let brain = exchange.brain else { return nil }
        let name = WebSearch.searcher(brain.kind) ?? brain.kind.name
        return [name, SizeWords.badge(result.usage?.model ?? brain.model, brain.kind)].compactMap { $0 }.joined(separator: " ")
    }

    var body: some View {
        Button(action: open) {
            HStack(spacing: 6) {
                BoundaryBadge(leavesTo: result.sentTo, by: by, showing: short)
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
    }
}

/// What was sent for one answer, over the thread. It goes with its turn, such as when a private chat ends.
private struct ShowsWhatWasSent: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var turn: AppModel.Exchange.ID?

    private var exchange: Binding<AppModel.Exchange?> {
        Binding(get: { model.exchanges.first { $0.id == turn } }, set: { if $0 == nil { turn = nil } })
    }

    func body(content: Content) -> some View {
        content.sheet(item: exchange) { exchange in
            if let result = exchange.result {
                WhatWasSentSheet(sent: WhatWasSent(exchange, result, asker: model.vault.costAsker, isPrivate: model.privateChat != nil), held: result.held) { detail in
                    turn = nil
                    model.answering { await model.askAgain(exchange, sending: detail) }
                }.talksInFront()
            }
        }
    }
}

extension View {
    /// Opens what was sent for the answer whose badge was tapped.
    func showsWhatWasSent(for turn: Binding<AppModel.Exchange.ID?>) -> some View { modifier(ShowsWhatWasSent(turn: turn)) }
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
        // Claude's everyday lane only: another AI's everyday answer went somewhere else, or nowhere.
        if let turn = exchange.everyday, result.sentTo == EverydayRequest.host {
            return .everyday(searched: turn.searched, removed: result.removed, isPrivate: isPrivate, attached: exchange.attached)
        }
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
    @Environment(\.dynamicTypeSize) private var typeSize
    let sent: WhatWasSent
    /// What was taken out that an adult may send after all, one at a time.
    var held: [HeldDetail] = []
    var sendAgain: (HeldDetail) -> Void = { _ in }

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
                if !held.isEmpty {
                    Section {
                        ForEach(held) { detail in
                            Button("Ask again with \u{201C}\(detail.text)\u{201D}") { sendAgain(detail) }
                                .accessibilityHint("Sends it with this question only")
                                .accessibilityIdentifier("send-held-detail")
                        }
                    } header: {
                        SectionHeader("Taken out of your question")
                    } footer: {
                        FooterText("If the answer needs one of these, tap it. It goes with this question only, and isn't remembered. Passwords, cards and account numbers never go.")
                    }
                    .lookRows()
                }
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
        // At the largest text half the screen holds a few lines, and not the way to the Sent log.
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
        .solidSheet()
        #endif
    }
}
