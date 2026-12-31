import InglenookCore
import SwiftUI

// Family (Michael, 30 Dec 2026): the search, a face for each person, and nine places that are always in the same
// order. A face opens that person's one page (`PersonPage`). The search, which Settings has too, finds people, places and
// every setting, wherever each one is (`SettingsPlace`).

/// What Family opens on, asked for from outside it or by a tap on a face.
enum FamilyStop: Hashable {
    case place(FamilyPlace), person(FamilyProfile.ID)
    /// To do with its search open, from the menu bar or Command-F.
    case finding
    /// Someone new.
    case addPerson
}

struct FamilyTabView: View {
    let stop: FamilyStop?

    var body: some View {
        NavigationStack { FamilyFrontView(stop: stop) }
            .environment(\.pushesLargeTitles, true)
    }
}

private struct FamilyFrontView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let stop: FamilyStop?
    @State private var opened: FamilyStop?
    /// Once for each visit: coming back here isn't being asked again.
    @State private var hasOpened = false
    @State private var typed = ""

    var body: some View {
        List {
            if typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                FamilyFaces { opened = $0 }
                if model.familyChatOn { FamilyChatRow() }
                Section {
                    ForEach(FamilyPlace.allCases.filter { $0.isOffered(by: model) }) { place in
                        NavigationLink { place.page } label: {
                            PlaceRow(place.title, value: value(place), systemImage: place.systemImage)
                        }
                        .accessibilityIdentifier("family-\(place.rawValue)")
                    }
                }
                .lookRows()
            } else {
                FamilySearchResults(typed: typed)
            }
        }
        // iOS keeps the prompt to one line, so it is one word at the largest text.
        .searchable(text: $typed, placement: .alwaysThere, prompt: typeSize.isAccessibilitySize ? "Find" : "Find anything")
        .navigationTitle(MainPlace.family.title)
        #if os(iOS)
        // With a search always in view iOS makes a large title small by itself, but not each time you come back, so the bar
        // was 108 points tall or 160 (31 Dec 2026). Small, it has one height.
        .navigationBarTitleDisplayMode(.inline)
        #endif
        // The faces went up behind the search and showed through it.
        .solidHeader()
        .settingsWithinReach()
        .navigationDestination(item: $opened) { stop in
            switch stop {
            case .place(let place): place.page
            case .person(let id): PersonPage(personID: id)
            case .finding: ToDoView(findRequest: 1)
            case .addPerson: AddPersonView()
            }
        }
        .onAppear {
            guard !hasOpened else { return }
            hasOpened = true
            opened = stop
        }
        // Test mode only: "-InglenookOpenSettings gifts" opens that page here, for a screenshot.
        .opensAskedScreen(in: .family)
        // Asked for something else since the lock, it opens on that alone.
        .reopensKeptPlace(stop == nil)
        .lookPage()
    }

    /// How three of them stand. Money, gifts and health say nothing here: someone may be looking over your shoulder.
    private func value(_ place: FamilyPlace) -> String? {
        let house = model.aroundTheHouseState
        switch place {
        case .toDo:
            guard model.remindersOn, !model.systemRefusesReminders else { return nil }
            let board = model.toDoBoard(), late = board.items(.overdue).count, today = board.items(.today).count
            return late > 0 ? "\(late + today) due" : today > 0 ? "\(today) today" : nil
        case .shopping: return house.shoppingToBuy > 0 ? "\(house.shoppingToBuy)" : nil
        case .meals: return house.tonight
        case .house, .daysOut, .money, .health, .stories, .tidyUp: return nil
        }
    }
}

/// The chats with the other adults, only while the chat is on. They open over the tabs (`familyChatSheets`).
private struct FamilyChatRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section {
            Button { model.familyChatDesk.opened = FamilyChatDesk.Opened(chat: nil) } label: {
                PlaceRow("Family chat", value: model.vault.family?.replica?.hasNewInChats == true ? "Something new" : nil,
                         systemImage: "bubble.left.and.bubble.right")
                    .opensRow()
            }
            .foregroundStyle(Color.primary)
            .accessibilityHint("The chats you and the other adults write in")
            .accessibilityIdentifier("family-chat")
        }
        .lookRows()
    }
}

