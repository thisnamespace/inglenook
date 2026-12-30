import InglenookCore
import SwiftUI

/// Settings, Help, Find a setting: every screen there is, by name, with a field to look by any word for it. Settings'
/// front page leaves out what a person said they don't use, and this never does.
struct FindSettingView: View {
    @Environment(AppModel.self) private var model
    @State private var typed = ""

    var body: some View {
        let found = SettingsPlace.find(typed)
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
                if found.isEmpty { Text("Nothing by that name. Try one word, such as bills.").foregroundStyle(Brand.inkMuted) }
            } footer: {
                if !model.vault.whatIUse.putAway.isEmpty { FooterText("These are all of them, with what you've put out of sight.") }
            }
            .lookRows()
        }
        .searchable(text: $typed, placement: placement, prompt: "Such as bills, or quiet")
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
        case .look: LookSettingsView()
        case .voice: VoiceSettingsView()
        }
    }
}

/// The short set-up as the sheet it is, for a shot and for a test.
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
