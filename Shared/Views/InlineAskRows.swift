import InglenookCore
import SwiftUI

/// What an `InlineAsk` is doing and what came back, as rows of the section that asked: a spinner with
/// Stop, then the drafts with Confirm and Skip, or why it failed with a way to try again.
struct InlineAskRows: View {
    @Environment(AppModel.self) private var model
    let ask: InlineAsk
    /// The collection a draft goes into, when it was asked for on that collection's page.
    var into: String?

    var body: some View {
        switch ask.phase {
        case .idle:
            EmptyView()
        case .working:
            HStack {
                ThinkingRow()
                Spacer(minLength: 8)
                Button("Stop") { ask.stop() }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("inline-ask-stop")
            }
        case .answered(let result):
            answered(result)
        case .failed(let reason, let others):
            NoticeRow(reason, kind: .warning)
            Button("Try again", systemImage: "arrow.clockwise") { ask.again(model: model) }
            // Never switched without asking: each other brain set up, one tap each.
            ForEach(others, id: \.self) { brain in
                Button("Ask \(brain.kind.noun) instead") { ask.again(using: brain, model: model) }
            }
        }
    }

    @ViewBuilder private func answered(_ result: AppModel.AskResult) -> some View {
        let waiting = ask.waiting(in: model)
        if !result.reply.isEmpty || result.proposed.isEmpty {
            Text(result.reply.isEmpty ? "Nothing came back. Try saying it another way." : result.reply)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        ForEach(Array(result.done.enumerated()), id: \.offset) { NoticeRow($0.element, kind: .done) }
        ForEach(result.doneForYou) { DoneForYouRow(item: $0) }
        ForEach(Array(result.refused.enumerated()), id: \.offset) { refusal in
            RefusedChangeRow(reason: refusal.element, source: result.refusedSources[refusal.offset])
        }
        ForEach(result.proposed, id: \.self) { id in
            if let item = model.pending.first(where: { $0.id == id }) {
                if item.action.tool == CollectionBuild.tool {
                    CollectionDraftRow(item: into.map { item.naming($0) } ?? item) { message, _ in ask.outcomes[id] = message }
                } else {
                    PendingRow(item: item) { message, _ in ask.outcomes[id] = message }
                }
            } else if let outcome = ask.outcomes[id] {
                NoticeRow(outcome, kind: .done)
            }
        }
        // Every one is on screen above, and each only adds. Checked again one by one (rule 4).
        if AddTogether.allows(waiting.map(\.action)) {
            Button(AddTogether.title(waiting.count), systemImage: "checkmark.circle") {
                Task {
                    for item in waiting { ask.outcomes[item.id] = await model.confirm(item).message }
                }
            }
            .accessibilityIdentifier("inline-ask-add-all")
        }
        if let brain = ask.brain {
            BoundaryBadge(leavesTo: result.sentTo, by: "\(brain.kind.noun)".capitalisedFirst)
        }
        if waiting.isEmpty {
            Button("Done") { ask.clear() }
                .accessibilityIdentifier("inline-ask-done")
        }
    }
}

extension View {
    /// The consent sheet for an `InlineAsk`, and forgetting it all as Inglenook locks. Put on one row
    /// that is always there, not on a section: a modifier on a section goes on every row in it.
    func hosts(_ ask: InlineAsk, model: AppModel) -> some View {
        cloudConsentSheet(for: .inPlace, model: model, when: ask.isWorking)
            .onChange(of: model.state == .unlocked) { _, open in if !open { ask.clear() } }
    }
}

/// The same over a screen with no section to answer in, such as a to-do's menu: a sheet that asks as
/// it opens, and shows the drafts to confirm.
struct InlineAskSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let title: String
    /// The user's own words, or the thing it is about. Never the prompt written around them.
    let about: String
    let prompt: String
    let feature: BrainFeature
    @State private var ask = InlineAsk()

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(about)
                        .font(.headline)
                        .hosts(ask, model: model)
                    InlineAskRows(ask: ask)
                } footer: {
                    FooterText("Nothing is added until you confirm it.")
                }
                .lookRows()
            }
            .lookPage()
            .navigationTitle(title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { CloseToolbarItem() }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 420)
        #endif
        .task { if case .idle = ask.phase { ask.start(prompt, for: feature, model: model) } }
    }
}

