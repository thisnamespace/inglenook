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
            WhatWasSentSheet(sent: WhatWasSent(exchange, result)).talksInFront()
        }
    }
}

extension WhatWasSent {
    /// What went for one answer, from what the app saw happen.
    @MainActor init(_ exchange: AppModel.Exchange, _ result: AppModel.AskResult) {
        if let sent = exchange.web?.sent, let kind = exchange.web?.searcher {
            self = .webSearch(sent, with: kind)
        } else if result.sentTo == ConnectorManifest.appleWeatherDestination {
            self = .weather(named: exchange.weather?.named == true)
        } else if exchange.weather != nil, result.sentTo != nil {
            self = .placeNotFound
        } else if result.sentTo != nil, result.sawMail {
            self = .mail
        } else if AskAttribution.hasNoBrain(exchange) {
            self = .plainly
        } else if let brain = exchange.brain {
            let sources = result.sentSources?.map { ConnectorManifest.manifest(for: $0).name }
            self = .brain(AskFooterWords.words(.init(brain: brain.kind, outcome: .answered, sentTo: result.sentTo, hosts: brain.hosts, sources: sources)),
                          removed: result.removed)
        } else {
            self = .plainly
        }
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
            }
            .lookPage()
            .navigationTitle("What was sent")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { CloseToolbarItem() }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 360)
        #else
        .presentationDetents([.medium, .large])
        #endif
    }
}
