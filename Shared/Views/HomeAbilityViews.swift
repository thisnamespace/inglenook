import InglenookCore
import SwiftUI

// Settings, Home, From your home (30 Dec 2026): what the family's own home can do through the services it holds, each with
// a card that says what it does and a switch of its own. One way to show any answer, for a screen and for a turn in the
// conversation, with nothing here for any one service.

/// In Settings, Home, under the link. Off until somebody switches it on.
struct HomeAbilitiesSwitchSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let on = model.vault.homeAbilitiesOn
        Section {
            if model.vault.profiles.ownerProfile == nil {
                NoticeRow("Say which one is you, to use this.")
                WhoYouAreRows()
            } else {
                NavigationLink { HomeAbilitiesView() } label: { ValueRow("From your home", value: on ? "On" : "Off") }
                    .accessibilityIdentifier("from-your-home")
            }
        } footer: {
            FooterText("What to watch, what's coming up, downloads, photos and whatever else your home offers this phone. Your home holds the services, and Inglenook only asks it.")
        }
        .lookRows()
    }
}

struct HomeAbilitiesView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let session = model.homeAbilitySession, isAdult = model.vault.homeAbilityPhone == .adult
        Form {
            theSwitch(isAdult)
            if model.vault.homeAbilitiesOn {
                status(session)
                if let list = session.list { menu(list, isAdult) }
                if isAdult {
                    if session.list?.people.isEmpty == false { who }
                    HomeLogosSection()
                }
            }
        }
        .pushedTitle("From your home")
        .lookPage()
        .task { if session.list == nil { await model.readAbilities() } }
        .refreshable { await model.readAbilities() }
    }

    private func theSwitch(_ isAdult: Bool) -> some View {
        let policy = model.vault.policy
        return Section {
            Toggle("Ask your home for things", isOn: Binding(
                get: { model.vault.homeAbilitiesOn },
                set: { on in Task { await model.setHomeAbilities(on ? .read : .off) } }))
                .accessibilityIdentifier("home-abilities-on")
            if model.vault.homeAbilitiesOn, isAdult {
                Toggle("Let it change things", isOn: Binding(
                    get: { policy.allows(.write, on: .homeAbilities) },
                    set: { on in Task { await model.setHomeAbilities(on ? .readWrite : .read) } }))
                Picker("Cloud AI may see", selection: Binding(
                    get: { policy.grant(for: .homeAbilities).cloudVisibility },
                    set: { level in
                        var grant = policy.grant(for: .homeAbilities)
                        grant.cloudVisibility = level
                        Task { await model.setGrant(grant, for: .homeAbilities) }
                    })) {
                    ForEach(ConnectorManifest.manifest(for: .homeAbilities).cloudVisibilityChoices, id: \.self) { level in
                        Text(ConnectorManifest.manifest(for: .homeAbilities).label(for: level)).tag(level)
                    }
                }
                .tint(Brand.inkMuted)
            }
        } footer: {
            FooterText(isAdult
                ? "Each thing starts off, and a change waits for your tap. An answer shows and then goes: no AI off this phone ever sees one. Only facts you keep can be told to Claude, ChatGPT or Gemini, on your own key and if you choose it here, and never one from a photo."
                : "On a child's phone your home can only help choose something to watch that suits their age. A grown-up needs to switch it on.")
        }
        .lookRows()
    }

    @ViewBuilder private func status(_ session: HomeAbilitySession) -> some View {
        Section {
            if !session.turnedOff.isEmpty {
                NoticeRow("Switched off, because what your home does for it has changed: \(session.turnedOff.formatted()). Read it again below.", kind: .warning)
            }
            if let problem = session.problem {
                NoticeRow(problem, kind: .warning)
            } else if session.list == nil {
                NoticeRow("Asking your home.")
            }
            Button(session.reading ? "Asking your home" : "Look again") { Task { await model.readAbilities() } }
                .disabled(session.reading)
        } footer: {
            FooterText("You can type or say it in the conversation too, such as \u{201C}what shall we watch\u{201D}.")
        }
        .lookRows()
    }

    @ViewBuilder private func menu(_ list: HomeAbilities, _ isAdult: Bool) -> some View {
        let groups = list.bySort.compactMap { group -> HomeAbilities.Group? in
            let some = group.abilities.filter { isAdult || HomeAbilityRules.isForAChild($0) }
            return some.isEmpty ? nil : HomeAbilities.Group(sort: group.sort, abilities: some)
        }
        let photos = isAdult ? HomePhotos.offered(in: list) : []
        if groups.isEmpty, photos.isEmpty {
            Section {
                EmptyState(title: "Nothing here yet", systemImage: "house", message: "Someone who looks after your home chooses what this phone may ask it, in Home Assistant.")
            }
            .lookRows()
        }
        if !photos.isEmpty {
            Section {
                NavigationLink { HomePhotosView() } label: { ValueRow("Photos at home", value: model.photosAtHomeOn ? "On" : "Off") }
                    .accessibilityIdentifier("photos-at-home")
            } header: {
                SectionHeader(HomeSort.photos.name)
            }
            .lookRows()
        }
        ForEach(groups) { group in
            Section {
                ForEach(group.abilities) { ability in
                    NavigationLink { HomeAbilityView(abilityID: ability.id) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(ability.name)
                            Text(model.vault.homeAbilities.isOn(ability) ? "On" : "Off").font(.footnote).foregroundStyle(Brand.inkMuted)
                        }
                    }
                }
            } header: {
                SectionHeader(group.sort.name)
            } footer: {
                if !group.sort.isKnown { FooterText("Inglenook doesn't know this sort of thing, so it learns nothing from it unless you say so.") }
            }
            .lookRows()
        }
        if list.leftOut > 0 {
            Section { NoticeRow(list.leftOut == 1 ? "One thing isn't listed: it needs a newer Inglenook, or it's about a lock, a gate, an alarm or a camera." : "\(list.leftOut) things aren't listed: they need a newer Inglenook, or are about a lock, a gate, an alarm or a camera.") }
                .lookRows()
        }
    }

    private var who: some View {
        Section {
            NavigationLink("Who is who at home") { HomePeopleView() }
        } footer: {
            FooterText("Nothing is shown that somebody watched until you've said whose it is. You see your own and the children's, and never another adult's.")
        }
        .lookRows()
    }
}

