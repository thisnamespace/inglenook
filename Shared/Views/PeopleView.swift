import InglenookCore
import SwiftUI

// One list of people (Michael, 30 Dec 2026). A profile, the name on a calendar and a member of a linked family are one
// person here, on one page. Whose a calendar is is chosen from this list and never typed beside it, and nothing
// Inglenook knows already is asked for again. The rules are `PeopleList.swift`, in InglenookCore.

/// Settings, People and invites: who there is, whose each calendar is, where home is, who visits, and joining another
/// adult's phone. What there is about one person is on their page in Family (`PersonPage`).
struct PeopleView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            // First, but only while there is something to say, and once.
            SamePersonSection()
            ToCheckSection()
            ProfilesSection()
            // Calendars that could be someone's already are beside that person, above.
            FoundPeopleSection(newOnly: true)
            OwnerSection()
            Section {
                NavigationLink { CalendarsAndListsView() } label: {
                    ValueRow("Calendars and lists", value: "Whose each is")
                }
                .accessibilityIdentifier("people-calendars")
                NavigationLink { HomePlaceView() } label: {
                    ValueRow(HomePlaceView.title, value: HomePlaceView.value(in: model.vault))
                }
                .accessibilityIdentifier("people-home")
            }
            .lookRows()
            Section {
                NavigationLink {
                    VisitorsView()
                } label: {
                    ValueRow("People who visit", value: "\(model.vault.visitors.people.count)")
                }
            }
            .lookRows()
            FamilySharingLinkSection()
        }
        .pushedTitle(SettingsPlace.people.title)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                NavigationLink { AddPersonView() } label: { Label("Add person", systemImage: "plus") }
                    .accessibilityIdentifier("people-add")
            }
        }
        // Names feed the briefing, so bring the widget and notifications up to date.
        .onDisappear { Task { await model.refresh() } }
        .lookPage()
        .saysWhatHappened()
    }
}

// MARK: Asked once

/// Names on calendars that could mean someone here already. Each is asked about once, all on this one list, and it goes
/// when there is nothing left to say. Whether someone is an adult or a child is asked beside their name (`StageQuestionRow`).
private struct ToCheckSection: View {
    @Environment(AppModel.self) private var model
    @State private var problem: String?

    /// What the picker holds. Nil is not answered yet.
    private enum Answer: Hashable {
        case same(FamilyProfile.ID), adult, child, notOne

        var meaning: CalendarNameAnswer {
            switch self {
            case .same(let id): .person(id)
            case .adult: .someoneNew(.adult)
            case .child: .someoneNew(.child)
            case .notOne: .notOnePerson
            }
        }
    }

    var body: some View {
        let questions = model.vault.calendarNameQuestions
        if !questions.isEmpty {
            Section {
                ForEach(questions) { question in
                    Picker("Who is \(question.name)?", selection: Binding(
                        get: { Answer?.none },
                        set: { answer in if let answer { say(answer.meaning, about: question.name) } })) {
                        Text("Choose").tag(Answer?.none)
                        ForEach(question.people.compactMap(model.vault.profiles.profile)) { person in
                            Text(person.name == question.name ? person.name : "The same as \(person.name)").tag(Answer?.some(.same(person.id)))
                        }
                        Text(question.people.isEmpty ? "An adult in the family" : "Someone else, an adult").tag(Answer?.some(.adult))
                        Text(question.people.isEmpty ? "A child in the family" : "Someone else, a child").tag(Answer?.some(.child))
                        Text("Not one person").tag(Answer?.some(.notOne))
                    }
                    .tint(Brand.inkMuted)
                }
                if let problem { NoticeRow(problem, kind: .problem) }
            } header: {
                SectionHeader("To check, once")
            } footer: {
                FooterText("Nobody is joined to anyone else until you say.")
            }
            .lookRows()
        }
    }

    private func say(_ answer: CalendarNameAnswer, about name: String) {
        var next = model.vault
        do {
            try next.answer(name, answer)
            problem = nil
        } catch {
            problem = error.localizedDescription
            return
        }
        // Worked out on a copy first, so a refusal changes nothing.
        model.update { _ = try? $0.answer(name, answer) }
    }
}

/// The people the titles of calendars point to, to add with a tick each. Nothing is ticked in advance, since a calendar
/// called Ella may be anything. Shown at the end of set-up, after switching several on, and in People.
struct FoundPeopleSection: View {
    @Environment(AppModel.self) private var model
    /// Leaves out calendars that could be someone's who is here already.
    var newOnly = false
    /// The one who is you, so "Me" takes their name and there is no second page.
    @State private var you: String?
    @State private var ticks: Set<String> = []
    @State private var children: Set<String> = []
    @State private var problem: String?