/// A face for each person, yours last, then Add. At the largest text sizes they are rows, so no name is cut.
private struct FamilyFaces: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let open: (FamilyStop) -> Void

    private var people: [FamilyProfile] {
        let book = model.vault.profiles
        return book.people.filter { $0.id != book.owner } + book.people.filter { $0.id == book.owner }
    }

    var body: some View {
        Section {
            if typeSize.isAccessibilitySize {
                ForEach(people) { person in
                    NavigationLink { PersonPage(personID: person.id) } label: { Text(name(person)) }
                        .accessibilityIdentifier("face-\(person.name)")
                }
                NavigationLink("Add someone") { AddPersonView() }
                    .accessibilityIdentifier("face-add")
            } else {
                // Buttons, not links: several links in one row of a list open one another's pages.
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 18) {
                        ForEach(people) { person in
                            Button { open(.person(person.id)) } label: {
                                face(name(person)) {
                                    PersonAvatar(person: person.name, slot: EventRowStyle.colourSlot(for: person.name, among: model.vault.people))
                                }
                            }
                            .accessibilityLabel(name(person))
                            .accessibilityHint("Opens \(person.id == model.vault.profiles.owner ? "your" : "their") page")
                            .accessibilityIdentifier("face-\(person.name)")
                        }
                        Button { open(.addPerson) } label: {
                            face("Add") {
                                Image(systemName: "plus")
                                    .font(.title3)
                                    .foregroundStyle(Brand.tileInk)
                                    .frame(width: 44, height: 44)
                                    .background(Surface.card, in: .circle)
                            }
                        }
                        .accessibilityLabel("Add someone")
                        .accessibilityIdentifier("face-add")
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 4)
                }
                .scrollIndicators(.hidden)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
        }
        .lookRows()
    }

    private func name(_ person: FamilyProfile) -> String { person.id == model.vault.profiles.owner ? "You" : person.name }

    private func face(_ name: String, @ViewBuilder disc: () -> some View) -> some View {
        VStack(spacing: 4) {
            disc()
            Text(name)
                .font(.footnote)
                .foregroundStyle(Color.primary)
                .lineLimit(2)
                .multilineTextAlignment(.center)
        }
        .frame(minWidth: 52, maxWidth: 88)
        .contentShape(Rectangle())
    }
}

/// People, places, settings and sources with the words typed in them. Each setting says where it is. The same in Family and
/// in Settings, and what is found opens on the tab it was looked for on.
struct FamilySearchResults: View {
    @Environment(AppModel.self) private var model
    let typed: String

    var body: some View {
        let wanted = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        let people = model.vault.profiles.people.filter { person in
            ([person.name] + person.alsoCalled).contains { $0.localizedStandardContains(wanted) }
        }
        let places = FamilyPlace.find(typed).filter { $0.isOffered(by: model) }
        let settings = SettingsPlace.find(typed).filter { $0.familyPlace == nil && $0.isOffered(by: model) }
        let sources = SettingsPlace.sources(for: typed, among: ConnectorID.allCases.filter { ConnectionsView.isListed($0, model: model) })
        if !people.isEmpty || !places.isEmpty {
            Section {
                ForEach(people) { person in
                    NavigationLink { PersonPage(personID: person.id) } label: { PlaceRow(person.name, systemImage: "person.crop.circle") }
                        .accessibilityIdentifier("find-person-\(person.name)")
                }
                ForEach(places) { place in
                    NavigationLink { place.page } label: { PlaceRow(place.title, systemImage: place.systemImage) }
                        .accessibilityIdentifier("find-\(place.rawValue)")
                }
            }
            .lookRows()
        }
        if !settings.isEmpty {
            Section {
                ForEach(settings) { setting in
                    if setting == .whatIUse {
                        WhatIUseSettingsRow()
                    } else if setting.isASheet {
                        OverTheSearchRow(setting: setting) { line(setting.title, setting.whereItIs) }
                    } else {
                        NavigationLink { setting.page } label: { line(setting.title, setting.whereItIs) }
                            .accessibilityIdentifier("find-\(setting.rawValue)")
                    }
                }
            } header: {
                SectionHeader("Pages and settings")
            }
            .lookRows()
        }
        if !sources.isEmpty {
            Section {
                ForEach(sources, id: \.self) { source in
                    let manifest = ConnectorManifest.manifest(for: source)
                    NavigationLink { ConnectorView(manifest: manifest) } label: { line(manifest.name, "Settings, Connections") }
                        .accessibilityIdentifier("find-source-\(source.rawValue)")
                }
            } header: {
                SectionHeader("In Connections")
            }
            .lookRows()
        }
        if people.isEmpty, places.isEmpty, settings.isEmpty, sources.isEmpty {
            Section {
                Text("Nothing by that name. Try one word, such as bills.").foregroundStyle(Brand.inkMuted)
            }
            .lookRows()
        }
    }

    private func line(_ title: String, _ place: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).foregroundStyle(Color.primary)
            Text(place).font(.footnote).foregroundStyle(Brand.inkMuted)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

/// Something found that is a sheet wherever it is opened, so it opens over the search.
private struct OverTheSearchRow<Label: View>: View {
    @Environment(AppModel.self) private var model
    let setting: SettingsPlace
    @ViewBuilder let label: Label
    @State private var isOpen = false

