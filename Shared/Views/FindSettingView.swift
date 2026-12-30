import InglenookCore
import SwiftUI

/// Settings, Help, Find a setting: every screen there is, by name, with a field to look by any word for it, the sources in
/// Connections included. Settings' front page leaves out what a person said they don't use, and this never does.
struct FindSettingView: View {
    @Environment(AppModel.self) private var model
    @State private var typed = ""

    var body: some View {
        let found = SettingsPlace.find(typed, among: SettingsPlace.allCases.filter { $0.isHere })
        let sources = SettingsPlace.sources(for: typed, among: ConnectorID.allCases.filter { ConnectionsView.isListed($0, model: model) })
        List {
            Section {
                ForEach(found) { place in
                    if place == .whatIUse {
                        WhatIUseSettingsRow()
                    } else {
                        NavigationLink(place.title) { place.destination }
                            .accessibilityIdentifier("find-\(place.rawValue)")
                    }
                }
                if found.isEmpty, sources.isEmpty { Text("Nothing by that name. Try one word, such as bills.").foregroundStyle(Brand.inkMuted) }
            } footer: {
                if !model.vault.whatIUse.putAway.isEmpty { FooterText("These are all of them, with what you've put out of sight.") }
            }
            .lookRows()
            if !sources.isEmpty {
                Section {
                    ForEach(sources, id: \.self) { id in
                        let manifest = ConnectorManifest.manifest(for: id)
                        NavigationLink(manifest.name) { ConnectorView(manifest: manifest) }
                            .accessibilityIdentifier("find-source-\(id.rawValue)")
                    }
                } header: {
                    SectionHeader("In Connections")
                }
                .lookRows()
            }
        }
        .searchable(text: $typed, placement: placement, prompt: "Such as bills, or notifications")
        .navigationTitle("Find a setting")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .lookPage()
    }

    /// Always there: it is what the screen is for.
    private var placement: SearchFieldPlacement {
        #if os(iOS)
        .navigationBarDrawer(displayMode: .always)
        #else
        .automatic
        #endif
    }
}

extension SettingsPlace {
    /// Whether this device has it: a Mac has no encrypted copy, watch or payments of its own.
    @MainActor var isHere: Bool {
        switch self {
        case .watch: AppModel.offersWatch
        case .backup, .savePayments, .emails:
            #if os(iOS)
            true
            #else
            false
            #endif
        default: true
        }
    }

    @MainActor @ViewBuilder var destination: some View {
        switch self {
        case .brain: BrainSettingsView()
        case .connections: ConnectionsView()
        case .skills: SkillsView()
        case .sentLog: LedgerView()
        case .knows: KnowsView()
        case .madeByAI: MadeByAIView()
        case .doneWithoutAsking: ActionLogView()
        case .spending: SpendingView()
        // A sheet, so its row opens it.
        case .whatIUse: EmptyView()
        case .editHome: EditHomeView()
        case .people: PeopleView()
        case .onlyMe: OnlyMeView()
        case .briefing: BriefingSettingsView()
        case .evenings: EveningsView()
        case .weekNames: WeekNamesView()
        case .travel: TravelSettingsView()
        case .visitors: VisitorsView()
        case .checkIns: CheckInsSettingsView()
        case .meals: MealsSettingsView()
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
        }
    }
}

/// When Inglenook locks, on a screen of its own for Find a setting. It is a row at the foot of Settings too.
struct LockSettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            Section {
                ForEach(LockDelay.allCases) { delay in
                    ChoiceRow(title: delay.label, line: "", selected: model.vault.app.lockAfter == delay) {
                        model.update { $0.app.lockAfter = delay }
                    }
                }
            } footer: {
                FooterText(model.vault.app.lockAfter.footer)
            }
            .lookRows()
            Section { Button("Lock now") { model.lockNow() } }.lookRows()
        }
        .pushedTitle("Lock when you leave")
        .lookPage()
    }
}

/// The set-up as the sheet it is, for a shot and for a test.
struct WhatIUseShot: View {
    @State private var showing = false

    var body: some View {
        FindSettingView()
            .task {
                // A sheet opened as the tabs appear is sometimes dropped.
                try? await Task.sleep(for: .seconds(0.7))
                showing = true
            }
            .sheet(isPresented: $showing) { WhatIUseView().talksInFront() }
    }
}
