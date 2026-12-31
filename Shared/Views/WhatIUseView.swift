import InglenookCore
import SwiftUI

// The one set-up (30 Dec 2026): "What would you like a hand with?", then one list of what Inglenook may use, ticked and
// switched on together (`ConnectSeveralViews.swift`), then how it went. It opens on a first run, from Settings, Change
// what I use and Help, and once from Home for someone who had Inglenook already. What was chosen is kept as it is made,
// so it can be left and picked up, and nothing answered is asked again. What it decides is `WhatIUse`, in InglenookCore.

struct WhatIUseView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var nothingTicked = false
    @State private var choice = ConnectionChoice()

    private var page: WhatIUse.Page { model.vault.whatIUse.page(model.vault.policy) }

    var body: some View {
        let page = page
        NavigationStack {
            Form {
                if let progress = model.connecting.progress {
                    ConnectProgressSection(progress: progress)
                } else {
                    switch page {
                    case .choose: choosing
                    case .connect: connecting
                    case .done: finished
                    }
                }
            }
            .switchOnBar(count: page == .connect && model.connecting.progress == nil ? choice.count : 0, identifier: "use-switch-on") {
                switchOn(model.vault.whatIUse.toList(model.vault.policy))
            }
            // A new list for each page, so it opens at the top.
            .id(model.connecting.progress == nil ? Self.name(page) : "asking")
            .lookPage()
            .navigationTitle(model.vault.app.setupHidden ? "Change what I use" : "Setting up")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            // The question on each page is its title, so the bar says nothing over it.
            .toolbar(removing: .title)
            // Close and Skip have their own ground, and don't float over the rows.
            .solidHeader()
            // On every page. What was chosen is kept, to carry on with from Home. Nothing more is asked once it is closed.
            .wayOut(.close, holdsSwipe: model.connecting.progress != nil) {
                model.stopSwitchingOn()
                dismiss()
            }
            .toolbar {
                if page == .choose {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Skip") {
                            model.update {
                                $0.whatIUse.skip()
                                $0.app.setupHidden = true
                            }
                            dismiss()
                        }
                        .accessibilityHint(model.vault.whatIUse.chosen == nil ? "Everything stays on show. It isn't asked again" : "Nothing changes")
                        .accessibilityIdentifier("use-skip")
                    }
                }
            }
        }
        .presentationSizing(.page)
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 600)
        #endif
        .onAppear {
            guard model.vault.whatIUse.stage == nil else { return }
            #if DEBUG
            if !ConnectingSeed.isOn { model.connecting.outcome = nil }
            #else
            model.connecting.outcome = nil
            #endif
            model.update { $0.beginWhatIUse() }
        }
        .onDisappear {
            #if os(iOS)
            if HandsFreeCall.shared.dictating { Task { await HandsFreeCall.shared.end() } }
            #endif
            var use = model.vault.whatIUse
            use.leave()
            // Seen through to its last page and then closed is the end of it too.
            if use.stage == .asking, use.page(model.vault.policy) == .done { return model.finishWhatIUse() }
            if use != model.vault.whatIUse { model.update { $0.whatIUse = use } }
        }
    }

    private static func name(_ page: WhatIUse.Page) -> String {
        switch page {
        case .choose: "choose"
        case .connect: "connect"
        case .done: "done"
        }
    }

    // MARK: The choices

    @ViewBuilder private var choosing: some View {
        let ticks = model.vault.whatIUse.ticks
        Section {
            UseHeading("What would you like a hand with?", detail: "Home shows only that. The rest is out of sight, not gone.")
        }
        .listRowBackground(Color.clear)
        .lookRows()
        Section {
            ForEach(HelpArea.allCases) { area in
                TickRow(title: area.title, line: area.line, also: model.vault.supportLine(for: area, isTicked: ticks.contains(area)),
                        isOn: ticks.contains(area)) {
                    model.update { $0.whatIUse.tick(area, !ticks.contains(area)) }
                }
                .accessibilityIdentifier("use-\(area.rawValue)")
            }
        }
        .lookRows()
        #if os(iOS)
        SayWhatIUseSection()
        #endif
        Section {
            if nothingTicked, ticks.isEmpty { NoticeRow("Tick at least one, or tap Skip to keep everything on show.") }
            MainButton("Continue") { confirm() }.accessibilityIdentifier("use-continue")
        } footer: {
            FooterText("Nothing goes to us: there is no Inglenook server. Everything starts off, and you're asked before anything is read.")
        }
        .listRowBackground(Color.clear)
        .lookRows()
    }

    private func confirm() {
        guard !model.vault.whatIUse.ticks.isEmpty else {
            nothingTicked = true
            return AccessibilityNotification.Announcement("Tick at least one, or tap Skip").post()
        }
        model.update { $0.confirmWhatIUse() }
    }

    // MARK: What it may use

    @ViewBuilder private var connecting: some View {
        // Everything not answered about before, and only that.
        let list = model.vault.whatIUse.toList(model.vault.policy)
        let offered = model.offeredConnections.filter { list.contains($0) }
        Section {
            UseHeading("What may Inglenook use?", detail: "Tick what you'd like. Nothing is on until you do.")
        }
        .listRowBackground(Color.clear)
        .lookRows()
        ConnectTickSections(offered: offered, choice: $choice)
        Section {
            // With something ticked, the button that counts is at the foot of the page (`switchOnBar`).
            if choice.ticks.isEmpty {
                MainButton("Not now") { model.passConnections(list) }.accessibilityIdentifier("use-not-now")
            }
            Button("Back to what you'd like a hand with") { model.update { $0.whatIUse.goBack() } }
                .frame(maxWidth: .infinity)
                // Two buttons in the middle of the page, not two rows: the line between them began half way across.
                .listRowSeparator(.hidden)
        }
        .listRowBackground(Color.clear)
        .lookRows()
    }

    private func switchOn(_ list: [ConnectorID]) {
        let run = model.connectionRun(ticked: choice.ticks, addsToo: choice.addsToo)
        choice = ConnectionChoice()
        // Past the list as soon as the last prompt is answered. If Inglenook locks before then, the list opens again on
        // what is left.
        Task { await model.switchOn(run) { model.passConnections(list) } }
    }

    // MARK: The end

    @ViewBuilder private var finished: some View {
        Section {
            UseHeading("That's it", detail: "Home has your day, and two other things at most. The rest waits until you want it.")
        }
        .listRowBackground(Color.clear)
        .lookRows()
        if let outcome = model.connecting.outcome { ConnectOutcomeSections(outcome: outcome) }
        // What came of one just asked for is said above, once.
        let said = model.connecting.outcome?.now(model.vault.policy).said ?? []
        let left = ConnectionRun.named(model.vault.whatIUse.leftOff(model.vault.policy).filter { !said.contains($0) })
        if !left.isEmpty {
            Section {
                ForEach(left) { ConnectOffRow($0, value: "Not now") }
            } footer: {
                FooterText("It isn't asked about again.")
            }
            .lookRows()
        }
        FoundPeopleSection()
        family
        if model.connecting.outcome != nil { ConnectNeedsSection() }
        Section {
            MainButton("Done") {
                model.finishWhatIUse()
                dismiss()
            }
            .accessibilityIdentifier("use-done")
        }
        .listRowBackground(Color.clear)
        .lookRows()
    }

    /// Names given already are shown, never asked for again.
    private var family: some View {
        let names = model.vault.everyone
        return Section {
            if names.isEmpty {
                NavigationLink("Add who's in the family") { PeopleView() }
            } else {
                Text("Family: \(names.formatted(.list(type: .and)))").fixedSize(horizontal: false, vertical: true)
                NavigationLink("Is anyone missing?") { PeopleView() }
            }
        } footer: {
            if names.isEmpty { FooterText("If you like. Names let Home say whose day is whose.") }
        }
        .lookRows()
    }
}