/// Which of the family each of the home's profiles is.
struct HomePeopleView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let people = model.homeAbilitySession.list?.people ?? []
        Form {
            Section {
                if people.isEmpty { NoticeRow("Your home hasn't said whose profiles it has.") }
                ForEach(people) { person in
                    Picker(person.name, selection: Binding(
                        get: { model.vault.homeAbilities.people[person.id] },
                        set: { chosen in model.update { $0.homeAbilities.match(person.id, to: chosen) } })) {
                        Text("Not said").tag(UUID?.none)
                        ForEach(model.vault.profiles.people) { Text($0.name).tag(UUID?.some($0.id)) }
                    }
                }
            } footer: {
                FooterText("The names are the ones on the services your home holds. What you choose stays on this phone.")
            }
            .lookRows()
        }
        .pushedTitle("Who is who at home")
        .lookPage()
        .task { if model.homeAbilitySession.list == nil { await model.readAbilities() } }
    }
}

/// The card for one thing the home can do: exactly what it is, the switch, and trying it.
struct HomeAbilityView: View {
    @Environment(AppModel.self) private var model
    let abilityID: String
    /// What it is asked with here.
    @State private var values: HomeValues = [:]
    @State private var turn = UUID()

    var body: some View {
        let session = model.homeAbilitySession
        let ability = session.list?.ability(abilityID) ?? model.vault.homeAbilities.on.first { $0.id == abilityID }
        Form {
            if let ability {
                card(ability)
                if model.vault.homeAbilities.isOn(ability) {
                    HomeAskSection(ability: ability, values: $values, turn: turn)
                    if session.turns[turn] != nil { Section { HomeTurnRows(turnID: turn) }.lookRows() }
                }
            } else {
                Section { NoticeRow("Your home can't do that any more.") }.lookRows()
            }
        }
        .pushedTitle(ability?.name ?? "From your home")
        .lookPage()
        .task { if session.list == nil { await model.readAbilities() } }
        .onDisappear { session.close(turn) }
    }