    var body: some View {
        let found = model.vault.peopleFound(in: model.calendarTitles).filter { !newOnly || $0.person == nil }
        let chosen = found.filter { ticks.contains($0.name) }
        if !found.isEmpty {
            Section {
                ForEach(found) { person in
                    let isOn = ticks.contains(person.name)
                    TickRow(title: person.name, line: line(person), isOn: isOn) {
                        if isOn { ticks.remove(person.name) } else { ticks.insert(person.name) }
                    }
                    .accessibilityIdentifier("found-\(person.name)")
                    if isOn, person.person == nil {
                        Picker("\(person.name) is", selection: Binding(
                            get: { you == person.name ? nil : children.contains(person.name) ? FamilyProfile.Stage.child : .adult },
                            set: { stage in
                                if stage == nil { you = person.name } else if you == person.name { you = nil }
                                if stage == .child { children.insert(person.name) } else { children.remove(person.name) }
                            })) {
                            if model.vault.mayFindYou { Text("You").tag(FamilyProfile.Stage?.none) }
                            ForEach(FamilyProfile.Stage.allCases, id: \.self) { Text($0.label).tag(FamilyProfile.Stage?.some($0)) }
                        }
                        .tint(Brand.inkMuted)
                    }
                }
                if !chosen.isEmpty {
                    Button("Add \(chosen.count == 1 ? chosen[0].name : "\(chosen.count) people")") { add(chosen) }
                        .accessibilityIdentifier("found-add")
                }
                if let problem { NoticeRow(problem, kind: .problem) }
            } header: {
                SectionHeader("Already in your calendars")
            } footer: {
                FooterText("Found in your calendars' names, on this device. Tick anyone who is family.")
            }
            .lookRows()
        }
    }

    private func line(_ person: FoundPerson) -> String {
        let count = person.calendars.count == 1 ? "1 calendar or list" : "\(person.calendars.count) calendars and lists"
        return person.person == nil ? count : "In People already, with \(count) that could be theirs"
    }

    private func add(_ people: [FoundPerson]) {
        var next = model.vault
        do {
            try Self.add(people, you: you, children: children, to: &next)
        } catch {
            problem = error.localizedDescription
            return
        }
        problem = nil
        let ticked = children, me = you
        model.update { try? Self.add(people, you: me, children: ticked, to: &$0) }
        ticks = []
        you = nil
        Task { await model.refresh() }
    }

    private static func add(_ people: [FoundPerson], you: String?, children: Set<String>, to vault: inout Vault) throws {
        for person in people {
            if person.name == you, person.person == nil {
                try vault.addAsYou(person)
            } else {
                try vault.add(person, stage: children.contains(person.name) ? .child : .adult)
            }
        }
    }
}

/// "Which one are you?", answered where it is needed rather than somewhere else. Goes inside a section. Changing who you
/// are asks for the phone's owner first (`OwnerChange`).
struct WhoYouAreRows: View {
    @Environment(AppModel.self) private var model
    /// Only those this could be for, such as adults.
    var adultsOnly = false
    @State private var asking = false
    @State private var refused = false

    var body: some View {
        let everyone = model.vault.ownerChoices
        let people = everyone.filter { !adultsOnly || !$0.mayBeChild }
        ForEach(people) { person in
            ChoiceRow(title: person.name, line: "", selected: model.vault.profiles.owner == person.id) { choose(person.id) }
                .disabled(asking)
                .accessibilityHint("Says this one is you")
        }
        if refused { NoticeRow(OwnerChange.refused, kind: .problem) }
        if adultsOnly, everyone.contains(where: { $0.stage == .adult && $0.mayBeChild }) {
            // From a calendar's name, so nobody has said yet, and one of them may be you.
            NavigationLink("Say who is an adult and who is a child") { PeopleView() }
        } else if people.isEmpty {
            NavigationLink("Add who's in the family") { PeopleView() }
        }
    }

    private func choose(_ id: FamilyProfile.ID) {
        guard !asking else { return }
        asking = true
        refused = false
        Task {
            refused = await !model.chooseOwner(id)
            asking = false
        }
    }
}

// MARK: Calendars and lists