// MARK: Parts

/// The question, and why it is asked.
private struct UseHeading: View {
    let title: String
    let detail: String

    init(_ title: String, detail: String) {
        self.title = title
        self.detail = detail
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(BrandLook.shared.display(.title, weight: .semibold))
                .foregroundStyle(Color.primary)
                .accessibilityAddTraits(.isHeader)
            Text(detail).foregroundStyle(Brand.inkMuted)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#if os(iOS)
/// The same, said. The words are read on this device by plain code, tick what they name, and are kept nowhere.
private struct SayWhatIUseSection: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeTalk.self) private var talk
    @State private var heard = ""

    private var call: HandsFreeCall { .shared }

    var body: some View {
        Section {
            Button(call.dictating ? "Stop listening" : "Say it instead", systemImage: call.dictating ? "stop.fill" : "mic") {
                Task { if call.dictating { await call.end() } else { await listen() } }
            }
            .disabled(call.speech.phase == .downloading)
            .frame(minHeight: 44)
            .accessibilityIdentifier("use-say")
            if !heard.isEmpty { Text("\u{201C}\(heard)\u{201D}").foregroundStyle(Brand.inkMuted).fixedSize(horizontal: false, vertical: true) }
        } footer: {
            FooterText("Such as \u{201C}meals and the house\u{201D}, or \u{201C}everything except money\u{201D}.")
        }
        .lookRows()
    }

