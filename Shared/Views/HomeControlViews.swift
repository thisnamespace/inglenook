import InglenookCore
import SwiftUI

// Controlling the home, by room (Michael's decision, 30 Dec 2026). Shown only on an adult's own phone, once the home
// is linked and the person has switched it on. What a row says is what the home last said, with how long ago: a
// change shows only once the home answers.

/// In Settings, Home, under the link.
struct HomeControlSwitchSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let on = model.vault.homeControlOn
        Section {
            if model.vault.isAnAdultsPhone {
                Toggle("Control the home from this phone", isOn: Binding(get: { on }, set: { on in Task { await model.setHomeControl(on) } }))
            } else {
                NoticeRow("Controlling the home is only for an adult's own phone. Say which one is you.")
                WhoYouAreRows(adultsOnly: true)
            }
            if on {
                NavigationLink("Rooms") { HomeControlView() }
                NavigationLink("Automations") { HomeAutomationsView() }
                HomeExtrasLinks()
                // A brain is only ever told the words it may use, never what is at home.
                Picker("When AI suggests a light, music, heating, a blind or a scene", selection: Binding(
                    get: { model.vault.policy.grant(for: .homeControl).approval(for: HomeTools.control) },
                    set: { choice in
                        var grant = model.vault.policy.grant(for: .homeControl)
                        grant.approvals[HomeTools.control] = choice == .ask ? nil : choice
                        Task { await model.setGrant(grant, for: .homeControl) }
                    })) {
                    ForEach(Approval.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .tint(Brand.inkMuted)
            }
        } header: {
            SectionHeader("Control")
        } footer: {
            FooterText(on ? "Allow and tell me is for Apple's on-device brain. \(PrivacyLines.homeAlwaysWaits) No AI is told what is in your home or how it is."
                       : "Lights, music, heating, blinds, scenes, locks, the garage and the alarm, as far as your home allows this phone. Never a camera.")
        }
        .lookRows()
    }
}

/// The rooms, and what can be changed in each.
struct HomeControlView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let session = model.homeControl
        Form {
            Section {
                if let note = session.note { NoticeRow(note.words, kind: note.failed ? .problem : .done) }
                if let problem = session.problem {
                    // Just after linking, nothing to control yet is no refusal.
                    let waits = session.home?.on == false && model.vault.homeLink?.mayWaitForYes(now: Date()) == true
                    NoticeRow(problem, kind: waits ? .note : .warning)
                }
                if !model.vault.homeControlOn {
                    NoticeRow("Control of your home is off on this phone. Switch it on in Settings, Home.")
                } else if session.home == nil, session.reading {
                    NoticeRow("Asking your home.")
                } else if let home = session.home, home.on, home.things.isEmpty, home.also.isEmpty {
                    NoticeRow("Your home hasn't chosen anything for this phone to control yet.")
                }
                Button(session.reading ? "Asking your home" : "Look again") { Task { await model.readHome() } }
                    .disabled(session.reading || !model.vault.homeControlOn)
            } footer: {
                FooterText("You can also type or say it in the conversation, such as \u{201C}turn off the kitchen lights\u{201D} or \u{201C}make it 20 in the lounge\u{201D}. A scene your home can't tell the contents of isn't listed.")
            }
            .lookRows()
            if model.vault.homeControlOn, let home = session.home {
                if home.hasCharts || home.hasStays || home.hasPins { Section { HomeExtrasLinks() }.lookRows() }
                ForEach(home.rooms) { room in things(home.things(in: room), titled: room.name) }
                things(home.things(in: nil), titled: "The whole home")
            }
        }
        .pushedTitle("Rooms")
        .lookPage()
        .task { await model.readHome(within: 30) }
        .refreshable { await model.readHome() }
        .sheet(item: Binding(get: { session.card }, set: { session.card = $0 })) { HomeSecureCard(command: $0).talksInFront() }
    }

    @ViewBuilder private func things(_ things: [HomeThing], titled title: String) -> some View {
        if !things.isEmpty {
            Section {
                ForEach(things) { HomeThingRow(thing: $0) }
            } header: {
                SectionHeader(title)
            }
            .lookRows()
        }
    }
}

