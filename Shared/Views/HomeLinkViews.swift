import InglenookCore
import SwiftUI

// Settings, Home (29 Dec 2026): linking this phone to the family's own Home Assistant, choosing what its
// screen is sent, and seeing exactly what goes. Shown only while `HomeLink.isShown` says so, which a normal
// build doesn't.

/// The row in Settings.
struct HomeLinkSettingsSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section {
            NavigationLink {
                HomeLinkView()
            } label: {
                // Brass: it goes off this device (brand.md).
                SettingsRow(model.vault.homeLink == nil ? "Link this phone to your home" : "Your home", value: value,
                            systemImage: "house.and.flag", tint: Brand.brass)
            }
            if model.vault.homeControlOn {
                NavigationLink {
                    HomeControlView()
                } label: {
                    SettingsRow("Rooms", systemImage: "lightbulb", tint: Brand.brass)
                }
            }
            if model.vault.homeAbilitiesOn {
                NavigationLink {
                    HomeAbilitiesView()
                } label: {
                    SettingsRow("From your home", systemImage: "play.tv", tint: Brand.brass)
                }
            }
        } header: {
            SectionHeader("Home")
        }
        .lookRows()
    }

    private var value: String? {
        guard model.vault.homeLink != nil else { return nil }
        let waiting = model.homeLinkActivity.questions.count
        if waiting > 0 { return "\(waiting) waiting for you" }
        return model.vault.homeLinkOn ? "On" : "Paused"
    }
}

/// Linking, or what is sent once linked.
struct HomeLinkView: View {
    @Environment(AppModel.self) private var model
    @State private var typed = ""
    @State private var offer: HomeLinkOffer?
    @State private var phoneName = ""
    @State private var problem: String?
    @State private var done: String?
    @State private var working = false
    @State private var scanning = false
    @State private var confirmingUnlink = false

    var body: some View {
        Form {
            if let link = model.vault.homeLink {
                status(link)
                questions
                HomeControlSwitchSection()
                HomeAbilitiesSwitchSection()
                choices(link)
                exactly(link)
                unlink(link)
            } else if let offer {
                ask(offer)
            } else {
                start
            }
        }
        .scrollDismissesKeyboard(.immediately)
        .pushedTitle("Your home")
        .lookPage()
        .onAppear {
            if phoneName.isEmpty { phoneName = model.homeLinkPhoneName }
            #if DEBUG
            if typed.isEmpty { typed = HomeLinkSeed.offer }
            #endif
        }
        #if os(iOS)
        .sheet(isPresented: $scanning) { scanner }
        #endif
    }

    // MARK: Not linked

