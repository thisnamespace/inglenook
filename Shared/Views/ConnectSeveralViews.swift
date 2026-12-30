import InglenookCore
import SwiftUI
#if os(iOS)
import UIKit
#endif

// One list of what Inglenook may use, to tick and switch on together (Michael, 30 Dec 2026): the second page of the first
// run, and "Switch on several" in Connections. Nothing is ticked in advance. iOS's prompts then come one after the other,
// and one page says how it went. What is asked and in what order is `ConnectionRun`, in InglenookCore.

/// "Switch on several", from Connections.
struct ConnectSeveralView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var choice = ConnectionChoice()
    @State private var opened = false
    @State private var nothingTicked = false

    var body: some View {
        let offered = model.offeredConnections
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
                Section {
                    if nothingTicked, choice.ticks.isEmpty { NoticeRow("Tick at least one first.") }
                    MainButton(choice.ticks.isEmpty ? "Switch on" : ConnectionRun.button(choice.ticks.count)) { switchOn() }
                        .accessibilityIdentifier("connect-switch-on")
                } footer: {
                    FooterText(ConnectTickSections.footer)
                }
                .listRowBackground(Color.clear)
                .lookRows()
            }
        }
        .pushedTitle("Switch on several")
        .lookPage()
        .onAppear {
            // How the last one went isn't how this one will.
            guard !opened else { return }
            opened = true
            #if DEBUG
            if ConnectingSeed.isOn { return }
            #endif
            model.connecting.outcome = nil
        }
    }

    private func switchOn() {
        guard !choice.ticks.isEmpty else {
            nothingTicked = true
            return AccessibilityNotification.Announcement("Tick at least one first").post()
        }
        let run = model.connectionRun(ticked: choice.ticks, addsToo: choice.addsToo)
        choice = ConnectionChoice()
        Task { await model.switchOn(run) }
    }
}

/// What is ticked, and the one switch. Only on the screen: nothing is kept until it is switched on.
struct ConnectionChoice: Equatable {
    var ticks: Set<ConnectorID> = []
    var addsToo = false
}

/// The list itself.
struct ConnectTickSections: View {
    @Environment(AppModel.self) private var model
    let offered: [ConnectorID]
    @Binding var choice: ConnectionChoice
    @State private var showsHealth = false

    static let footer = "iOS asks about each, one after the other. You can change any of them in Settings, Connections."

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
        Section {
            ForEach(offered.filter { !health.contains($0) || $0 == health.first }, id: \.self) { id in
                if id == health.first { healthRows(health) } else { row(id) }
            }
        }
        .lookRows()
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

    /// Apple Health is one row that opens to its kinds, since iOS asks about them on one sheet.
    @ViewBuilder private func healthRows(_ kinds: [ConnectorID]) -> some View {
        let ticked = kinds.filter { choice.ticks.contains($0) }.count
        Button { showsHealth.toggle() } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Apple Health").foregroundStyle(Color.primary)
                    Text(ticked == 0 ? "Steps, food and more, for the adult whose device this is. Read here, and no AI off this device sees it." : "\(ticked) of \(kinds.count) ticked")
                        .font(.footnote).foregroundStyle(Brand.inkMuted)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: showsHealth ? "chevron.up" : "chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Brand.inkMuted)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(showsHealth ? "Hides its kinds" : "Shows its kinds, to tick")
        .accessibilityIdentifier("connect-apple-health")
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

/// How it went: what is on, what iOS said no to with one way to put it right, and where home is if something needs it.
struct ConnectOutcomeSections: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    let outcome: ConnectionOutcome

    var body: some View {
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
        let left = ConnectionNeed.left(model.vault.policy).filter { !shown($0).isEmpty }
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
        need.sources.filter { $0 != .placeLogos || model.offersPlaceLogos }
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
                        ValueRow(manifest.name, value: model.vault.policy.grant(for: id).access == .off ? "Off" : "On")
                    }
                }
            } footer: {
                FooterText("Each is off until you switch it on, and its own screen says what goes to Claude and when. Web search also works with a ChatGPT or Gemini key.")
            }
            .lookRows()
        }
        .pushedTitle("What Claude can do")
        .lookPage()
    }
}