/// One thing: its name, how it is and how long ago, and what can be done.
private struct HomeThingRow: View {
    @Environment(AppModel.self) private var model
    let thing: HomeThing
    /// Where a slider is being dragged to. The home hears once it is let go.
    @State private var dragged: Double?

    private var busy: Bool { model.homeControl.busy.contains(thing.id) }
    /// A figure asked for that the home hasn't answered yet.
    private var wanted: Double? { model.homeControl.figures.wanted(thing.id)?.figure }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(thing.name).font(.headline).fixedSize(horizontal: false, vertical: true)
                if !about.isEmpty {
                    Text(about).font(.footnote).foregroundStyle(Brand.inkMuted).fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
            controls.disabled(busy || !thing.isReachable)
        }
        .padding(.vertical, 4)
    }

    private var about: String {
        let state = busy ? "Asking your home" : thing.stateWords
        guard !busy, !state.isEmpty, let age = thing.age(now: Date()) else { return state }
        return "\(state), \(age)"
    }

    @ViewBuilder private var controls: some View {
        switch thing.kind {
        case .light:
            buttons(thing.state.on == true ? [("Turn off", .off)] : [("Turn on", .on)])
            slider("Brightness", from: 1, value: thing.state.brightness, named: "brightness") { .brightness($0) }
            if thing.can.contains("colour") {
                Menu("Colour") {
                    ForEach(HomeColour.allCases, id: \.self) { colour in
                        Button(colour.label) { Task { await model.tapHome(.colour(colour), on: thing) } }
                    }
                }
                .accessibilityLabel("Colour of \(thing.name)")
            }
        case .music:
            buttons([thing.state.playing == true ? ("Pause", .pause) : ("Play", .play), ("Next track", .next)])
            slider("Volume", from: 0, value: thing.state.volume, named: "volume") { .volume($0) }
        case .heating:
            if let limits = thing.limits, limits.min < limits.max, let target = wanted ?? thing.state.target, thing.can.contains("temperature") {
                Stepper(value: Binding(get: { target }, set: { model.setAtHome(.temperature($0), on: thing) }),
                        in: limits.min...limits.max, step: max(0.1, limits.step)) {
                    Text("\(wanted == nil ? "Set to" : "Asking for") \(target.formatted(.number.precision(.fractionLength(0...1)))) degrees").fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityLabel("\(thing.name), temperature")
            }
        case .blind:
            buttons([("Open", .open), ("Close", .close), ("Stop", .stop)])
            slider("How far open", from: 0, value: thing.state.open, named: "position") { .position($0) }
        case .scene:
            buttons([("Start", .start)])
        case .lock, .garage, .alarm:
            secureButtons
        }
    }

    /// Only what the home says it can do.
    private func buttons(_ all: [(String, HomeAct)]) -> some View {
        choices(all.filter { thing.can.contains($0.1.name) }.map { title, act in
            Choice(title: title) { Task { await model.tapHome(act, on: thing) } }
        })
    }

    /// These only bring up the card.
    private var secureButtons: some View {
        choices(thing.secureActs.map { act in
            Choice(title: Self.title(act)) { model.homeControl.card = try? HomeSecureCommand.make(act, for: thing) }
        })
    }

    private static func title(_ act: HomeSecureAct) -> String {
        switch act {
        case .lock: "Lock"
        case .unlock: "Unlock"
        case .close: "Close"
        case .open: "Open"
        case .armHome: "Set, someone home"
        case .armAway: "Set, everyone out"
        case .disarm: "Turn off"
        }
    }

    private struct Choice {
        let title: String
        let run: @MainActor () -> Void
    }

    /// Side by side where they fit, and one under another at the largest text.
    private func choices(_ all: [Choice]) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { row(all) }
            VStack(alignment: .leading, spacing: 10) { row(all) }
        }
        // A figure on its way comes first, or it could undo what is tapped after it.
        .disabled(wanted != nil)
    }

    private func row(_ all: [Choice]) -> some View {
        ForEach(Array(all.enumerated()), id: \.offset) { _, choice in
            Button(choice.title, action: choice.run)
                .buttonStyle(.bordered)
                .accessibilityLabel("\(choice.title), \(thing.name)")
        }
    }

    @ViewBuilder private func slider(_ title: String, from least: Double, value: Int?, named name: String, _ act: @escaping (Int) -> HomeAct) -> some View {
        if thing.can.contains(name) {
            let now = dragged ?? wanted ?? Double(value ?? Int(least))
            VStack(alignment: .leading, spacing: 2) {
                Text("\(title), \(dragged == nil && wanted != nil ? "asking for " : "")\(Int(now))%").font(.subheadline).accessibilityHidden(true)
                Slider(value: Binding(get: { min(100, max(least, now)) }, set: { dragged = $0 }), in: least...100, step: 1) { dragging in
                    guard !dragging, let figure = dragged else { return }
                    model.setAtHome(act(Int(figure)), on: thing)
                    // From here it shows what was asked for, then what the home says it is.
                    dragged = nil
                }
                .accessibilityLabel("\(title) of \(thing.name)")
            }
        }
    }
}