    private func card(_ ability: HomeAbility) -> some View {
        let book = model.vault.homeAbilities, waits = HomeAbilityRules.alwaysWaits(ability)
        return Section {
            Text(ability.about).fixedSize(horizontal: false, vertical: true)
            NoticeRow(ability.changes ? "It changes something at home." + (ability.undoes ? " You can take it back." : " It can't be taken back from here.") : "It only looks. It changes nothing.")
            if !ability.needs.isEmpty {
                NoticeRow("Your home is told: \(ability.needs.map { $0.name.lowercased() }.formatted()). Never who is asking.")
            }
            HomeSayingsRow(abilities: [ability])
            Toggle(book.isOn(ability) ? "On" : "Yes, switch this on", isOn: Binding(get: { book.isOn(ability) }, set: { model.setAbility($0, ability) }))
                .accessibilityLabel("\(ability.name), on")
                .accessibilityIdentifier("home-ability-yes")
            if ability.changes, book.isOn(ability), model.vault.homeAbilityPhone == .adult {
                if waits {
                    NoticeRow("It waits for your tap each time.")
                } else {
                    Toggle("Let it go without a tap", isOn: Binding(
                        get: { book.goesByItself(ability) },
                        set: { on in model.update { $0.homeAbilities.setGoesByItself(on, ability) } }))
                }
            }
        } header: {
            SectionHeader("What it does")
        } footer: {
            FooterText("In your home's own words. If any of this changes, it goes off here until you've read it again.")
        }
        .lookRows()
    }
}

/// What can be said in the conversation for what is on a card, all of it, before anybody says yes.
struct HomeSayingsRow: View {
    let abilities: [HomeAbility]

    var body: some View {
        let sayings = abilities.flatMap(\.sayings)
        if !sayings.isEmpty {
            NoticeRow("In the conversation, it answers to its name and to: \(sayings.map { "\u{201C}\($0)\u{201D}" }.joined(separator: ", ")).")
        }
    }
}

/// What one needs, to choose or type, and the button that asks.
private struct HomeAskSection: View {
    @Environment(AppModel.self) private var model
    let ability: HomeAbility
    @Binding var values: HomeValues
    let turn: UUID

    var body: some View {
        let asking = model.homeAbilitySession.turns[turn]?.isAsking == true
        Section {
            ForEach(ability.needs.filter { $0.kind != .thing }) { need in field(need) }
            if ability.needs.contains(where: { $0.kind == .thing && $0.must }) {
                NoticeRow("This is for something in one of your home's answers, so choose it there.")
            } else {
                Button(asking ? "Asking your home" : ability.changes ? "See what will happen" : "Ask your home") {
                    Task { await model.runAbility(ability, values, turn: turn) }
                }
                .disabled(asking)
                .accessibilityIdentifier("home-ability-ask")
            }
        } header: {
            SectionHeader("Try it")
        }
        .lookRows()
    }

    private func text(_ need: HomeNeed) -> Binding<String> {
        Binding(get: { values[need.id] ?? "" }, set: { values[need.id] = $0.isEmpty ? nil : $0 })
    }

    @ViewBuilder private func field(_ need: HomeNeed) -> some View {
        switch need.kind {
        case .words:
            TextField(need.name, text: text(need), axis: .vertical).lineLimit(1...3).accessibilityLabel(need.name)
        case .choice:
            Picker(need.name, selection: text(need)) {
                Text(need.must ? "Choose" : "Any").tag("")
                ForEach(need.choices) { Text($0.name).tag($0.id) }
            }
        case .day:
            HomeDayField(name: need.name, isNeeded: need.must, day: text(need))
        case .number, .minutes:
            HomeNumberField(need: need, value: text(need))
        case .age:
            if model.vault.homeAbilityPhone == .adult {
                HomeNumberField(need: need, value: Binding(get: { values[need.id] ?? String(model.homeAge) }, set: { values[need.id] = $0 }))
            }
        case .thing:
            EmptyView()
        }
    }
}

private struct HomeDayField: View {
    let name: String
    let isNeeded: Bool
    @Binding var day: String

