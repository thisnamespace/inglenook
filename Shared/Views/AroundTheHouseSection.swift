import InglenookCore
import SwiftUI

// Around the house (design pass, 26 Dec 2026): the family's own features, listed from Home with what each is for. Each
// is a place in Family too. Which are on Home is `AroundTheHouse`, in InglenookCore.
//
// Gift ideas never show a count, a name or a title here, and stay out of Everyone, the widget and Siri. A bill's
// amount stays off its row too.

extension HouseFeature {
    var systemImage: String {
        switch self {
        case .meals: "fork.knife"
        case .shopping: "cart"
        case .bills: "doc.text"
        case .money: "sterlingsign.circle"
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
        case .money: MoneyView()
        case .chores: StarsSettingsView()
        case .collections: AllCollectionsView()
        case .gifts: GiftsView()
        case .daysOut: EmptyView()
        }
    }
}

extension AppModel {
    /// What each of Around the house's features holds now. Gift ideas give only whether there are
    /// any, and money whether anything is kept; a bill gives its name and date, never its amount.
    var aroundTheHouseState: AroundTheHouse.State {
        let book = meals
        let tonight = book.plan.meal(on: MealDay.stamp(Date(), calendar: .current), at: .dinner)?.dishes.first?.title
        let bills = Bills.only(dueItems)
        let next = BillsPage.build(dueItems, now: Date(), calendar: .current).next
        return AroundTheHouse.State(
            mealsPlanned: !book.plan.meals.isEmpty,
            recipes: book.recipes.count + book.favourites.count,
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
            hasGiftIdeas: !vault.gifts.ideas.isEmpty || !vault.gifts.people.isEmpty,
            hasMoney: keepsMoney)
    }
}