/// A lock, a garage door or the alarm: the exact thing by name, one button, then Face ID.
private struct HomeSecureCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let command: HomeSecureCommand
    @State private var working = false
    @State private var note: HomeNote?
    /// It was still moving when the home answered. Closing this card stops the looking.
    @State private var watching: HomeWatch?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(command.words).font(.title2.bold()).fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    if let note { NoticeRow(note.words, kind: note.failed ? .problem : .done) }
                    if let watching { NoticeRow(watching.words) }
                    if watching == nil, note?.failed != false {
                        Button(working ? "Asking your home" : command.words, role: command.act.opensUp ? .destructive : nil) { go() }
                            .disabled(working)
                            .accessibilityIdentifier("home-secure-yes")
                    }
                } footer: {
                    FooterText("Face ID or Touch ID is asked for every time. Your passcode can't stand in for it.")
                }
                .lookRows()
            }
            .navigationTitle("Check first")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(note?.failed == false ? "Done" : "Cancel") { dismiss() } }
            }
            .lookPage()
        }
        .presentationDetents([.medium, .large])
        .task(id: watching) {
            guard let watch = watching else { return }
            let ended = await model.watchHome(watch)
            guard !Task.isCancelled else { return }
            note = ended
            watching = nil
        }
    }

    private func go() {
        working = true
        note = nil
        Task {
            do {
                note = HomeNote(words: try await model.changeSecurely(command), failed: false)
            } catch let moving as HomeStillMoving {
                watching = moving.watch
            } catch {
                note = HomeNote(words: AppModel.homeWords(error), failed: true)
            }
            working = false
        }
    }
}

/// The automations made on this phone, a few ideas, and making one.
struct HomeAutomationsView: View {
    @Environment(AppModel.self) private var model
    @State private var making = false
    @State private var chosen: HomeAutomation?
    @State private var deleting: HomeAutomation?

