import InglenookCore
import SwiftUI

// The short set-up (30 Dec 2026): "What would you like a hand with?", then a yes or a not now to whatever those need to
// read, one to a screen. It opens on a first run, from Settings, Change what I use, and once from Home for someone who
// had Inglenook already. Each tap is kept as it is made, so it can be left and picked up. What it decides is
// `WhatIUse`, in InglenookCore.

struct WhatIUseView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    /// The source this device wouldn't let Inglenook read when it was chosen here.
    @State private var refused: ConnectorID?
    @State private var working = false
    @State private var nothingTicked = false

    private var page: WhatIUse.Page { model.vault.whatIUse.page(model.vault.policy) }

    var body: some View {
        let page = page
        NavigationStack {
            Form {
                switch page {
                case .choose: choosing
                case .ask(let id): asking(id)
                case .done: finished
                }
            }
            // A new list for each page, so it opens at the top.
            .id(Self.name(page))
            .lookPage()
            .navigationTitle("Change what I use")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if case .ask = page {
                        Button("Back") { model.update { $0.whatIUse.goBack() } }
                    } else {
                        // What is ticked is kept, to carry on with from Home.
                        Button(role: .close) { dismiss() }
                            .accessibilityLabel("Close")
                    }
                }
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
        .onAppear { if model.vault.whatIUse.stage == nil { model.update { $0.whatIUse.begin() } } }
        .onDisappear {
            #if os(iOS)
            if HandsFreeCall.shared.dictating { Task { await HandsFreeCall.shared.end() } }
            #endif
            var use = model.vault.whatIUse
            use.leave()
            // Seen through to its last page and then closed is the end of it too.
            if use.stage == .asking, use.nextToAsk(model.vault.policy) == nil { return model.finishWhatIUse() }
            if use != model.vault.whatIUse { model.update { $0.whatIUse = use } }
        }
    }

    private static func name(_ page: WhatIUse.Page) -> String {
        switch page {
        case .choose: "choose"
        case .ask(let id): id.rawValue
        case .done: "done"
        }
    }

    // MARK: The choices

    @ViewBuilder private var choosing: some View {
        let ticks = model.vault.whatIUse.ticks
        Section {
            UseHeading("What would you like a hand with?", detail: "Home shows only that. The rest is out of sight, not gone, and you can change it whenever you like.")
        }
        .listRowBackground(Color.clear)
        .lookRows()
        Section {
            ForEach(HelpArea.allCases) { area in
                UseTickRow(area: area, also: model.vault.supportLine(for: area, isTicked: ticks.contains(area)), isOn: ticks.contains(area)) {
                    model.update { $0.whatIUse.tick(area, !ticks.contains(area)) }
                }
            }
        }
        .lookRows()
        #if os(iOS)
        SayWhatIUseSection()
        #endif
        Section {
            if nothingTicked, ticks.isEmpty { NoticeRow("Tick at least one, or tap Skip to keep everything on show.") }
            Button { confirm() } label: { UseButtonLabel("Continue") }
                .useMainButton()
                .accessibilityIdentifier("use-continue")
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

    // MARK: One thing to read

    @ViewBuilder private func asking(_ id: ConnectorID) -> some View {
        let manifest = ConnectorManifest.manifest(for: id)
        let grant = model.vault.policy.grant(for: id)
        Section {
            UseHeading(HelpArea.question(id), detail: HelpArea.why(id))
        }
        .listRowBackground(Color.clear)
        .lookRows()
        Section {
            ForEach(manifest.accessChoices.filter { $0 > .off }, id: \.self) { level in
                ChoiceRow(title: level == .readWrite ? "Yes, and add things for me" : manifest.maxAccess == .read ? "Yes" : "Yes, just look",
                          line: line(for: level, of: id, grant)) { choose(level, for: id) }
                    .disabled(working)
            }
            if refused == id {
                if id == .calendar || id == .reminders {
                    SystemRefusedRows(id: id)
                } else {
                    NoticeRow("That couldn't be switched on. You can try again in Settings, Connections.", kind: .problem)
                }
            }
            ChoiceRow(title: "Not now", line: "It stays off. You can switch it on later in Settings, Connections.") {
                model.update {
                    $0.whatIUse.answered(id)
                    // An answer to the set-up guide's question too, so no screen asks it again.
                    if let question = OnboardingStep.question(for: id) { $0.app.markAnswered(question) }
                }
            }
            .accessibilityIdentifier("use-not-now")
        } footer: {
            FooterText(HelpArea.whatGoes(id, policy: model.vault.policy, brains: model.vault.brainsInUse.map(\.kind)))
        }
        .lookRows()
    }

    /// What each choice does, as the set-up guide says it for calendars and reminders.
    private func line(for level: AccessLevel, of id: ConnectorID, _ grant: Grant) -> String {
        guard id == .calendar || id == .reminders else { return "Only when you ask for ideas." }
        return OnboardingStep.accessLine(level, reminders: id == .reminders, grant: grant, brains: model.vault.brainsInUse.map(\.kind))
    }

    private func choose(_ level: AccessLevel, for id: ConnectorID) {
        working = true
        Task {
            var grant = model.vault.policy.grant(for: id)
            grant.access = level
            // iOS asks here, the first time.
            await model.setGrant(grant, for: id)
            working = false
            let isOn = model.vault.policy.grant(for: id).access > .off
            refused = isOn ? nil : id
            if isOn { model.update { $0.whatIUse.answered(id) } }
        }
    }

    // MARK: The end

    @ViewBuilder private var finished: some View {
        Section {
            UseHeading("That's it", detail: "Home has your day, and two other things at most. Anything else waits until you want it.")
        }
        .listRowBackground(Color.clear)
        .lookRows()
        if let chosen = model.vault.whatIUse.chosen {
            Section {
                ForEach(HelpArea.allCases.filter { chosen.contains($0) }) { area in
                    Label(area.title, systemImage: area.systemImage).foregroundStyle(Color.primary)
                }
            } header: {
                SectionHeader("A hand with")
            } footer: {
                FooterText("The rest is still there. Ask for it, or look in Settings, Help, Change what I use.")
            }
            .lookRows()
        }
        if model.vault.ownerChoices.isEmpty {
            Section {
                NavigationLink("Add who's in the family") { PeopleView() }
            } footer: {
                FooterText("If you like. Names let Home say whose day is whose.")
            }
            .lookRows()
        }
        Section {
            Button {
                model.finishWhatIUse()
                dismiss()
            } label: {
                UseButtonLabel("Done")
            }
            .useMainButton()
            .accessibilityIdentifier("use-done")
        }
        .listRowBackground(Color.clear)
        .lookRows()
    }
}

extension HelpArea {
    var systemImage: String {
        switch self {
        case .days: "calendar"
        case .meals: "fork.knife"
        case .house: "washer"
        case .children: "figure.and.child.holdinghands"
        case .daysOut: "figure.walk"
        case .money: "sterlingsign.circle"
        case .myself: "heart"
        case .remembering: "checklist"
        }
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

/// One of the eight: what it is, a line on it, what goes on with it, and whether it is ticked.
private struct UseTickRow: View {
    let area: HelpArea
    let also: String?
    let isOn: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(area.title).foregroundStyle(Color.primary)
                    Text(area.line).font(.footnote).foregroundStyle(Brand.inkMuted)
                    if let also { Text(also).font(.footnote).foregroundStyle(Color.primary) }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isOn ? Color.accentColor : Brand.inkMuted)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("use-\(area.rawValue)")
    }
}

private struct UseButtonLabel: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 440)
    }
}

