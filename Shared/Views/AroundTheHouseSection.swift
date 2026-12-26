import InglenookCore
import SwiftUI

// Around the house (design pass, 26 Dec 2026): a way in to the family's own features from Today.
// They were found only under Settings, so the tab bar said Settings while you planned a day out.
// Opened from here, each one is pushed on Today's own stack and stays in the Today tab; Settings
// keeps its own way in. Which rows show is `AroundTheHouse`, in InglenookCore.
//
// Gift ideas never show a count, a name or a title here, and stay off the Board, the widget and
// Siri. A bill's amount stays off its row too.

/// Today's foot: a row for each feature that is on or has something in it, then More. In a wide
/// window it goes in the second column, beside the day, as `ReadingList` puts every section that
/// isn't marked for the first.
struct AroundTheHouseSection: View {
    @Environment(AppModel.self) private var model
    /// Days out is a sheet of its own, with its own bar, so Today presents it.
    let openDaysOut: () -> Void

    var body: some View {
        let _ = model.tickMoments
        let house = AroundTheHouse(model.aroundTheHouseState, now: Date(), calendar: .current)
        Section {
            ForEach(house.rows) { row in
                HouseFeatureLink(feature: row.feature, value: row.value, openDaysOut: openDaysOut)
            }
            NavigationLink {
                AroundTheHouseMoreView(features: house.more, openDaysOut: openDaysOut)
            } label: {
                SettingsRow("More", systemImage: "ellipsis", tint: .accentColor)
            }
            .accessibilityHint("Lists the rest, with what each is for")
        } header: {
            SectionHeader("Around the house")
        }
        .lookRows()
    }
}

/// One feature's row, opening it within Today.
private struct HouseFeatureLink: View {
    let feature: HouseFeature
    let value: String?
    let openDaysOut: () -> Void

    var body: some View {
        if feature == .daysOut {
            // A sheet with its own bar and Done, as from Today's More menu.
            Button(action: openDaysOut) {
                SettingsRow(feature.title, value: value, systemImage: feature.systemImage, tint: .accentColor)
                    .foregroundStyle(Color.primary)
            }
        } else {
            NavigationLink {
                feature.destination
            } label: {
                SettingsRow(feature.title, value: value, systemImage: feature.systemImage, tint: .accentColor)
            }
        }
    }
}

/// What More opens: the features not shown on Today, each with one line on what it is for.
struct AroundTheHouseMoreView: View {
    let features: [HouseFeature]
    let openDaysOut: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section {
                ForEach(features) { feature in
                    if feature == .daysOut {
                        Button {
                            dismiss()
                            openDaysOut()
                        } label: {
                            line(feature)
                        }
                    } else {
                        NavigationLink {
                            feature.destination
                        } label: {
                            line(feature)
                        }
                    }
                }
            } footer: {
                FooterText("Each shows on Today once it is on or has something in it. Settings has them too.")
            }
            .lookRows()
        }
        .lookPage()
        .navigationTitle("Around the house")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    /// The name, with what it is for under it. Both wrap at the largest text sizes.
    private func line(_ feature: HouseFeature) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(feature.title).foregroundStyle(Color.primary)
                Text(feature.line)
                    .font(.footnote)
                    .foregroundStyle(Brand.inkMuted)
            }
        } icon: {
            Image(systemName: feature.systemImage)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Everyone's collections, by whose they are, for Around the house. A collection is started on a
/// person's page in Settings, People.
struct AllCollectionsView: View {
    @Environment(AppModel.self) private var model

    private var owners: [(owner: String, collections: [ItemCollection])] {
        Dictionary(grouping: model.vault.collections.collections, by: \.owner)
            .map { (owner: $0.key, collections: $0.value.sorted { $0.name < $1.name }) }
            .sorted { $0.owner < $1.owner }
    }

    var body: some View {
        List {
            if owners.isEmpty {
                EmptyState(title: "No collections yet", systemImage: "square.stack.3d.up",
                           message: "Start one on a person's page in Settings, People.")
            }
            ForEach(owners, id: \.owner) { group in
                Section {
                    ForEach(group.collections) { collection in
                        NavigationLink { CollectionView(collectionID: collection.id) } label: {
                            ValueRow(collection.name,
                                     value: "\(collection.items.filter { $0.state == .have }.count) of \(collection.items.count)")
                        }
                    }
                } header: {
                    SectionHeader(group.owner)
                }
                .lookRows()
            }
        }
        .navigationTitle("Collections")
        .lookPage()
    }
}

extension HouseFeature {
    var systemImage: String {
        switch self {
        case .meals: "fork.knife"
        case .shopping: "cart"
        case .bills: "doc.text"
        case .chores: "star"
        case .daysOut: "figure.walk"
        case .collections: "square.stack.3d.up"
        case .gifts: "gift"
        }
    }

    /// The feature's own screen, pushed on the stack it was opened from. Days out is a sheet, so
    /// it isn't here.
    @ViewBuilder var destination: some View {
        switch self {
        case .meals: MealWeekView()
        case .shopping: GroceryListView()
        case .bills: BillsView()
        case .chores: StarsSettingsView()
        case .collections: AllCollectionsView()
        case .gifts: GiftsView()
        case .daysOut: EmptyView()
        }
    }
}

extension AppModel {
    /// What each of Around the house's features holds now. Gift ideas give only whether there are
    /// any; a bill gives its name and date, never its amount.
    var aroundTheHouseState: AroundTheHouse.State {
        let book = meals
        let tonight = book.plan.meal(on: MealDay.stamp(Date(), calendar: .current), at: .dinner)?.dishes.first?.title
        let bills = Bills.only(dueItems)
        let next = BillsPage.build(dueItems, now: Date(), calendar: .current).next
        return AroundTheHouse.State(
            mealsPlanned: !book.plan.meals.isEmpty,
            recipes: book.recipes.count,
            tonight: tonight,
            shoppingItems: book.list.items.count,
            shoppingToBuy: book.list.items.filter { !$0.ticked }.count,
            outsideLists: book.outsideLists.count,
            bills: bills.count,
            nextBill: next.flatMap { item in item.due.map { AroundTheHouse.NextBill(title: item.title, due: $0) } },
            starsOn: vault.stars.on,
            daysOutOn: daysOutOn,
            outings: vault.outings.outings.count,
            collections: vault.collections.collections.count,
            hasGiftIdeas: !vault.gifts.ideas.isEmpty || !vault.gifts.people.isEmpty)
    }
}