    var body: some View {
        let session = model.homeControl
        Form {
            if let home = session.home, home.on {
                Section {
                    if let note = session.note, note.failed { NoticeRow(note.words, kind: .problem) }
                    if (session.automations ?? []).isEmpty {
                        Text(session.automations == nil ? "Asking your home." : "None yet.").foregroundStyle(Brand.inkMuted)
                    }
                    ForEach(session.automations ?? []) { automation in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(automation.sentence(in: home)).fixedSize(horizontal: false, vertical: true)
                            Toggle("Running", isOn: Binding(get: { !automation.paused },
                                                            set: { on in Task { await model.pauseAutomation(automation, !on) } }))
                            Button("Delete", role: .destructive) { deleting = automation }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Delete: \(automation.sentence(in: home))")
                        }
                    }
                } header: {
                    SectionHeader("Made on this phone")
                } footer: {
                    FooterText("Your home runs these by itself, with Inglenook closed. Never a lock, the garage or the alarm.")
                }
                .lookRows()

                let ideas = HomeAutomation.ideas(in: home, besides: session.automations ?? [])
                Section {
                    Button("Make one") { making = true }
                    ForEach(ideas) { idea in
                        Button { chosen = idea } label: {
                            Text(idea.sentence(in: home)).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                } header: {
                    SectionHeader(ideas.isEmpty ? "New" : "New, with some ideas")
                } footer: {
                    FooterText("Nothing is added until you have read what it will do and said yes.")
                }
                .lookRows()
            } else {
                Section {
                    NoticeRow(session.problem ?? (model.vault.homeControlOn ? "Asking your home." : "Control of your home is off on this phone."))
                }
                .lookRows()
            }
        }
        .pushedTitle("Automations")
        .lookPage()
        .task {
            if await model.readHome(within: 10 * 60) != nil { await model.readAutomations() }
        }
        .sheet(isPresented: $making) { HomeAutomationMaker().talksInFront() }
        .sheet(item: $chosen) { HomeAutomationCard(automation: $0).talksInFront() }
        .confirmationDialog("Delete this automation?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { automation in
            Button("Delete", role: .destructive) { Task { await model.deleteAutomation(automation) } }
        } message: { _ in
            Text("Your home stops running it. It can't be brought back.")
        }
    }
}

/// One automation on a card: all of what it will do, then a yes.
private struct HomeAutomationCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let automation: HomeAutomation

    var body: some View {
        NavigationStack {
            Form { HomeAutomationYes(automation: automation) { dismiss() } }
                .navigationTitle("Add this?")
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
                .lookPage()
        }
        .presentationDetents([.medium, .large])
    }
}

private struct HomeAutomationYes: View {
    @Environment(AppModel.self) private var model
    let automation: HomeAutomation
    let done: () -> Void
    @State private var working = false
    @State private var problem: String?

    var body: some View {
        Section {
            if let home = model.homeControl.home { Text(automation.sentence(in: home)).fixedSize(horizontal: false, vertical: true) }
            if let problem { NoticeRow(problem, kind: .problem) }
            Button(working ? "Asking your home" : "Add it") {
                working = true
                Task {
                    do {
                        _ = try await model.addAutomation(automation)
                        done()
                    } catch {
                        problem = AppModel.homeWords(error)
                    }
                    working = false
                }
            }
            .disabled(working)
            .accessibilityIdentifier("home-automation-yes")
        } header: {
            SectionHeader("What it will do")
        } footer: {
            FooterText("This is all of it. You can pause or delete it here at any time.")
        }
        .lookRows()
    }
}

