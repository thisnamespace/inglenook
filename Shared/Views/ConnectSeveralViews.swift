import InglenookCore
import SwiftUI
#if os(iOS)
import UIKit
#endif

// One list of what Inglenook may use, to tick and switch on together (Michael, 30 Dec 2026): the second page of the first
// run, and "Switch on several" in Connections. Nothing is ticked until the person ticks it,
// one at a time or a group at a time (agreed 2 Jan 2027). iOS's prompts then come one after the other,
// and one page says how it went. What is asked and in what order is `ConnectionRun`, in InglenookCore.

/// One bunch of sources, from Connections: a button for all that can be switched on together, then each by itself.
struct ConnectionGroupView: View {
    @Environment(AppModel.self) private var model
    let group: ConnectionGroup

    var body: some View {
        let sources = ConnectionsView.listed(by: model).filter { ConnectionGroup($0) == group }
        let together = (model.offeredConnections + model.offeredAIParts).filter { ConnectionGroup($0) == group }
        let waiting = model.isGrownUpsDevice ? sources.filter { model.vault.aiKeyMissing(for: $0) != nil } : []
        let keys = BrainKind.allCases.filter { kind in waiting.contains { model.vault.aiKeyMissing(for: $0) == kind } }
        let count = ConnectionRun.rows(ticked: Set(together))
        Form {
            if !together.isEmpty {
                Section {
                    NavigationLink { ConnectSeveralView(group: group) } label: {
                        Text(count == 1 ? "Switch on \(ConnectionRun.named(together).first?.title ?? group.title)" : "Switch on \(count) together")
                    }
                    .accessibilityIdentifier("group-together")
                } footer: {
                    FooterText("You see what each one is for first, and can leave any out.")
                }
                .lookRows()
            }
            if !keys.isEmpty {
                Section {
                    ForEach(keys, id: \.self) { kind in
                        NavigationLink("Add your \(WebSearch.searcher(kind) ?? kind.name) key") { BrainKeyView(kind: kind) }
                    }
                } footer: {
                    FooterText("For \(VisitWords.list(waiting.map { ConnectionRun.name(of: $0) })). With a key, the button above switches them on too.")
                }
                .lookRows()
            }
            Section {
                ForEach(sources, id: \.self) { id in
                    let manifest = ConnectorManifest.manifest(for: id), kind = ConnectionsView.group(of: manifest)
                    NavigationLink { ConnectorView(manifest: manifest) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            SettingsRow(manifest.name, value: ConnectionsView.status(for: manifest, model: model),
                                        systemImage: ConnectionsView.symbol(for: id), tint: kind.tint)
                            Text(kind.line).font(.footnote).foregroundStyle(Brand.inkMuted)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityElement(children: .combine)
                    }
                    .accessibilityIdentifier("connection-\(id.rawValue)")
                }
            } header: {
                SectionHeader("One at a time")
            } footer: {
                FooterText("Each has its own page, which says what it reads, where anything goes, and what an AI may see.")
            }
            .lookRows()
        }
        .pushedTitle(group.title)
        .lookPage()
    }
}

/// One page before any AI part is switched on with the rest: the company by name, and what each one ticked sends it. Each
/// can be taken out here, and nothing is on until the button at the foot.
struct AIPartsPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Binding var choice: ConnectionChoice
    /// The AI parts read here and left ticked, once the button is tapped.
    @Binding var agreed: Set<ConnectorID>?
    /// What it opened with, so one taken out stays to be put back.
    @State private var shown: [AIPart.Told]

    init(choice: Binding<ConnectionChoice>, agreed: Binding<Set<ConnectorID>?>, questions: BrainKind) {
        _choice = choice
        _agreed = agreed
        _shown = State(initialValue: AIPart.told(choice.wrappedValue.ticks, questions: questions))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Some of what you ticked asks an AI company. This is what each one sends, and when.")
                        .fixedSize(horizontal: false, vertical: true)
                }
                .lookRows()
                ForEach(shown) { told in
                    Section {
                        ForEach(told.sources, id: \.self) { id in
                            let isOn = choice.ticks.contains(id)
                            TickRow(title: ConnectionRun.name(of: id), line: AIPart.sends(id), isOn: isOn) {
                                if isOn { choice.ticks.remove(id) } else { choice.ticks.insert(id) }
                            }
                            .accessibilityIdentifier("ai-part-\(id.rawValue)")
                        }
                        if told.sources.contains(.webSearch) {
                            HowThisWorksLink("More about web search", paragraphs: WebSearch.switchOnFacts(told.brain))
                        }
                    } header: {
                        SectionHeader(told.title)
                    } footer: {
                        FooterText(model.familyKeyConsentLine(told.brain).map { $0 + "." }
                                   ?? "On your own key, so \(told.company) charges you for each one and knows it came from you.")
                    }
                    .lookRows()
                }
                Section { FooterText("Every send is in Settings, Privacy, Sent log. You can switch any of them off in Connections.") }
                    .listRowBackground(Color.clear)
                    .lookRows()
            }
            .switchOnBar(count: choice.count, identifier: "ai-parts-agree") {
                agreed = Set(shown.flatMap(\.sources)).intersection(choice.ticks)
                dismiss()
            }
            .lookPage()
            .navigationTitle("Before you switch on")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .wayOut(.cancel(hasChanges: false))
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 600)
        #endif
    }
}