    @ViewBuilder private var start: some View {
        Section {
            Text("The screen at home can show your week. This phone sends it only what you choose, straight to your home.")
                .fixedSize(horizontal: false, vertical: true)
            if let done { NoticeRow(done, kind: .done) }
        }
        .lookRows()

        Section {
            #if os(iOS)
            if BarcodeScanner.canScan {
                Button("Scan the code") {
                    forgetNotes()
                    scanning = true
                }
            }
            #endif
            TextField("Paste the code", text: $typed, axis: .vertical)
                .lineLimit(1...4)
                .plainInput()
                .accessibilityLabel("The code from your home")
                .accessibilityIdentifier("home-link-code")
            Button("Use this code") { read(typed) }
                .disabled(typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            if let problem { NoticeRow(problem, kind: .problem) }
        } header: {
            SectionHeader("Link this phone to your home")
        } footer: {
            FooterText("In Home Assistant, choose Link a phone. It shows a code that works once, for 5 minutes. Nothing goes until you have seen whose home it is and said yes.")
        }
        .lookRows()
    }

    @ViewBuilder private func ask(_ offer: HomeLinkOffer) -> some View {
        Section {
            ValueRow("Home", value: offer.name)
            AddressRow("Address", address: offer.address)
            if let away = offer.away { AddressRow("Away from home", address: away) }
            TextField("This phone's name", text: $phoneName)
                .accessibilityLabel("This phone's name")
            if let problem { NoticeRow(problem, kind: .problem) }
            Button(working ? "Linking" : "Link to \(offer.name)") { link(offer) }
                .disabled(working)
                .accessibilityIdentifier("home-link-yes")
            Button("Not this one", role: .cancel) {
                self.offer = nil
                forgetNotes()
            }
            .disabled(working)
        } header: {
            SectionHeader("Is this your home?")
        } footer: {
            FooterText("Linking sends the code, this phone's name and a new key\(offer.away == nil ? "" : ", to the first address or, if that doesn't answer, over your Tailscale to the second"). You choose what else goes next: it all starts off, and so does controlling anything at home.")
        }
        .lookRows()
    }

    private func read(_ text: String) {
        forgetNotes()
        do {
            offer = try HomeLinkOffer.read(text)
        } catch let refused as HomeLinkOffer.Problem {
            problem = refused.message
        } catch {
            problem = HomeLinkOffer.Problem.notACode.message
        }
    }

    private func link(_ offer: HomeLinkOffer) {
        working = true
        forgetNotes()
        Task {
            problem = await model.linkHome(offer, phoneName: phoneName)
            working = false
            if problem == nil {
                self.offer = nil
                typed = ""
            }
        }
    }

    private func forgetNotes() {
        problem = nil
        done = nil
    }

    #if os(iOS)
    private var scanner: some View {
        NavigationStack {
            BarcodeScanner(reads: .homeCode) { text in
                scanning = false
                read(text)
            }
            .ignoresSafeArea(edges: .bottom)
            .safeAreaInset(edge: .bottom) {
                Text("Hold the code in view. It is read on this device, and no picture is kept.")
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .padding()
                    .frame(maxWidth: .infinity)
                    .background(.regularMaterial)
            }
            .navigationTitle("Scan the code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { scanning = false }
                }
            }
        }
    }
    #endif

    // MARK: Linked

    private func status(_ link: HomeLinkState) -> some View {
        let activity = model.homeLinkActivity
        return Section {
            ValueRow("Linked to", value: link.name)
            if link.mayWaitForYes(now: Date()) { NoticeRow(link.waitingWords) }
            AddressRow("Address", address: link.address)
            if let away = link.away { AddressRow("Away from home", address: away) }
            ValueRow("Last sent", value: link.lastSent.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "Not yet")
            Toggle("Keep it up to date", isOn: Binding(
                get: { model.vault.homeLinkOn },
                set: { on in Task { await model.setGrant(Grant(access: on ? .readWrite : .off), for: .homeLink) } }))
            if let problem = activity.problem {
                NoticeRow(problem, kind: .warning)
            } else if link.isRefused {
                NoticeRow(HomeLinkRefusal(code: .notLinked).message, kind: .warning)
            } else if activity.isAway {
                NoticeRow("Your home wasn't in reach last time. Inglenook tries again when you're back and it's open.")
            }
            if !activity.tickedLast.isEmpty {
                NoticeRow("Ticked off at home: \(activity.tickedLast.joined(separator: ", ")).", kind: .done)
            }
            Button(activity.busy ? "Sending" : "Send now") { Task { await model.syncHomeLinkNow() } }
                .disabled(activity.busy || !model.vault.homeLinkOn)
        } header: {
            SectionHeader("This link")
        } footer: {
            FooterText("It goes while Inglenook is open and unlocked, when something has changed. \(link.away == nil ? "It waits while you're out." : "While you're out it goes over your Tailscale, if that's connected.") Each send is in the Sent log.")
        }
        .lookRows()
    }

    @ViewBuilder private var questions: some View {
        let activity = model.homeLinkActivity
        if !activity.questions.isEmpty {
            Section {
                ForEach(activity.questions) { question in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(question.what == .add ? "Add \(question.text) to the shopping list?" : "Put \(question.text) back on the shopping list?")
                            .fixedSize(horizontal: false, vertical: true)
                        Button(question.what == .add ? "Add it" : "Put it back") { model.answerHome(question, yes: true) }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(question.what == .add ? "Add \(question.text)" : "Put \(question.text) back")
                        Button("No thanks") { model.answerHome(question, yes: false) }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("No thanks to \(question.text)")
                    }
                }
            } header: {
                SectionHeader("Asked for at home")
            } footer: {
                FooterText("What is ticked off at home is ticked here too. Anything else waits for you.")
            }
            .lookRows()
        }
    }

    @ViewBuilder private func choices(_ link: HomeLinkState) -> some View {
        let calendars = model.homeLinkCalendars
        Section {
            if !model.vault.policy.allows(.read, on: .calendar) {
                SourceSettingsLink(id: .calendar) { Text("Switch Calendars on to send any") }
            } else if calendars.isEmpty {
                Text("No calendars to show.").foregroundStyle(Brand.inkMuted)
            }
            ForEach(calendars) { item in
                Toggle(isOn: Binding(get: { link.choices.calendars.contains(item.id) },
                                     set: { on in model.chooseForHome { $0.setCalendar(item.id, on: on) } })) {
                    VStack(alignment: .leading) {
                        Text(item.title)
                        Text(item.account).font(.footnote).foregroundStyle(Brand.inkMuted)
                    }
                }
            }
        } header: {
            SectionHeader("Calendars to send")
        } footer: {
            FooterText("The next 7 days: each event's title, times and whose it is. A calendar marked Only me isn't offered.")
        }
        .lookRows()

        Section {
            Toggle("Meals", isOn: Binding(get: { link.choices.meals }, set: { on in model.chooseForHome { $0.meals = on } }))
            Toggle("Chores", isOn: Binding(get: { link.choices.chores }, set: { on in model.chooseForHome { $0.chores = on } }))
            if link.choices.chores {
                if !model.remindersOn {
                    SourceSettingsLink(id: .reminders) { Text("Switch Reminders on to send chores") }
                } else if !model.canWriteReminders {
                    SourceSettingsLink(id: .reminders) {
                        Text(model.homeLinkActivity.heldChores > 0
                             ? "Set Reminders to Read and write, so what was ticked at home is ticked here"
                             : "Set Reminders to Read and write to have chores ticked at home ticked here")
                    }
                }
            }
            Toggle("Shopping list", isOn: Binding(get: { link.choices.shopping }, set: { on in model.chooseForHome { $0.shopping = on } }))
        } header: {
            SectionHeader("What else to send")
        } footer: {
            FooterText("A meal goes as its title, with the earlier dish it uses up if there is one. Never sent: a trip away or anything overnight, since that says when the house is empty, anything Only me, notes, places, guests, gifts, money, health and allergies. If you share steps with another adult, your home passes them on sealed and can't read them. No AI sees any of this.")
        }
        .lookRows()
    }

    private func exactly(_ link: HomeLinkState) -> some View {
        Section {
            NavigationLink("See exactly what goes") { HomeLinkNextView() }
        }
        .lookRows()
    }

    private func unlink(_ link: HomeLinkState) -> some View {
        Section {
            Button(working ? "Unlinking" : "Unlink this phone", role: .destructive) { confirmingUnlink = true }
                .disabled(working)
        } footer: {
            FooterText("Your home deletes what this phone sent and any automations made here, if it's in reach. Inglenook deletes the keys here either way.")
        }
        .lookRows()
        .confirmationDialog("Unlink from \(link.name)?", isPresented: $confirmingUnlink, titleVisibility: .visible) {
            Button("Unlink", role: .destructive) {
                working = true
                Task {
                    done = await model.unlinkHome()
                    working = false
                }
            }
        } message: {
            Text("To link again you need a new code from Home Assistant.")
        }
    }
}

/// See exactly what goes: the next message, worked out now and not sent.
struct HomeLinkNextView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            if let next = model.homeLinkNext {
                let fridge = next.fridge
                Section {
                    if fridge.parts.isEmpty {
                        NoticeRow("You haven't chosen anything to send yet.")
                    } else if next.isDue {
                        NoticeRow("This is what goes next. Nothing else does.")
                    } else {
                        NoticeRow("Your home has all of this already. This is what it would be sent now.")
                    }
                    if next.leftOut > 0 {
                        NoticeRow(next.leftOut == 1 ? "1 event is left out, because it may be a trip away."
                                  : "\(next.leftOut) events are left out, because they may be trips away.")
                    }
                }
                .lookRows()
                events(fridge)
                meals(fridge)
                changes(fridge)
                if !fridge.parts.isEmpty {
                    Section {
                        Text(next.readable())
                            .font(.footnote.monospaced())
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    } header: {
                        SectionHeader("Word for word")
                    } footer: {
                        FooterText("The whole message, before it is sealed so that only your home can open it. The long codes stand for an event or a chore, and mean nothing anywhere else.")
                    }
                    .lookRows()
                }
            } else {
                Section { NoticeRow("This phone isn't linked to a home.") }.lookRows()
            }
        }
        .pushedTitle("Exactly what goes")
        .lookPage()
    }

    @ViewBuilder private func events(_ fridge: HomeLinkFridge) -> some View {
        if fridge.parts.contains(.events) {
            Section {
                if fridge.events.isEmpty { nothing("No events in the next 7 days.") }
                ForEach(fridge.events) { event in
                    row(event.title, HomeLinkFridge.when(event, calendar: .current) + (event.who.isEmpty ? "" : ", for " + event.who.joined(separator: " and ")))
                }
            } header: {
                SectionHeader("Events")
            }
            .lookRows()
        }
    }

    @ViewBuilder private func meals(_ fridge: HomeLinkFridge) -> some View {
        if fridge.parts.contains(.meals) {
            Section {
                if fridge.meals.isEmpty { nothing("No meals planned in the next 7 days.") }
                ForEach(Array(fridge.meals.enumerated()), id: \.offset) { _, meal in
                    row(meal.title, "\(MealSlot(rawValue: meal.slot)?.label ?? meal.slot), \(HomeLinkFridge.dayText(meal.day, calendar: .current))"
                        + (meal.uses.map { ", uses \($0)" } ?? ""))
                }
            } header: {
                SectionHeader("Meals")
            }
            .lookRows()
        }
    }

    @ViewBuilder private func changes(_ fridge: HomeLinkFridge) -> some View {
        if fridge.parts.contains(.chores) {
            Section {
                if fridge.chores.isEmpty { nothing("No changes since your home last answered.") }
                ForEach(fridge.chores) { chore in
                    if let title = chore.title {
                        row(title, Self.about(chore))
                    } else {
                        row("A chore that has gone", "Your home takes it off")
                    }
                }
            } header: {
                SectionHeader("Chores")
            }
            .lookRows()
        }
        if fridge.parts.contains(.shopping) {
            Section {
                if fridge.shopping.isEmpty { nothing("No changes since your home last answered.") }
                ForEach(fridge.shopping) { line in
                    row(line.text ?? line.id, line.gone == true ? "No longer on the list" : line.done == true ? "Ticked off" : "To buy")
                }
            } header: {
                SectionHeader("Shopping")
            }
            .lookRows()
        }
    }

    /// "For Percy, due Wed 30 Dec".
    private static func about(_ chore: HomeLinkFridge.Chore) -> String {
        let due = chore.due.map { "due " + HomeLinkFridge.dayText($0, calendar: .current) } ?? "no date"
        guard let who = chore.who else { return due.prefix(1).uppercased() + due.dropFirst() }
        return "For \(who), \(due)"
    }

    private func row(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).fixedSize(horizontal: false, vertical: true)
            if !detail.isEmpty {
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(Brand.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func nothing(_ words: String) -> some View {
        Text(words).foregroundStyle(Brand.inkMuted)
    }
}

/// In What Inglenook knows (rule 6).
struct HomeLinkKnownSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let link = model.vault.homeLink {
            Section {
                NavigationLink { HomeLinkView() } label: { ValueRow("Linked to", value: link.name) }
                ValueRow("Since", value: link.linkedAt.formatted(date: .abbreviated, time: .omitted))
                if link.spoken.isOn || !link.spoken.lines.isEmpty {
                    NavigationLink { SpokenAtHomeView() } label: { ValueRow("Spoken at home", value: "\(link.spoken.lines.count)") }
                }
            } header: {
                SectionHeader("Your home")
            } footer: {
                FooterText("The home's address, or its two, and its keys, this phone's own keys for it, what you chose to send, and which shopping lines and chores it has been sent, as names of foods and codes. If you switched it on, also what was asked aloud at home and its answers, with the room and the time, for as long as you chose. On this phone only: no copy carries it, and no AI sees it. Unlink there deletes it all.")
            }
            .lookRows()
        }
    }
}
