import InglenookCore
import SwiftUI

// "Didn't have it": what to do with something the shop was out of (`NotInShop`). Asked on the item, from
// the shopping list or a shop's own list, and undone on the item's page.

extension View {
    /// Asks whether to keep the item for the next shop or buy it at another one this time.
    func asksAboutMissing(_ item: GroceryItem, isPresented: Binding<Bool>) -> some View {
        modifier(AsksAboutMissing(item: item, isPresented: isPresented))
    }
}

private struct AsksAboutMissing: ViewModifier {
    @Environment(AppModel.self) private var model
    let item: GroceryItem
    @Binding var isPresented: Bool

    func body(content: Content) -> some View {
        content.confirmationDialog("No \(item.name)?", isPresented: $isPresented, titleVisibility: .visible) {
            let book = model.meals
            let here = book.shops.placement(for: item, prices: book.prices).shop
            Button("Keep it for the next shop") {
                model.setMeals { $0.list.keepForNextShop(item.id, missedAt: here) }
            }
            ForEach(book.shops.shops.filter { $0 != here }) { shop in
                Button("Buy it at \(shop.name) this time") {
                    model.setMeals { $0.list.buy(item.id, at: shop, missedAt: here) }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This is for this shop only. Your shop rules stay as they are.")
        }
    }
}

/// On an item's own page: the shop was out of it, what was chosen then, and whether they usually buy it.
struct MissedItemSection: View {
    @Environment(AppModel.self) private var model
    let item: GroceryItem
    @State private var asking = false

    var body: some View {
        Section {
            if let note = item.missedNote() {
                Text(note)
                Button("Put it back as it was") { model.setMeals { $0.list.forgetMissed(item.id) } }
            } else if !item.ticked {
                Button("Didn't have it") { asking = true }
                    .accessibilityHint("Keeps it for the next shop, or moves it to another shop")
            }
            Toggle("We usually buy this", isOn: Binding(
                get: { model.meals.isUsual(item.name) },
                set: { on in
                    model.setMeals { book in
                        if on { book.addUsual(item.name) } else { book.removeUsual(item.name) }
                    }
                }))
        }
        .asksAboutMissing(item, isPresented: $asking)
        .lookRows()
    }
}

/// How much each person has of one dish, where it isn't their usual: a big plate after football, or
/// half of something new. It sets how much the list buys, as the usual sizes in Meals, Recipes and choices do.
struct DishPortionsSection: View {
    @Environment(AppModel.self) private var model
    @Binding var dish: Dish

    var body: some View {
        let eaters = model.mealPeople.filter { dish.eaters.contains($0.id) }
        if !eaters.isEmpty, dish.recipeID != nil || dish.leftoverOf != nil {
            let usual = model.meals.portionSizes(people: model.mealPeople)
            Section {
                ForEach(eaters) { person in
                    Picker(person.name, selection: Binding<PortionChoice?>(
                        get: { dish.portions[person.id].map { PortionChoice.nearest(to: $0) } },
                        set: { dish.portions[person.id] = $0?.rawValue })) {
                        Text(PortionChoice.usual(usual.size(for: person.id))).tag(PortionChoice?.none)
                        ForEach(PortionChoice.allCases, id: \.self) { Text($0.label).tag(PortionChoice?.some($0)) }
                    }
                }
            } header: {
                SectionHeader("Portions of this dish")
            } footer: {
                TipText("For this dish only, and the list buys to match. Usual sizes are in Meals, Recipes and choices.")
            }
            .lookRows()
        }
    }
}