/// "Switch on several", from Connections: every group, or one, whose own button asked for all of it.
struct ConnectSeveralView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var choice = ConnectionChoice()
    @State private var opened = false
    @State private var explaining = false
    /// Agreed to on the page that names the company. Nil until then, and after Cancel.
    @State private var agreed: Set<ConnectorID>?
    /// Nil for all of them.
    var group: ConnectionGroup?

    private var offered: [ConnectorID] {
        (model.offeredConnections + model.offeredAIParts).filter { group == nil || ConnectionGroup($0) == group }
    }

    var body: some View {
        let offered = offered
        Form {
            if let progress = model.connecting.progress {
                ConnectProgressSection(progress: progress)
            } else if let outcome = model.connecting.outcome {
                ConnectOutcomeSections(outcome: outcome)
                FoundPeopleSection()
                ConnectNeedsSection()
                Section {
                    MainButton("Done") { dismiss() }.accessibilityIdentifier("connect-done")
                }
                .listRowBackground(Color.clear)
                .lookRows()
            } else if offered.isEmpty {
                Section { Text("Everything that can be switched on together is on.") }.lookRows()
                ConnectNeedsSection()
            } else {
                ConnectTickSections(offered: offered, choice: $choice)
            }
        }
        .switchOnBar(count: choice.count, identifier: "connect-switch-on") {
            // One that asks an AI company waits for the page that names it.
            if choice.ticks.isDisjoint(with: AIPart.all) { switchOn() } else { explaining = true }
        }
        // Once the page is gone, so iOS's own sheets have somewhere to show.
        .sheet(isPresented: $explaining, onDismiss: {
            guard let parts = agreed else { return }
            agreed = nil
            switchOn(explained: parts)
        }) {
            AIPartsPage(choice: $choice, agreed: $agreed, questions: model.brain(for: .ask).kind).environment(model)
        }
        .pushedTitle(group?.title ?? "Switch on several")
        .lookPage()
        .onAppear {
            // How the last one went isn't how this one will.
            guard !opened else { return }
            opened = true
            // Asked for by its button. Each is still there to take out, and nothing is asked for until Switch on.
            if group != nil { choice.ticks = Set(offered) }
            #if DEBUG
            if ConnectingSeed.isOn { return }
            #endif
            model.connecting.outcome = nil
        }
    }

    private func switchOn(explained: Set<ConnectorID> = []) {
        let run = model.connectionRun(ticked: choice.ticks, addsToo: choice.addsToo, explained: explained)
        choice = ConnectionChoice()
        Task { await model.switchOn(run) }
    }
}

/// The button that counts what is ticked. It is in view at the foot of the list, over the bar to ask, from the first tick
/// on, and gone with the last.
private struct SwitchOnBar: ViewModifier {
    let count: Int
    let identifier: String
    let action: () -> Void

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            if count > 0 {
                MainButton(ConnectionRun.button(count), action: action)
                    .accessibilityIdentifier(identifier)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity)
                    // Solid, so no row shows through beside it.
                    .background(Surface.page)
            }
        }
    }
}

extension View {
    func switchOnBar(count: Int, identifier: String, action: @escaping () -> Void) -> some View {
        modifier(SwitchOnBar(count: count, identifier: identifier, action: action))
    }
}

/// What is ticked, and the one switch. Only on the screen: nothing is kept until it is switched on.
struct ConnectionChoice: Equatable {
    var ticks: Set<ConnectorID> = []
    var addsToo = false