/// Every calendar and list once, with all there is to say about each: whose it is, whether it is Only me, whether people
/// outside the family add to it, and whether it goes to a linked home.
struct CalendarsAndListsView: View {
    @Environment(AppModel.self) private var model
    @State private var open: Set<String> = []

    private struct Item: Identifiable {
        let id: String
        let title: String
        let account: String
        let mayBeOnlyMe: Bool
        let isList: Bool
    }

    var body: some View {
        Form {
            section("Calendars", for: .calendar)
            section("Reminder lists", for: .reminders)
        }
        .pushedTitle("Calendars and lists")
        // Whose each is feeds Home, Calendar and the briefing.
        .onDisappear { Task { await model.refresh() } }
        .lookPage()
    }

    private func items(_ id: ConnectorID) -> [Item] {
        let isList = id == .reminders
        #if DEBUG
        if let seeded = ConnectingSeed.titles {
            return isList ? [] : seeded.sorted { $0.key < $1.key }.map { Item(id: $0.key, title: $0.value, account: "iCloud", mayBeOnlyMe: true, isList: false) }
        }
        #endif
        guard model.vault.policy.allows(.read, on: id) else { return [] }
        let own = Set(model.sources.calendarsForOnlyMe(list: isList).map(\.id))
        return model.sources.calendars(for: id).map {
            Item(id: $0.id, title: $0.title, account: $0.account, mayBeOnlyMe: own.contains($0.id), isList: isList)
        }
    }

    private func section(_ title: String, for id: ConnectorID) -> some View {
        let all = items(id)
        return Section {
            if all.isEmpty {
                if model.vault.policy.allows(.read, on: id) {
                    Text("None to show.").foregroundStyle(Brand.inkMuted)
                } else {
                    SourceSettingsLink(id: id) { Text("\(ConnectorManifest.manifest(for: id).name) are off") }
                }
            }
            ForEach(all) { item in
                DisclosureGroup(isExpanded: Binding(get: { open.contains(item.id) },
                                                    set: { on in if on { open.insert(item.id) } else { open.remove(item.id) } })) {
                    answers(item)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title)
                        Text(summary(item)).font(.footnote).foregroundStyle(Brand.inkMuted)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        } header: {
            SectionHeader(title)
        } footer: {
            if id == .reminders { TipText("Open one to say whose it is, and who may see it.") }
        }
        .lookRows()
    }

    private func summary(_ item: Item) -> String {
        let vault = model.vault
        var parts = [vault.personTags[item.id] ?? "Everyone", item.account]
        if vault.onlyMe.calendars.contains(item.id) { parts.append("Only me") }
        if vault.sharedWithOthers.contains(item.id) { parts.append("Shared outside the family") }
        if goesHome(item) { parts.append("Goes to your home") }
        return parts.joined(separator: ", ")
    }

    @ViewBuilder private func answers(_ item: Item) -> some View {
        let vault = model.vault
        // A name that isn't a person's, such as Family, is shown until someone is chosen.
        let name = vault.personTags[item.id], owner = vault.person(ofCalendar: item.id)
        Picker("Whose it is", selection: Binding(
            get: { owner?.id.uuidString ?? name.map { "name:" + $0 } ?? "" },
            set: { choice in
                guard choice.isEmpty || UUID(uuidString: choice) != nil else { return }
                model.update { $0.setPerson(UUID(uuidString: choice), ofCalendar: item.id) }
            })) {
            Text("Everyone").tag("")
            if owner == nil, let name { Text(name).tag("name:" + name) }
            ForEach(vault.profiles.people.filter { !ProfileBook.isUntouchedPlaceholder($0) || $0.id == owner?.id }) { person in
                Text(person.name).tag(person.id.uuidString)
            }
        }
        .tint(Brand.inkMuted)
        NewPersonRow(calendar: item.id)
        if item.mayBeOnlyMe {
            Toggle(isOn: Binding(get: { vault.onlyMe.calendars.contains(item.id) },
                                 set: { on in Task { await model.setOnlyMe(item.id, on: on) } })) {
                line("Only me", "Out of the Board as a screen, the widget and Siri, and no AI off this device sees it.")
            }
        }
        Toggle(isOn: Binding(
            get: { vault.sharedWithOthers.contains(item.id) },
            set: { on in
                model.update { vault in
                    if on { vault.sharedWithOthers.insert(item.id) } else { vault.sharedWithOthers.remove(item.id) }
                }
            })) {
            line("People outside the family add to it", "Every change AI proposes then waits for your tap.")
        }
        if let link = model.vault.homeLink, HomeLink.isShown, !item.isList, !vault.onlyMe.calendars.contains(item.id) {
            Toggle(isOn: Binding(get: { link.choices.calendars.contains(item.id) },
                                 set: { on in model.chooseForHome { $0.setCalendar(item.id, on: on) } })) {
                line("Send it to your home", "The next 7 days: each event's title, times and whose it is.")
            }
        }
    }

    private func goesHome(_ item: Item) -> Bool {
        HomeLink.isShown && !item.isList && model.vault.homeLink?.choices.calendars.contains(item.id) == true
    }

    private func line(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(detail).font(.footnote).foregroundStyle(Brand.inkMuted)
        }
    }
}