    var body: some View {
        Button { isOpen = true } label: { label.opensRow() }
            .buttonStyle(.plain)
            .accessibilityIdentifier("find-\(setting.rawValue)")
            .sheet(isPresented: $isOpen, onDismiss: { Task { await model.refresh() } }) {
                Group { if setting == .findTime { FindTimeView() } else { DayShareSheet() } }.talksInFront()
            }
    }
}

extension SearchFieldPlacement {
    /// In view without a pull: it is how anything is found.
    static var alwaysThere: SearchFieldPlacement {
        #if os(iOS)
        .navigationBarDrawer(displayMode: .always)
        #else
        .automatic
        #endif
    }
}

extension FamilyPlace {
    var systemImage: String {
        switch self {
        case .toDo: "checklist"
        case .shopping: "cart"
        case .meals: "fork.knife"
        case .house: "house"
        case .daysOut: "map"
        case .money: "sterlingsign.circle"
        case .health: "heart"
        case .stories: "book.pages"
        // Sparkles are AI's.
        case .tidyUp: "archivebox"
        }
    }

    /// Stories are for the grown-ups, on their own devices.
    @MainActor func isOffered(by model: AppModel) -> Bool { self != .stories || model.mayKeepStories }

    /// The place itself, on whichever pages it was opened from.
    @MainActor @ViewBuilder var page: some View {
        switch self {
        case .toDo: ToDoView()
        case .shopping: GroceryListView()
        case .meals: MealWeekView()
        case .house: HouseView()
        case .daysOut: DaysOutView()
        case .money: MoneyView()
        case .health: HealthHomeView()
        case .stories: StoriesView()
        case .tidyUp: TidyUpView()
        }
    }
}

extension SettingsPlace {
    /// Its page, on whichever pages it was opened from.
    @MainActor @ViewBuilder var page: some View {
        switch self {
        case .brain: BrainSettingsView()
        case .connections: ConnectionsView()
        case .skills: SkillsView()
        case .sentLog: LedgerView()
        case .knows: KnowsView()
        case .madeByAI: MadeByAIView()
        case .doneWithoutAsking: ActionLogView()
        case .spending: SpendingView()
        // Sheets, so their rows open them.
        case .whatIUse, .findTime, .shareDay: EmptyView()
        case .editHome: EditHomeView()
        case .people: PeopleView()
        case .onlyMe: OnlyMeView()
        case .briefing: BriefingSettingsView()
        case .evenings: EveningsView()
        case .weekNames: WeekNamesView()
        case .travel: TravelSettingsView()
        case .visitors: VisitorsView()
        case .checkIns: CheckInsSettingsView()
        case .meals: MealWeekView()
        case .shopping: GroceryListView()
        case .house: HouseView()
        case .stars: StarsSettingsView()
        case .firsts: FirstsView()
        case .collections: AllCollectionsView()
        case .daysOut: DaysOutView()
        case .money: MoneyView()
        case .bills: BillsView()
        case .moneyLock: MoneyLockView()
        case .gifts: GiftsView()
        case .steps: MovementView()
        case .extraSupport: ExtraSupportView()
        case .nextWeek: NextWeekSettingsView()
        case .emails: EmailsThatMatterView()
        case .savePayments: SavePaymentsView()
        case .healthPlan: HealthPlanView()
        case .books: BooksView()
        case .stories: StoriesView()
        case .aims: AimsView()
        case .wishes: WishListsView()
        case .recipes: RecipesView()
        case .ways: WaysView()
        case .pastConversations: PastConversationsView()
        case .look: LookSettingsView()
        case .voice: VoiceSettingsView()
        case .lock: LockSettingsView()
        case .backup: BackupView()
        case .watch: WatchSettingsView()
        case .about: AboutView()
        case .privacy: PrivacySettingsView()
        case .screens:
            #if os(iOS)
            ScreensSettingsView()
            #else
            EmptyView()
            #endif
        case .help: HelpSettingsView()
        // Started from here, it is the conversation on Home.
        case .privateChats: PrivateChatsPage(started: { IntentInbox.shared.pendingAsk = .onlyOpens })
        case .calendars: CalendarsAndListsView()
        case .eatsElsewhere: EatsElsewhereView()
        case .crafts: CraftsView()
        case .addByVoice: OutsideListsView()
        }
    }

    /// Whether this device has it at all. What a child's device doesn't show, the search doesn't find there.
    @MainActor func isOffered(by model: AppModel) -> Bool {
        switch self {
        case .firsts, .nextWeek: return model.isGrownUpsDevice
        case .watch: return AppModel.offersWatch
        case .privateChats: return model.brainAvailable && model.vault.offersPrivateChats
        case .findTime, .shareDay: return model.vault.policy.allows(.read, on: .calendar)
        case .backup, .emails, .savePayments, .steps, .healthPlan, .screens:
            #if os(iOS)
            return true
            #else
            return false
            #endif
        default: return true
        }
    }
}