    /// The rows ticked, for the button.
    var count: Int { ConnectionRun.rows(ticked: ticks) }
}

/// The list itself.
struct ConnectTickSections: View {
    @Environment(AppModel.self) private var model
    let offered: [ConnectorID]
    @Binding var choice: ConnectionChoice
    @State private var showsHealth = false

    var body: some View {
        let health = ConnectionRun.healthKinds.filter { offered.contains($0) }
        if offered.contains(where: { ConnectionRun.addsTo.contains($0) }) {
            Section {
                Toggle(isOn: $choice.addsToo) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Let it add things too")
                        Text(asks).font(.footnote).foregroundStyle(Brand.inkMuted)
                    }
                }
                .accessibilityIdentifier("connect-adds-too")
            } footer: {
                if choice.addsToo {
                    FooterText(ChoiceNote.access(.readWrite, reminders: false, policy: model.vault.policy, brains: []).risk)
                }
            }
            .lookRows()
        }
        ForEach(ConnectionGroup.sorted(offered), id: \.group) { group, sources in
            Section {
                if ConnectionRun.rows(ticked: Set(sources)) > 1 { wholeGroup(group, sources) }
                ForEach(sources.filter { !health.contains($0) || $0 == health.first }, id: \.self) { id in
                    if id == health.first { healthRows(health) } else { row(id) }
                }
            } header: {
                SectionHeader(group.title)
            }
            .lookRows()
        }
        Section { FooterText("Where iOS has to ask you too, it does, one after the other.") }
            .listRowBackground(Color.clear)
            .lookRows()
    }

    /// Ticks all of a group, or takes them all out. They are right under it, to see and to change.
    private func wholeGroup(_ group: ConnectionGroup, _ sources: [ConnectorID]) -> some View {
        let isAll = choice.ticks.isSuperset(of: sources)
        return Button(isAll ? "Untick all of these" : "Tick all of these") {
            if isAll { choice.ticks.subtract(sources) } else { choice.ticks.formUnion(sources) }
        }
        .accessibilityLabel("\(isAll ? "Untick" : "Tick") all of \(group.title)")
        .accessibilityIdentifier("connect-all-\(group.rawValue)")
    }

    /// Whether a change waits for a tap is read from what was chosen before, so the line is true (rule 4).
    private var asks: String {
        let brains = model.vault.brainsInUse.map(\.kind)
        let runs = ConnectionRun.addsTo.contains {
            PrivacyLines.someChangesRunWithoutAsking(on: $0, grant: model.vault.policy.grant(for: $0), brains: brains)
        }
        return runs ? "Calendars and Reminders. It asks you each time, but for what you set to Allow and tell me."
            : "Calendars and Reminders. It asks you each time."
    }

    private func row(_ id: ConnectorID) -> some View {
        let isOn = choice.ticks.contains(id)
        return TickRow(title: ConnectionRun.name(of: id),
                       line: ConnectionRun.line(for: id, policy: model.vault.policy, brains: model.vault.brainsInUse.map(\.kind)), isOn: isOn) {
            if isOn { choice.ticks.remove(id) } else { choice.ticks.insert(id) }
        }
        .accessibilityIdentifier("connect-\(id.rawValue)")
    }

    /// Apple Health is one row to tick, since iOS asks about its kinds on one sheet. They are a tap away, to choose among.
    @ViewBuilder private func healthRows(_ kinds: [ConnectorID]) -> some View {
        let ticked = kinds.filter { choice.ticks.contains($0) }
        TickRow(title: ConnectionRun.healthName, line: "Your own steps, food and more. No AI off this device sees it.",
                also: ticked.isEmpty || ticked.count == kinds.count ? nil : ConnectionRun.named(ticked).first?.kinds, isOn: !ticked.isEmpty) {
            if ticked.isEmpty { choice.ticks.formUnion(kinds) } else { choice.ticks.subtract(kinds) }
        }
        .accessibilityIdentifier("connect-apple-health")
        Button { showsHealth.toggle() } label: {
            HStack(spacing: 12) {
                Text("Choose which").frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: showsHealth ? "chevron.up" : "chevron.down")
                    .font(.footnote.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Choose which of Apple Health")
        .accessibilityHint(showsHealth ? "Hides its kinds" : "Shows its kinds, to tick")
        .accessibilityIdentifier("connect-health-kinds")
        if showsHealth {
            ForEach(kinds, id: \.self) { row($0).padding(.leading, 16) }
        }
    }
}

/// What shows behind iOS's own prompts, and nothing else.
struct ConnectProgressSection: View {
    let progress: ConnectingDesk.Progress

    var body: some View {
        Section {
            HStack(spacing: 12) {
                ProgressView().accessibilityHidden(true)
                Text(progress.line).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("connect-progress")
        }
        .lookRows()
    }
}

/// One that isn't on, by the name on its tick, and how it stands. It opens where it is switched on.
struct ConnectOffRow: View {
    let row: ConnectionRun.Named
    let value: String

    init(_ row: ConnectionRun.Named, value: String) {
        self.row = row
        self.value = value
    }

    var body: some View {
        if let kinds = row.kinds {
            NavigationLink { YourHealthView() } label: {
                VStack(alignment: .leading, spacing: 2) {
                    ValueRow(row.title, value: value)
                    Text(kinds).font(.footnote).foregroundStyle(Brand.inkMuted)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
            }
        } else if let id = row.sources.first {
            SourceSettingsLink(id: id) { ValueRow(row.title, value: value) }
        }
    }
}

/// How it went: what is on, what iOS said no to or nobody answered with one way to put each right, and where home is if
/// something needs it. All of it is as things stand now, so an answer that came late counts.
struct ConnectOutcomeSections: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    private let went: ConnectionOutcome

    init(outcome: ConnectionOutcome) { went = outcome }

    var body: some View {
        let outcome = went.now(model.vault.policy)
        Section {
            if let line = outcome.onLine { NoticeRow(line, kind: .done) }
            if let line = outcome.refusedLine(device: AppModel.familyDeviceKind) {
                NoticeRow(line, kind: .problem)
                #if os(iOS)
                // A link the user taps: it opens Inglenook's page in the Settings app and sends nothing (rule 1).
                Button("Open the Settings app") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                #endif
            }
            if let line = outcome.unansweredLine {
                NoticeRow(line, kind: .warning)
                ForEach(ConnectionRun.named(outcome.unanswered)) { ConnectOffRow($0, value: "Not answered") }
            }
            ForEach(outcome.problems, id: \.self) { NoticeRow($0, kind: .warning) }
        }
        .lookRows()
        if !outcome.problems.isEmpty, model.vault.profiles.ownerProfile == nil {
            Section { WhoYouAreRows() } header: { SectionHeader("Which one are you?") }.lookRows()
        }
        if outcome.needsHome, !model.knowsHome {
            Section {
                NavigationLink("Say where home is") { HomePlaceView() }
                    .accessibilityIdentifier("connect-home")
            } footer: {
                FooterText("The weather, journeys and days out start from it.")
            }
            .lookRows()
        }
    }
}

/// What can't join the run, because each needs something first.
struct ConnectNeedsSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let left = ConnectionNeed.left(model.vault.workingPolicy).filter { !shown($0).isEmpty }
        if !left.isEmpty {
            Section {
                ForEach(left) { need in
                    NavigationLink {
                        if need == .claude {
                            ClaudeSourcesView(sources: shown(need))
                        } else {
                            ConnectorView(manifest: ConnectorManifest.manifest(for: need.sources[0]))
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(need.title)
                            Text(need.needs).font(.footnote).foregroundStyle(Brand.inkMuted)
                        }
                    }
                }
            } header: {
                SectionHeader("These need one more thing")
            }
            .lookRows()
        }
    }

    private func shown(_ need: ConnectionNeed) -> [ConnectorID] {
        need.sources.filter { ConnectionsView.isListed($0, model: model) }
    }
}

/// One key, and everything it opens: each still has a switch and a screen of its own.
private struct ClaudeSourcesView: View {
    @Environment(AppModel.self) private var model
    let sources: [ConnectorID]

    var body: some View {
        Form {
            Section {
                NavigationLink { BrainKeyView(kind: .claude) } label: { ValueRow("Your Claude key", value: model.keyStanding(for: .claude)) }
            }
            .lookRows()
            Section {
                ForEach(sources, id: \.self) { id in
                    let manifest = ConnectorManifest.manifest(for: id)
                    NavigationLink { ConnectorView(manifest: manifest) } label: {
                        ValueRow(manifest.name, value: model.vault.isOn(id) ? "On" : "Off")
                    }
                }
            } footer: {
                FooterText("Each is off until you switch it on, and its own screen says what goes to Claude and when.")
            }
            .lookRows()
        }
        .pushedTitle("What Claude can do")
        .lookPage()
    }
}