/// Someone who isn't in People yet, added as the calendar is given to them.
private struct NewPersonRow: View {
    @Environment(AppModel.self) private var model
    let calendar: String
    @State private var name = ""

    var body: some View {
        AddPersonRows("Someone new", name: $name, asksAtOnce: false) { name, stage in
            var book = model.vault.profiles
            let person = try book.addProfile(named: name, stage: stage)
            model.update {
                $0.profiles = book
                $0.setPerson(person.id, ofCalendar: calendar)
            }
        }
    }
}

// MARK: Home

/// Where home is, once: an address if the person likes, and the town, which an address fills in. The weather, journeys,
/// days out and a search near home all start from here.
struct HomePlaceView: View {
    /// Not Home, which is the tab.
    static let title = "Where home is"

    @Environment(AppModel.self) private var model
    @State private var address = ""
    @State private var area = ""
    @State private var busy = false

    static func value(in vault: Vault) -> String {
        if !vault.profiles.homeArea.isEmpty { return vault.profiles.homeArea }
        return vault.travel.home == nil ? "Not said" : "Saved"
    }

    var body: some View {
        let home = model.vault.travel.home
        Form {
            Section {
                // Upright, so the prompt wraps at large text instead of being cut off.
                TextField("Town, or first half of a postcode", text: $area, axis: .vertical)
                    .accessibilityLabel("Town, or first half of a postcode")
                    .onSubmit(saveArea)
                    // It takes Return as a new line, so one typed at the end saves instead, as in `AddRow`.
                    .onChange(of: area) { _, new in
                        guard new.last?.isNewline == true, !new.dropLast().contains(where: \.isNewline) else { return }
                        area = String(new.dropLast())
                        saveArea()
                        putKeyboardAway()
                    }
                    .accessibilityIdentifier("home-area")
            } header: {
                SectionHeader("Town")
            } footer: {
                FooterText("Enough for the weather and days out.")
            }
            .lookRows()
            Section {
                if let home {
                    ValueRow("Home", value: home.name)
                    DangerButton("Delete home") { Task { await model.deleteHome() } }
                } else {
                    AddRow("Home address", text: $address, addLabel: "Save home") { saveHome() }
                        #if os(iOS)
                        .textContentType(.fullStreetAddress)
                        #endif
                        .disabled(busy)
                    Button("Use where I am now") {
                        busy = true
                        Task {
                            await model.saveHomeHere()
                            busy = false
                        }
                    }
                    .disabled(busy)
                }
                if let problem = model.travelProblem { NoticeRow(problem, kind: .problem) }
                HowThisWorksLink("How home is used", paragraphs: [
                    "Saved only if you choose, in Inglenook's encrypted vault, as the start of each journey.",
                    "Saving an address asks Apple Maps where it is. Its town is filled in above from the address, on this device.",
                    "Without home, journeys start from where you are while Inglenook is open, which iOS asks you about first."
                ])
            } header: {
                SectionHeader("Address, if you like")
            } footer: {
                FooterText("For journeys. Saving an address asks Apple Maps where it is.")
            }
            .lookRows()
        }
        .pushedTitle(Self.title)
        .onAppear { area = model.vault.profiles.homeArea }
        .savesAsItGoes(saveArea)
        .lookPage()
    }

    private func saveArea() {
        let cleaned = HomeArea.cleaned(area)
        area = cleaned
        guard cleaned != model.vault.profiles.homeArea else { return }
        model.update { $0.profiles.homeArea = cleaned }
        // The forecast was for the area before.
        model.forgetWeather()
        Task { await model.syncWeather() }
    }

    private func saveHome() {
        guard !busy, !address.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        busy = true
        Task {
            await model.saveHome(address: address)
            if model.vault.travel.home != nil {
                address = ""
                area = model.vault.profiles.homeArea
            }
            busy = false
        }
    }
}
