import InglenookCore
import SwiftUI

/// Which brain answers in Ask, and which of its models, chosen where you ask (Michael, 26 Dec 2026).
/// The same choice as Settings, AI, Questions, so there is one answer to "who is this going to?". It
/// also says whether that brain may look things up on the web, with the way to switch it on.
///
/// A company's models are by name, with having one chosen first, then its small, middle and large ones, then the rest. See
/// every model asks the company what the key has, on that tap and no other (Michael, 31 Dec 2026).
struct AskBrainMenu: View {
    @Environment(AppModel.self) private var model
    /// Words beside the arrow, or only the symbol where there is no room for them.
    var symbolOnly = false
    /// The name in a word or two, in Ask's box, where it shares a row with the buttons.
    var short = false
    @State private var switching: BrainChoice?
    @State private var opened: Screen?
    /// What the company said its key has, and the one picked from it, which waits for that sheet to go.
    @State private var list = ModelListing()
    @State private var picked: BrainChoice?

    private enum Screen: Hashable, Identifiable {
        case brains, web, every(BrainKind)
        var id: Self { self }
    }

    private var current: BrainChoice {
        let settings = model.brain(for: .ask)
        return BrainChoice(kind: settings.kind, model: settings.model)
    }

    var body: some View {
        let vault = model.vault
        let current = current
        let kinds = BrainRouting.configured(in: vault).filter { model.canRun($0) || $0 == current.kind }
        let isChosen = model.choosesModel(current.kind)
        let name = isChosen ? "\(current.kind.name), the model chosen for you" : BrainRouting.label(current, in: vault)
        Menu {
            Group {
                Text("Who answers")
                ForEach(kinds, id: \.self) { kind in
                    let models = BrainRouting.models(for: kind, in: vault)
                    if models.count > 1 || kind.usesYourKey {
                        Menu {
                            picker(Self.rows(models, of: kind), title: kind.name) { $0 == Self.forMe(kind) ? $0.model : BrainRouting.row($0, in: vault) }
                            if vault.brainKey(for: kind) != nil {
                                Divider()
                                Button("See every model", systemImage: "list.bullet") {
                                    list.ask(kind, model: model)
                                    opened = .every(kind)
                                }
                            }
                        } label: {
                            Label(kind.name, systemImage: kind == current.kind ? "checkmark" : Self.symbol(kind))
                        }
                    } else {
                        picker([BrainChoice(kind: kind)], title: kind.name) { _ in kind.name }
                    }
                }
                Button("Add or change an AI", systemImage: "gearshape") { opened = .brains }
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
                    Text(short ? (isChosen ? SizeWords.name(current.kind) : BrainRouting.shortLabel(current, in: vault)) : name).lineLimit(1)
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
            Button(choice == Self.forMe(choice.kind) ? "Start with \(choice.kind.name)" : "Start with \(BrainRouting.label(choice, in: model.vault))") { apply(choice) }
        } message: { _ in
            Text("Nothing said in this one goes to the other AI.")
        }
        .sheet(item: $opened, onDismiss: choosePicked) { screen in
            NavigationStack {
                Group {
                    switch screen {
                    case .brains: BrainSettingsView()
                    case .web: WebSearchSettingsView()
                    case .every(let kind):
                        EveryModelView(kind: kind, list: list, chosen: shown) { choice in
                            picked = choice
                            opened = nil
                        }
                    }
                }
                .wayOut(.close)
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
        Picker(title, selection: Binding(get: { shown }, set: choose)) {
            ForEach(choices, id: \.self) { Text(words($0)).tag($0) }
        }
        .pickerStyle(.inline)
        .labelsHidden()
    }

    /// Once the list has gone, since the question about a new conversation can't come up over it.
    private func choosePicked() {
        guard let choice = picked else { return }
        picked = nil
        choose(choice)
    }

    private func choose(_ choice: BrainChoice) {
        guard choice != shown else { return }
        // The same company with its model chosen for you: nothing said goes anywhere new, so the conversation carries on.
        if choice == Self.forMe(current.kind) { return model.setChoosing(true, for: choice.kind) }
        // Back to the model it was, by name.
        if choice == current { return model.setChoosing(false, for: choice.kind) }
        // A brain never sees what was said to another, so a change starts a new conversation.
        if model.exchanges.isEmpty { apply(choice) } else { switching = choice }
    }

    private func apply(_ choice: BrainChoice) {
        if choice.kind.usesYourKey { model.setChoosing(choice == Self.forMe(choice.kind), for: choice.kind) }
        guard choice == Self.forMe(choice.kind) else { return model.setBrain(choice, for: .ask) }
        // The model it goes by when a size isn't to be had.
        model.setBrain(BrainChoice(kind: choice.kind, model: BrainRouting.usualModel(choice.kind, in: model.vault)), for: .ask)
    }

    /// What is ticked: the brain and model in use, or the row for having the model chosen.
    private var shown: BrainChoice { model.choosesModel(current.kind) ? Self.forMe(current.kind) : current }

    /// A company's models, with having one chosen first where there is a key to choose with.
    private static func rows(_ models: [String], of kind: BrainKind) -> [BrainChoice] {
        let named = models.map { BrainChoice(kind: kind, model: $0) }
        return kind.usesYourKey ? [forMe(kind)] + named : named
    }

    /// The row for it among a company's models, by the words it shows.
    private static func forMe(_ kind: BrainKind) -> BrainChoice { BrainChoice(kind: kind, model: "Choose for me") }

    private static func symbol(_ kind: BrainKind) -> String {
        switch kind {
        case .onDevice: "iphone"
        case .privateCloud: "lock.icloud"
        case .claude, .openAI, .gemini: "cloud"
        case .ollama: "house"
        }
    }
}