private extension View {
    /// The one prominent button on each page, as in the set-up guide. Solid, not glass: a label on glass fails the
    /// contrast audit.
    func useMainButton() -> some View {
        self
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .foregroundStyle(Brand.onTile)
            .controlSize(.large)
            .frame(maxWidth: .infinity)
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
struct WhatIUseHomeSection: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeDoor.self) private var door

    var body: some View {
        let use = model.vault.whatIUse
        if use.isOffered || use.isPartWay(model.vault.policy) {
            Section {
                Button(use.isPartWay(model.vault.policy) ? "Carry on choosing what you want a hand with" : "Choose what you want a hand with") { door.sheet = .whatIUse }
                    .accessibilityHint("Under two minutes. Everything else goes out of sight")
                    .accessibilityIdentifier("home-what-i-use")
                Button("No thanks") { model.update { $0.whatIUse.skip() } }
                    .accessibilityHint("It isn't offered again. Settings has it")
            } header: {
                SectionHeader("A calmer Home")
            }
            .lookRows()
        } else {
            let supports = model.vault.supportsToOffer
            if !supports.isEmpty {
                Section {
                    Text("\(ExtraSupportFeature.list(supports)) \(supports.count == 1 ? "goes" : "go") with what you chose.")
                        .fixedSize(horizontal: false, vertical: true)
                    Button(supports.count == 1 ? "Switch it on" : "Switch them on") { model.update { $0.answerSupportOffer(yes: true) } }
                        .accessibilityIdentifier("home-supports-on")
                    Button("No thanks") { model.update { $0.answerSupportOffer(yes: false) } }
                        .accessibilityHint("It isn't offered again. What Home shows has it, under your face on Home")
                        .accessibilityIdentifier("home-supports-no")
                } header: {
                    SectionHeader("A little extra help")
                }
                .lookRows()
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
            Button(model.vault.whatIUse.isPartWay(model.vault.policy) ? "Choose what it may read" : "Change what I use") { opens = true }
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
                        systemImage: "slider.horizontal.3", tint: .accentColor)
                .foregroundStyle(Color.primary)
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
                Button("Show everything", role: .destructive) { model.update { $0.whatIUse = .everything; $0.whatIUse.skip() } }
                    .accessibilityHint("Forgets what you chose, and puts everything back in sight")
            } header: {
                SectionHeader("What you use")
            } footer: {
                FooterText("What you want a hand with, on this device only. It changes what shows, and never what may be read.")
            }
            .lookRows()
        }
    }
}