    private func listen() async {
        heard = ""
        talk.startAgain = { await listen() }
        await call.dictate(after: "") { words in
            heard = words
            let said = HelpWords.choices(in: words)
            guard model.vault.whatIUse.stage == .choosing, !said.on.isEmpty || !said.off.isEmpty else { return }
            model.update { vault in
                for area in said.on { vault.whatIUse.tick(area, true) }
                for area in said.off { vault.whatIUse.tick(area, false) }
            }
        }
    }
}
#endif

// MARK: Ways in

/// Home's one offer: to someone who had Inglenook already, or to carry on where it was left. Then, once, the buttons that
/// go with something chosen before choosing it switched them on.
struct HomeWhatIUseCard: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeDoor.self) private var door
    let card: HomeCard?

    var body: some View {
        let use = model.vault.whatIUse, supports = model.vault.supportsToOffer
        if use.isOffered || use.isPartWay(model.vault.policy) {
            HomeNoteCard(card, title: "A calmer Home", also: [HomeNoteChoice("No thanks", "xmark") { model.update { $0.whatIUse.skip() } }]) {
                Button(use.isPartWay(model.vault.policy) ? "Carry on choosing what you want a hand with" : "Choose what you want a hand with") { door.sheet = .whatIUse }
                    .accessibilityHint("Under two minutes. Everything else goes out of sight")
                    .accessibilityIdentifier("home-what-i-use")
            }
        } else if !supports.isEmpty {
            HomeNoteCard(card, title: "A little extra help",
                     lines: [HomeNoteLine(words: "\(ExtraSupportFeature.list(supports)) \(supports.count == 1 ? "goes" : "go") with what you chose.")],
                     also: [HomeNoteChoice("No thanks", "xmark") { model.update { $0.answerSupportOffer(yes: false) } }]) {
                Button(supports.count == 1 ? "Switch it on" : "Switch them on") { model.update { $0.answerSupportOffer(yes: true) } }
                    .accessibilityIdentifier("home-supports-on")
            }
        }
    }
}

/// Under a turn in the conversation: something out of sight, offered once, or the way to the choices.
struct HelpTurnRows: View {
    @Environment(AppModel.self) private var model
    let turn: HelpTurn
    @State private var opens = false

    var body: some View {
        if let note = turn.note { Label(note, systemImage: "checkmark.circle") }
        if let area = turn.area {
            Text(model.offerToAddWords(area))
            Button("Yes, add it") { model.answerOfferToAdd(area, yes: true) }
                .accessibilityLabel("Yes, add \(area.words) to Home")
                .accessibilityIdentifier("help-add")
            Button("No thanks") { model.answerOfferToAdd(area, yes: false) }
                .accessibilityHint("It isn't offered again")
        }
        if turn.opens {
            Button(model.vault.whatIUse.isPartWay(model.vault.policy) ? "Choose what it may use" : "Change what I use") { opens = true }
                .accessibilityIdentifier("help-open")
                .sheet(isPresented: $opens) { WhatIUseView().talksInFront() }
        }
    }
}

/// Settings' way in, saying how much is in use.
struct WhatIUseSettingsRow: View {
    @Environment(AppModel.self) private var model
    @State private var opens = false

    var body: some View {
        let chosen = model.vault.whatIUse.chosen
        Button { opens = true } label: {
            SettingsRow("Change what I use", value: chosen.map { "\($0.count) of \(HelpArea.allCases.count)" } ?? "Everything",
                        systemImage: "checkmark.square", tint: .accentColor)
                .foregroundStyle(Color.primary)
                .opensRow()
        }
        .accessibilityIdentifier("settings-what-i-use")
        .sheet(isPresented: $opens) { WhatIUseView().talksInFront() }
    }
}

/// What Inglenook knows: what was chosen, on this device only (rule 6).
struct WhatIUseKnownSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let lines = model.vault.whatIUse.listings
        if !lines.isEmpty {
            Section {
                ForEach(lines, id: \.self) { Text($0) }
                WhatIUseSettingsRow()
                DangerButton("Show everything") { model.update { $0.whatIUse = .everything; $0.whatIUse.skip() } }
                    .accessibilityHint("Forgets what you chose, and puts everything back in sight")
            } header: {
                SectionHeader("What you use")
            } footer: {
                FooterText("It changes what shows, and never what may be read.")
            }
            .lookRows()
        }
    }
}