/// Making one from the fixed list of things to wait for and changes to make.
private struct HomeAutomationMaker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var type = HomeTrigger.Kind.time
    @State private var time = Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var sun = "sunset"
    @State private var minutes = 0
    @State private var home = "last_out"
    @State private var days = 0
    @State private var thingID = ""
    @State private var act = ""
    @State private var figure = 50.0

    var body: some View {
        NavigationStack {
            Form {
                when
                what
                switch made {
                case .success(let automation): HomeAutomationYes(automation: automation) { dismiss() }
                case .failure(let refusal): Section { NoticeRow(refusal.message) }.lookRows()
                }
            }
            .navigationTitle("Make an automation")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .lookPage()
        }
    }

    private var when: some View {
        let offered = model.homeControl.home?.triggers ?? []
        return Section {
            Picker("Wait for", selection: $type) {
                ForEach(HomeTrigger.Kind.allCases.filter { offered.contains($0.rawValue) }, id: \.self) { kind in
                    Text(kind == .time ? "A time" : kind == .sun ? "Sunset or sunrise" : "Someone coming or going").tag(kind)
                }
            }
            switch type {
            case .time:
                DatePicker("Time", selection: $time, displayedComponents: .hourAndMinute)
            case .sun:
                Picker("Which", selection: $sun) {
                    Text("Sunset").tag("sunset")
                    Text("Sunrise").tag("sunrise")
                }
                Stepper(minutes == 0 ? "At that moment" : "\(abs(minutes)) minutes \(minutes < 0 ? "before" : "after")", value: $minutes, in: -120...120, step: 15)
            case .home:
                Picker("When", selection: $home) {
                    Text("The first person gets home").tag("first_in")
                    Text("The last person leaves").tag("last_out")
                }
            }
            if type != .home {
                Picker("Days", selection: $days) {
                    Text("Every day").tag(0)
                    Text("Weekdays").tag(1)
                    Text("Saturday and Sunday").tag(2)
                }
            }
        } header: {
            SectionHeader("When")
        }
        .lookRows()
    }

    /// Nothing that needs Face ID is in the list.
    private var choices: [HomeThing] {
        (model.homeControl.home?.things ?? []).filter { !$0.kind.isSecure }.sorted { $0.name < $1.name }
    }

    private var thing: HomeThing? { choices.first { $0.id == thingID } }

    private var what: some View {
        Section {
            Picker("Change", selection: $thingID) {
                Text("Choose").tag("")
                ForEach(choices) { Text($0.name).tag($0.id) }
            }
            .onChange(of: thingID) { _, _ in act = "" }
            if let thing {
                Picker("To", selection: $act) {
                    Text("Choose").tag("")
                    ForEach(Self.acts(thing), id: \.name) { Text($0.title).tag($0.name) }
                }
                if act == "brightness" || act == "position" {
                    Stepper("\(Int(figure))%", value: $figure, in: 5...100, step: 5)
                } else if act == "temperature", let limits = thing.limits, limits.min < limits.max {
                    Stepper("\(held(limits).formatted(.number.precision(.fractionLength(0...1)))) degrees",
                            value: Binding(get: { held(limits) }, set: { figure = $0 }), in: limits.min...limits.max, step: max(0.1, limits.step))
                }
            }
        } header: {
            SectionHeader("What")
        }
        .lookRows()
    }

    private func held(_ limits: HomeLimits) -> Double { min(max(figure == 50 ? 20 : figure, limits.min), max(limits.min, limits.max)) }

    private static func acts(_ thing: HomeThing) -> [(name: String, title: String)] {
        let all: [(String, String)] = [
            ("on", "On"), ("off", "Off"), ("brightness", "A brightness"), ("play", "Playing"), ("pause", "Paused"), ("temperature", "A temperature"),
            ("open", "Open"), ("close", "Closed"), ("position", "Part open"), ("start", "Started"),
        ]
        return all.filter { thing.can.contains($0.0) }.map { (name: $0.0, title: $0.1) }
    }

    private var made: Result<HomeAutomation, HomeRefusal> {
        guard let at = model.homeControl.home, let thing, let wanted = asked(of: thing) else {
            return .failure(HomeRefusal.choose)
        }
        let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
        let chosen = days == 1 ? ["mon", "tue", "wed", "thu", "fri"] : days == 2 ? ["sat", "sun"] : []
        let trigger: HomeTrigger = switch type {
        case .time: .time(hour: parts.hour ?? 0, minute: parts.minute ?? 0, days: chosen)
        case .sun: .sun(sun, offset: minutes, days: chosen)
        case .home: .home(home)
        }
        do {
            return .success(try HomeAutomation.make(when: trigger, do: [try HomeCommand.make(wanted, for: thing)], in: at))
        } catch {
            return .failure(error as? HomeRefusal ?? .choose)
        }
    }

    private func asked(of thing: HomeThing) -> HomeAct? {
        switch act {
        case "on": .on
        case "off": .off
        case "brightness": .brightness(Int(figure))
        case "play": .play
        case "pause": .pause
        case "temperature": thing.limits.map { .temperature(held($0)) }
        case "open": .open
        case "close": .close
        case "position": .position(Int(figure))
        case "start": .start
        default: nil
        }
    }
}