/// A collection a brain drafted, where a long list can be read and unticked before it is added. The
/// brain wrote what is still needed from memory, so that is what is worth checking.
struct CollectionDraftRow: View {
    @Environment(AppModel.self) private var model
    let item: AppModel.PendingAction
    let onResult: (String, Bool) -> Void
    @State private var leftOut: Set<String> = []
    @State private var checking = false

    private var build: CollectionBuild? {
        try? CollectionBuild(from: item.action.arguments, profiles: model.vault.profiles)
    }

    var body: some View {
        if let build {
            let adds = build.all.filter { !leftOut.contains($0) }.count
            let fixes = build.fixes.filter { !leftOut.contains($0.words) }.count
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(build.name).font(.headline)
                    if !build.fixes.isEmpty { Text("Names to correct \(build.fixes.count)") }
                    if !build.has.isEmpty { Text("Has \(build.has.count)") }
                    if !build.wants.isEmpty { Text("Wants \(build.wants.count)") }
                    if !build.needs.isEmpty {
                        Text("Still needs \(build.needs.count)")
                        Text("The AI wrote that list from memory, so check it.").font(.footnote).foregroundStyle(Brand.inkMuted)
                    }
                }
                .accessibilityElement(children: .combine)
                Button("See the list", systemImage: "list.bullet") { checking = true }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("collection-draft-list")
                if adds + fixes > 0 {
                    ConfirmSkipButtons(confirmTitle: Self.title(adds: adds, fixes: fixes), onConfirm: confirm, onSkip: { model.skip(item) })
                } else {
                    Button("Skip") { model.skip(item) }.buttonStyle(.bordered)
                }
            }
            .padding(.vertical, 6)
            .sheet(isPresented: $checking) { list(build).talksInFront() }
        } else {
            PendingRow(item: item, onResult: onResult)
        }
    }

    private func list(_ build: CollectionBuild) -> some View {
        NavigationStack {
            List {
                group("Names to correct", build.fixes.map(\.words))
                group("Has", build.has)
                group("Wants", build.wants)
                group("Still needs", build.needs)
            }
            .lookPage()
            .navigationTitle(build.name)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { checking = false } } }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 480)
        #endif
    }

    @ViewBuilder private func group(_ title: String, _ names: [String]) -> some View {
        if !names.isEmpty {
            Section {
                ForEach(names, id: \.self) { name in
                    Toggle(name, isOn: Binding(get: { !leftOut.contains(name) }, set: { keep in
                        if keep { leftOut.remove(name) } else { leftOut.insert(name) }
                    }))
                }
            } header: {
                SectionHeader(title)
            } footer: {
                FooterText("Switch off any you don't want.")
            }
            .lookRows()
        }
    }

    private static func title(adds: Int, fixes: Int) -> LocalizedStringKey {
        if fixes == 0 { return "Add \(adds)" }
        return adds == 0 ? "Correct \(fixes)" : "Correct \(fixes) and add \(adds)"
    }

    private func confirm() {
        var kept = item
        if let build, !leftOut.isEmpty { kept = item.with(arguments: build.arguments(leavingOut: leftOut, from: item.action.arguments)) }
        Task {
            let result = await model.confirm(kept)
            onResult(result.message, result.refused)
        }
    }
}

extension AppModel.PendingAction {
    /// The same draft for the collection it was asked for on, rather than a new one with a name like it.
    func naming(_ collection: String) -> Self {
        with(arguments: action.arguments.merging(["name": collection]) { $1 })
    }

    /// The same change with some of what it adds taken off by the user.
    func with(arguments: [String: String]) -> Self {
        var action = action
        action.arguments = arguments
        return Self(id: id, action: action, summary: summary, from: from, proposer: proposer, by: by)
    }
}

extension String {
    var capitalisedFirst: String { prefix(1).uppercased() + dropFirst() }
}