    var body: some View {
        let calendar = Calendar.current
        if !isNeeded {
            Toggle("Choose a day: \(name.lowercased())", isOn: Binding(get: { !day.isEmpty }, set: { day = $0 ? MealDay.stamp(Date(), calendar: calendar) : "" }))
        }
        if isNeeded || !day.isEmpty {
            DatePicker(name, selection: Binding(get: { MealDay.date(day, calendar: calendar) ?? Date() }, set: { day = MealDay.stamp($0, calendar: calendar) }),
                       displayedComponents: .date)
                .onAppear { if day.isEmpty { day = MealDay.stamp(Date(), calendar: calendar) } }
        }
    }
}

private struct HomeNumberField: View {
    let need: HomeNeed
    @Binding var value: String

    var body: some View {
        let step = need.kind == .minutes ? 5 : 1
        if !need.must {
            Toggle("Choose: \(need.name.lowercased())", isOn: Binding(get: { !value.isEmpty }, set: { value = $0 ? String(start) : "" }))
        }
        if need.must || !value.isEmpty {
            Stepper(value: Binding(get: { Int(value) ?? start }, set: { value = String($0) }), in: need.least...need.most, step: step) {
                Text("\(need.name): \(Int(value) ?? start)\(need.kind == .minutes ? " minutes" : "")").fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityLabel(need.name)
            .onAppear { if value.isEmpty { value = String(start) } }
        }
    }

    private var start: Int { need.kind == .minutes ? min(max(90, need.least), need.most) : need.least }
}

// MARK: What came of it

/// Rows for one thing asked of the home: its answer, a change waiting for a tap, and anything worth keeping.
struct HomeTurnRows: View {
    @Environment(AppModel.self) private var model
    let turnID: UUID
    /// The conversation has already said the answer in words.
    var isInConversation = false

    var body: some View {
        if let turn = model.homeAbilitySession.turns[turnID] {
            if !isInConversation, let note = turn.note { NoticeRow(note.words, kind: note.failed ? .problem : .done) }
            if turn.needsMore, isInConversation { NavigationLink("Say more") { HomeAbilityView(abilityID: turn.ability.id) } }
            if let waiting = turn.waiting { card(waiting) }
            if turn.isAsking { NoticeRow("Asking your home.") }
            if let answer = turn.answer {
                ForEach(Array(answer.shapes.enumerated()), id: \.offset) { _, shape in
                    // A line by itself is in the words above already.
                    if !isInConversation || !shape.items.isEmpty { HomeShapeRows(shape: shape) }
                }
                if answer.next != nil {
                    Button("Show more") { Task { await model.moreOf(turnID) } }.disabled(turn.isAsking)
                }
                if !isInConversation {
                    if answer.shapes.isEmpty, turn.ability.changes == false { NoticeRow("Your home had nothing to show.") }
                    if let left = HomeAnswer.leftOutWords(turn.leftOut, child: model.vault.homeAbilityPhone == .child) { NoticeRow(left) }
                    if answer.isPartial { NoticeRow(HomeAbilityWords.newer) }
                }
            }
            if turn.made != nil {
                Button("Undo") { Task { await model.undoAbility(turnID) } }
                    .disabled(turn.isAsking)
                    .accessibilityIdentifier("home-ability-undo")
            }
            if let fact = turn.fact { HomeFactOffer(fact: fact) { model.answerFact(turnID, keep: $0) } }
            if let habit = turn.habit {
                VStack(alignment: .leading, spacing: 10) {
                    Text(habit).fixedSize(horizontal: false, vertical: true)
                    Button("Yes, tell me") { model.answerHabit(turnID, yes: true) }.buttonStyle(.bordered)
                    Button("No thanks") { model.answerHabit(turnID, yes: false) }.buttonStyle(.borderless)
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func card(_ waiting: HomeDo) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(waiting.sentence).fixedSize(horizontal: false, vertical: true)
            Button("Do it") { Task { await model.confirmAbility(turnID) } }
                .buttonStyle(.borderedProminent)
                .accessibilityLabel("Do it: \(waiting.sentence)")
                .accessibilityIdentifier("home-ability-do")
            Button("Not now") { model.homeAbilitySession.close(turnID) }.buttonStyle(.borderless)
        }
        .padding(.vertical, 4)
    }
}

/// A fact worked out on this phone, to keep or not.
struct HomeFactOffer: View {
    let fact: HomeFact
    let answer: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Keep this? \u{201C}\(fact.text).\u{201D}").fixedSize(horizontal: false, vertical: true)
            Text(fact.isFromPhotos ? "Kept on this phone, and never told to an AI off it." : "Kept on this phone, in What Inglenook knows.")
                .font(.footnote).foregroundStyle(Brand.inkMuted).fixedSize(horizontal: false, vertical: true)
            Button("Keep it") { answer(true) }.buttonStyle(.bordered).accessibilityIdentifier("home-fact-keep")
            Button("No thanks") { answer(false) }.buttonStyle(.borderless)
        }
        .padding(.vertical, 4)
    }
}

/// One part of an answer, whatever it is about.
struct HomeShapeRows: View {
    @Environment(AppModel.self) private var model
    let shape: HomeShape

