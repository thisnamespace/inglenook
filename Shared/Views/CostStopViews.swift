import InglenookCore
import SwiftUI

// At a spending limit (Michael, 30 Dec 2026): short and calm, what it means, and the ways on. In the
// conversation the question waits in the thread with these under it; anywhere else they come up as a sheet
// over whatever is in front (`HomeTalkSheets`). Nothing has gone either way.

/// The ways on from a stop, one row each.
private struct CostChoiceRows: View {
    @Environment(AppModel.self) private var model
    let job: CostJob
    let stop: CostStop
    let choices: [CostChoice]
    let choose: (CostChoice) -> Void

    var body: some View {
        // The month's amount was raised, or the price typed, since this was asked.
        if model.costStop(job) == nil {
            NoticeRow(CostWords.sorted, kind: .done)
            Button("Go ahead now") { choose(.once) }.accessibilityIdentifier("cost-once")
            Button(CostWords.label(.notNow, for: stop)) { choose(.notNow) }.accessibilityIdentifier("cost-notNow")
        } else {
            ForEach(choices, id: \.self) { choice in
                switch choice {
                case .raise:
                    NavigationLink(CostWords.label(choice, for: stop)) {
                        if case .familyMonth = stop { FamilyAIKeyView() } else { SpendingLimitsView(kind: job.kind) }
                    }
                    .accessibilityIdentifier("cost-raise")
                case .givePrice:
                    NavigationLink(CostWords.label(choice, for: stop)) { ModelPriceView(kind: job.kind, model: job.model) }
                        .accessibilityIdentifier("cost-givePrice")
                default:
                    Button(CostWords.label(choice, for: stop)) { choose(choice) }
                        .accessibilityIdentifier("cost-\(choice.rawValue)")
                }
            }
        }
    }
}

/// Under a question that waits in the conversation.
struct CostTurnRows: View {
    @Environment(AppModel.self) private var model
    let exchange: AppModel.Exchange
    let turn: CostTurn
    var disabled = false

    var body: some View {
        CostChoiceRows(job: turn.job, stop: turn.stop, choices: turn.choices) { choice in
            model.answering { await model.answerCost(exchange.id, choice) }
        }
        .disabled(disabled)
    }
}

/// The same for something started on another screen.
private struct CostStopSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let asking: CostAsking

    var body: some View {
        let asker = model.vault.costAsker
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(CostWords.title(asking.stop, asker: asker)).font(.headline)
                        Text(CostWords.detail(asking.stop, asker: asker))
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("cost-stop")
                }
                .lookRows()
                Section {
                    CostChoiceRows(job: asking.job, stop: asking.stop, choices: asking.choices) { model.answerCost($0) }
                } footer: {
                    FooterText("Nothing has been sent yet.")
                }
                .lookRows()
            }
            .lookPage()
            .navigationTitle(asker == .child ? "Not just now" : SettingsPlace.spending.title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .wayOut(.answer("Not now")) { model.answerCost(.notNow) }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 380)
        #else
        // At the largest text half the screen holds what it means and none of the choices.
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
        .solidSheet()
        #endif
    }
}

extension View {
    /// Shows what waits for an answer about cost. `active` is false while another screen is in front, so one
    /// request never opens two.
    func costStopSheet(model: AppModel, when active: Bool) -> some View {
        sheet(item: Binding(
            get: { active ? model.costs.asking : nil },
            // Swiping it away is Not now.
            set: { if $0 == nil { model.answerCost(.notNow) } }
        )) { asking in
            CostStopSheet(asking: asking)
                .environment(model)
        }
    }
}
