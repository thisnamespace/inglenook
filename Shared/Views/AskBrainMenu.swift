import InglenookCore
import SwiftUI

/// Which brain answers in Ask, and which of its models, chosen where you ask (Michael, 26 Dec 2026).
/// The same choice as Settings, Brain, Questions, so there is one answer to "who is this going to?". It
/// also says whether that brain may look things up on the web, with the way to switch it on.
struct AskBrainMenu: View {
    @Environment(AppModel.self) private var model
    /// Words beside the arrow, or only the symbol where there is no room for them.
    var symbolOnly = false
    /// The name in a word or two, in Ask's box, where it shares a row with the buttons.
    var short = false
    @State private var switching: BrainChoice?
    @State private var opened: Screen?

    private enum Screen: String, Identifiable {
        case brains, web
        var id: String { rawValue }
    }

    private var current: BrainChoice {
        let settings = model.brain(for: .ask)
        return BrainChoice(kind: settings.kind, model: settings.model)
    }

    var body: some View {
        let vault = model.vault
        let current = current
        let kinds = BrainRouting.configured(in: vault).filter { model.canRun($0) || $0 == current.kind }
        let name = BrainRouting.label(current, in: vault)
        Menu {
            Group {
                Text("Who answers")
                ForEach(kinds, id: \.self) { kind in
                    let models = BrainRouting.models(for: kind, in: vault)
                    if models.count > 1 {
                        Menu {
                            picker(models.map { BrainChoice(kind: kind, model: $0) }, title: kind.name) { $0.model }
                        } label: {
                            Label(kind.name, systemImage: kind == current.kind ? "checkmark" : Self.symbol(kind))
                        }
                    } else {
                        picker([BrainChoice(kind: kind)], title: kind.name) { _ in kind.name }
                    }
                }
                Button("Add or change a brain", systemImage: "gearshape") { opened = .brains }
            }
            Divider()
            Group {
                Text("Looking things up")
                Button { opened = .web } label: {
                    Label(webWords, systemImage: "globe")
                }
            }
        } label: {
            if symbolOnly {
                Label("Who answers: \(name)", systemImage: Self.symbol(current.kind))
            } else {
                HStack(spacing: 4) {
                    Image(systemName: Self.symbol(current.kind))
                    Text(short ? BrainRouting.shortLabel(current, in: vault) : name).lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down").font(.caption2)
                }
                .font(.footnote.weight(.medium))
                .foregroundStyle(Color.primary)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                // Solid, not glass: small words on glass fail the contrast audit.
                .background(Brand.tileWash, in: .capsule)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
        }
        .accessibilityLabel("Who answers")
        .accessibilityValue(name)
        .accessibilityHint("Chooses the AI and its model for your questions")
        .accessibilityIdentifier("ask-brain")
        .confirmationDialog("Start a new conversation?", isPresented: Binding(get: { switching != nil }, set: { if !$0 { switching = nil } }),
                            titleVisibility: .visible, presenting: switching) { choice in
            Button("Start with \(BrainRouting.label(choice, in: model.vault))") { model.setBrain(choice, for: .ask) }
        } message: { _ in
            Text("Nothing said in this one goes to the other AI.")
        }
        .sheet(item: $opened) { screen in
            NavigationStack {
                Group {
                    switch screen {
                    case .brains: BrainSettingsView()
                    case .web: WebSearchSettingsView()
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { opened = nil } }
                }
            }
            #if os(macOS)
            .frame(minWidth: 460, minHeight: 520)
            #endif
            .talksInFront()
        }
    }

    /// "Web search is on", or why it isn't.
    private var webWords: String {
        let kind = current.kind
        if model.vault.webSearchOn, model.webSearchProblem == nil { return "Web search: on, with \(WebSearch.searcher(kind) ?? kind.name)" }
        return WebSearch.supports(kind) ? "Web search: off. Switch it on" : "Web search: needs Claude, ChatGPT or Gemini"
    }

    private func picker(_ choices: [BrainChoice], title: String, words: @escaping (BrainChoice) -> String) -> some View {
        Picker(title, selection: Binding(get: { current }, set: choose)) {
            ForEach(choices, id: \.self) { Text(words($0)).tag($0) }
        }
        .pickerStyle(.inline)
        .labelsHidden()
    }

    private func choose(_ choice: BrainChoice) {
        guard choice != current else { return }
        // A brain never sees what was said to another, so a change starts a new conversation.
        if model.exchanges.isEmpty { model.setBrain(choice, for: .ask) } else { switching = choice }
    }

    private static func symbol(_ kind: BrainKind) -> String {
        switch kind {
        case .onDevice: "iphone"
        case .privateCloud: "lock.icloud"
        case .claude, .openAI, .gemini: "cloud"
        case .ollama: "house"
        }
    }
}