    var body: some View {
        switch shape {
        case .line(let text):
            Text(text).fixedSize(horizontal: false, vertical: true)
        case .list(let title, let items):
            if let title { Text(title).font(.headline).fixedSize(horizontal: false, vertical: true) }
            if items.isEmpty { Text("Nothing just now.").foregroundStyle(Brand.inkMuted) }
            ForEach(items) { HomeItemRow(item: $0) }
        case .thing(let item):
            HomeItemRow(item: item, isLarge: true)
        case .question(let question):
            // The photos' own screen asks these. Anywhere else it is only a picture.
            HomeItemRow(item: question.photo, isLarge: true)
        case .figure(let figure):
            VStack(alignment: .leading, spacing: 2) {
                ValueRow(figure.name, value: figure.words)
                note(figure.note)
            }
        case .progress(let progress):
            VStack(alignment: .leading, spacing: 6) {
                ProgressView(value: Double(progress.done), total: 100) { Text(progress.name).fixedSize(horizontal: false, vertical: true) }
                note("\(progress.done)% done" + (progress.note.map { ". \($0)" } ?? ""))
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(progress.name), \(progress.done)% done" + (progress.note.map { ", \($0)" } ?? ""))
        case .week(let title, let days):
            if let title { Text(title).font(.headline).fixedSize(horizontal: false, vertical: true) }
            ForEach(days) { day in
                VStack(alignment: .leading, spacing: 4) {
                    Text(HomeLinkFridge.dayText(day.day, calendar: .current)).font(.subheadline.weight(.semibold))
                    if day.items.isEmpty { note("Nothing new") }
                    ForEach(day.items) { Text($0.title).fixedSize(horizontal: false, vertical: true) }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    @ViewBuilder private func note(_ text: String?) -> some View {
        if let text { Text(text).font(.footnote).foregroundStyle(Brand.inkMuted).fixedSize(horizontal: false, vertical: true) }
    }
}

/// One thing: its picture, if it came with one, its name and a line about it.
struct HomeItemRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let item: HomeItem
    var isLarge = false

    var body: some View {
        let image = model.homeAbilitySession.image(item.picture)
        // At the largest sizes the words need the whole width.
        let layout = isLarge || typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        layout {
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: isLarge ? .infinity : 64, maxHeight: isLarge ? 320 : 96)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                if !about.isEmpty { Text(about).font(.footnote).foregroundStyle(Brand.inkMuted) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private var title: String { item.type == "photo" ? HomePhotos.title(item, calendar: .current) : item.title.isEmpty ? "Picture" : item.title }

    private var about: String {
        [item.note, item.minutes.map { "\($0) minutes" }, item.age.map { $0 == 0 ? "For everyone" : "For \($0) and over" }].compactMap { $0 }.joined(separator: ". ")
    }
}

// MARK: Logos

/// Company logos collected from the home, and what that tells anybody.
struct HomeLogosSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let logos = model.vault.homeAbilities.logos, shelf = model.homeLogoShelf
        Section {
            Toggle("Company logos from your home", isOn: Binding(get: { logos.isOn }, set: { model.setHomeLogos($0) }))
                .accessibilityIdentifier("home-logos")
            if logos.isOn {
                if let problem = shelf.problem { NoticeRow(problem, kind: .warning) }
                if logos.lastAsked != nil {
                    NoticeRow(logos.words + (logos.isWaiting ? ". Your home is still getting the rest, so Inglenook asks again another day." : "."), kind: logos.isWaiting ? .note : .done)
                }
                Button(shelf.isAsking ? "Asking your home" : "Get them now") { Task { await model.collectHomeLogos(asked: true) } }
                    .disabled(shelf.isAsking)
            }
        } header: {
            SectionHeader("Logos")
        } footer: {
            FooterText("Your home gets the logos of the same list of well-known companies for every family, so it says nothing about where you spend. The companies see your home's internet address and not this phone's. Switching this off deletes them.")
        }
        .lookRows()
    }
}

// MARK: What Inglenook knows

/// What was learned from the home, what was said yes to, and a learning switch for each sort of thing.
struct HomeAbilitiesKnownSections: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.vault.homeLink != nil {
            let book = model.vault.homeAbilities
            Section {
                if book.facts.isEmpty { Text("Nothing yet").foregroundStyle(Brand.inkMuted) }
                ForEach(book.facts) { fact in
                    NavigationLink { HomeFactEditor(fact: fact) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(fact.text)
                            Text("\(fact.provenance). \(fact.at.formatted(date: .abbreviated, time: .omitted))").font(.footnote).foregroundStyle(Brand.inkMuted)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .onDelete { offsets in
                    let ids = offsets.map { book.facts[$0].id }
                    model.update { vault in for id in ids { vault.homeAbilities.forget(id) } }
                }
            } header: {
                SectionHeader("Learned from your home")
            } footer: {
                FooterText("Only facts you tapped to keep. Never what was watched, asked for or shown.")
            }
            .lookRows()

            Section {
                ForEach(book.sorts(with: model.homeAbilitySession.list?.list ?? []), id: \.self) { sort in
                    Picker(sort.name, selection: Binding(get: { book.learning(sort) }, set: { mode in model.update { $0.homeAbilities.setLearning(mode, sort) } })) {
                        ForEach([LearningMode.off, .askMe], id: \.self) { Text($0.label).tag($0) }
                    }
                }
            } header: {
                SectionHeader("Learning from your home")
            } footer: {
                FooterText("Ask me offers a fact, one at a time, and keeps it on your tap. To offer a routine it counts how many weeks running you asked for something at the same time, and forgets that when a week is missed.")
            }
            .lookRows()

            if !book.yeses.isEmpty || !book.people.isEmpty || !book.resting.isEmpty || book.logos.isOn {
                Section {
                    ForEach(book.yeses.sorted { $0.value.name < $1.value.name }, id: \.key) { id, yes in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(yes.name).fixedSize(horizontal: false, vertical: true)
                            Button("Switch off") { model.update { $0.homeAbilities.takeBack(id) } }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Switch off \(yes.name)")
                        }
                    }
                    if !book.people.isEmpty { ValueRow("Profiles matched", value: "\(book.people.count)") }
                    if !book.resting.isEmpty {
                        ValueRow("People not brought up", value: "\(book.resting.count)")
                        Button("Bring them up again") { model.update { $0.homeAbilities.endAllRest() } }
                    }
                    if book.logos.isOn { ValueRow("Company logos", value: "\(book.logos.count)") }
                } header: {
                    SectionHeader("What your home may be asked")
                } footer: {
                    FooterText("People not brought up are kept as your home's codes for them, never a name or why. If your home was told too, it goes on leaving them out until that's changed there.")
                }
                .lookRows()
            }
        }
    }
}

struct HomeFactEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let fact: HomeFact
    @State private var text: String

    init(fact: HomeFact) {
        self.fact = fact
        _text = State(initialValue: fact.text)
    }

    var body: some View {
        Form {
            Section {
                TextField("Fact", text: $text, axis: .vertical).lineLimit(1...5).accessibilityLabel("Fact")
                Button("Save") {
                    model.update { $0.homeAbilities.correct(fact.id, text) }
                    dismiss()
                }
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || text == fact.text)
                Button("Delete", role: .destructive) {
                    model.update { $0.homeAbilities.forget(fact.id) }
                    dismiss()
                }
            } footer: {
                FooterText(fact.provenance + ".")
            }
            .lookRows()
        }
        .pushedTitle("Learned from your home")
        .wayOut(askingAbout: text, onAPage: true)
        .lookPage()
    }
}
