import InglenookCore
import SwiftUI

// Everyday and Family (agreed 1 Jan 2027): a search, then the features in named parts, always in the same order
// (`PlaceGroup`). Everyday is what the household runs on and your own health. Family has a face for each person, which
// opens that person's one page (`PersonPage`), and the chat above them. The search, which Settings has too, finds people,
// features and every setting, wherever each one is (`SettingsPlace`).

/// What a tab opens on, asked for from outside it or by a tap on a tile or a face.
enum PlaceStop: Hashable {
    case place(FeaturePlace), person(FamilyProfile.ID)
    /// To do with its search open, from the menu bar or Command-F.
    case finding
    /// Someone new.
    case addPerson

    /// The tab it is on.
    var tab: MainPlace {
        switch self {
        case .place(let place): place.tab
        case .finding: FeaturePlace.toDo.tab
        case .person, .addPerson: .family
        }
    }
}

/// Everyday or Family.
struct PlacesTabView: View {
    let tab: MainPlace
    let stop: PlaceStop?

    var body: some View {
        NavigationStack { PlacesFrontView(tab: tab, stop: stop) }
    }
}

private struct PlacesFrontView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let tab: MainPlace
    let stop: PlaceStop?
    @State private var opened: PlaceStop?
    /// Once for each visit: coming back here isn't being asked again.
    @State private var hasOpened = false
    @State private var typed = ""

    var body: some View {
        List {
            if typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if tab == .family {
                    FamilyFaces { opened = $0 }
                    SamePersonSection(most: 1)
                    if model.familyChatOn { FamilyChatRow() }
                }
                ForEach(PlaceGroup.on(tab)) { group in PlaceGroupSection(group: group) { opened = .place($0) } }
            } else {
                FamilySearchResults(typed: typed)
            }
        }
        // iOS keeps the prompt to one line, so it is one word at the largest text.
        .searchable(text: $typed, placement: .alwaysThere, prompt: typeSize.isAccessibilitySize ? "Find" : "Find anything")
        .navigationTitle(tab.title)
        #if os(iOS)
        // With a search always in view iOS makes a large title small by itself, but not each time you come back, so the bar
        // was 108 points tall or 160 (31 Dec 2026). Small, it has one height.
        .navigationBarTitleDisplayMode(.inline)
        #endif
        // The faces went up behind the search and showed through it.
        .solidHeader()
        .settingsWithinReach()
        .saysWhatHappened()
        .yourFaceInBar()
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
        .opensAskedScreen(in: tab)
        // Asked for something else since the lock, it opens on that alone.
        .reopensKeptPlace(stop == nil)
        .lookPage()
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
    let open: (PlaceStop) -> Void

    private var people: [FamilyProfile] {
        let people = model.vault.peopleToList, owner = model.vault.profiles.owner
        return people.filter { $0.id != owner } + people.filter { $0.id == owner }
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
                // In rows, not a strip that scrolls sideways: once the page had been down and back, a tap on a face in one did
                // nothing on an iPhone (2 Jan 2027). Nobody is out of sight to the right this way either.
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 56, maximum: 72), spacing: 10, alignment: .top)], alignment: .leading, spacing: 14) {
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

/// People, places, settings and sources with the words typed in them. Each setting says where it is. The same in Everyday,
/// Family and Settings, and what is found opens on the tab it was looked for on.
struct FamilySearchResults: View {
    @Environment(AppModel.self) private var model
    let typed: String

    var body: some View {
        let wanted = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        let people = model.vault.profiles.people.filter { person in
            ([person.name] + person.alsoCalled).contains { $0.localizedStandardContains(wanted) }
        }
        let places = FeaturePlace.find(typed).filter { $0.isOffered(by: model) }
        let settings = SettingsPlace.find(typed).filter { $0.feature == nil && $0.isOffered(by: model) }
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

extension FeaturePlace {
    var systemImage: String {
        switch self {
        case .toDo: "checklist"
        case .shopping: "cart"
        case .meals: "fork.knife"
        case .recipes: "text.book.closed"
        case .house: "house"
        case .bills: "doc.text"
        case .money: "sterlingsign.circle"
        // Sparkles are AI's.
        case .tidyUp: "archivebox"
        case .workouts: "dumbbell"
        case .healthPlan: "heart.text.square"
        case .steps: "shoeprints.fill"
        case .food: "camera"
        case .daysOut: "map"
        case .crafts: "scissors"
        case .stars: "star"
        case .aims: "flag"
        case .stories: "book.pages"
        case .storyFriends: "teddybear"
        case .gifts: "gift"
        case .collections: "square.stack.3d.up"
        case .firsts: "figure.child"
        case .books: "books.vertical"
        }
    }

    /// Whether this device has it. Stories and firsts are for the grown-ups, on their own devices, and your steps and your
    /// plan come from Apple Health, which a Mac hasn't got.
    @MainActor func isOffered(by model: AppModel) -> Bool {
        switch self {
        case .stories, .storyFriends: return model.mayKeepStories
        case .firsts: return model.isGrownUpsDevice
        case .workouts, .healthPlan, .steps:
            #if os(iOS)
            return true
            #else
            return false
            #endif
        default: return true
        }
    }

    /// The feature itself, on whichever pages it was opened from. The first time, it says what it is.
    @MainActor var page: some View { bare.explainsItself(self) }

    @MainActor @ViewBuilder private var bare: some View {
        switch self {
        case .toDo: ToDoView()
        case .shopping: GroceryListView()
        case .meals: MealWeekView()
        case .recipes: RecipesView()
        case .house: HouseView()
        case .bills: BillsView()
        case .money: MoneyView()
        case .tidyUp: TidyUpView()
        case .workouts:
            #if os(iOS)
            WorkoutsView()
            #else
            EmptyView()
            #endif
        case .healthPlan: HealthPlanView()
        case .steps: MovementView()
        case .food: FoodTrackingView()
        case .daysOut: DaysOutView()
        case .crafts: CraftsView()
        case .stars: StarsSettingsView()
        case .aims: AimsView()
        case .stories: StoriesView()
        case .storyFriends: StoryFriendsView()
        case .gifts: GiftsView()
        case .collections: AllCollectionsView()
        case .firsts: FirstsView()
        case .books: BooksView()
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
        case .matters: WhatMattersView()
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
