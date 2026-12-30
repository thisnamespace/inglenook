import InglenookCore
import SwiftUI

/// The shopping for a week of meals, for one shop, in one step (30 Dec 2026): what is in is taken off, the rest is by
/// aisle, and one tap puts it on the list and opens that shop's own. Each item there opens the shop's search (`GroceryLink`).
struct WeekShopView: View {
    @Environment(AppModel.self) private var model
    let days: [String]

    @State private var shop: ShopID?
    @State private var loaded = false
    @State private var isOnTheList = false
    /// The list and the shops as they were, and the list as it became, for Undo.
    @State private var before: (list: GroceryList, shops: ShopRules, after: GroceryList)?
    @State private var typingFor: ChosenDinners.Planned?

    var body: some View {
        let proposal = model.shopping(on: days), lines = self.lines(proposal.diff)
        let bare = model.meals.namesOnly(on: days)
        Form {
            Section {
                Picker("Shop", selection: $shop) {
                    Text("Any shop").tag(ShopID?.none)
                    ForEach(shops) { Text($0.name).tag(ShopID?.some($0)) }
                }
                .tint(Brand.inkMuted)
                if lines.isEmpty {
                    NoticeRow(proposal.needs.toBuy.isEmpty && proposal.needs.haveIn.isEmpty ? "No meals with a recipe on those days"
                        : "Everything those meals need is in, or on the list")
                }
                if !lines.isEmpty || !model.meals.list.items.isEmpty {
                    Button(title(lines.count)) { put(proposal.diff) }
                        .accessibilityIdentifier("week-shop-put")
                }
                if let before, before.after == model.meals.list {
                    Button("Undo") {
                        model.setMeals { book in
                            book.list = before.list
                            book.shops = before.shops
                        }
                        self.before = nil
                    }
                    .accessibilityHint("Takes what was added off the list")
                }
            } footer: {
                FooterText(shop == nil ? "Nothing changes until you tap."
                    : "Nothing changes until you tap. Anything your rules send to another shop still goes there.")
            }
            .lookRows()

            if !bare.isEmpty {
                Section {
                    ForEach(bare) { dinner in
                        Button("Say what to buy for \(dinner.title)") { typingFor = dinner }
                    }
                } footer: {
                    FooterText("Only a name so far, so nothing is bought for it.")
                }
                .lookRows()
            }

            ForEach(Aisle.allCases.filter { aisle in lines.contains { $0.aisle == aisle } }, id: \.self) { aisle in
                Section {
                    ForEach(lines.filter { $0.aisle == aisle }) { Text($0.text).fixedSize(horizontal: false, vertical: true) }
                } header: {
                    SectionHeader(aisle.label)
                }
                .lookRows()
            }

            HaveInSection(covers: proposal.needs.haveIn)
            if !proposal.needs.inCupboard.isEmpty {
                Section {
                    Text(proposal.needs.inCupboard.map(\.name).formatted(.list(type: .and))).fixedSize(horizontal: false, vertical: true)
                } header: {
                    SectionHeader("Already in the cupboard")
                }
                .lookRows()
            }
        }
        .pushedTitle("The week's shopping")
        .lookPage()
        .onAppear {
            guard !loaded else { return }
            loaded = true
            shop = model.meals.usualShop
        }
        .task { await model.readHealthPlan() }
        .sheet(item: $typingFor) { dinner in
            DinnerShoppingSheet(dinner: dinner, chosen: ChosenDinners()) { _ in }.environment(model).talksInFront()
        }
        .navigationDestination(isPresented: $isOnTheList) {
            if let shop { ShopListView(shop: shop) } else { GroceryListView() }
        }
    }

    /// The family's own shops, or every one Inglenook knows until they have chosen some.
    private var shops: [ShopID] { model.meals.shops.shops.isEmpty ? ShopID.known : model.meals.shops.shops }

    /// "Put 12 things on the list for Waitrose".
    private func title(_ count: Int) -> String {
        let place = shop.map { " for \($0.name)" } ?? ""
        return count == 0 ? "Open the list" + place : "Put \(EatWords.things(count)) on the list" + place
    }

    private struct Line: Identifiable {
        let id: String
        let text: String
        let aisle: Aisle
    }

    private func lines(_ diff: GroceryDiff) -> [Line] {
        diff.add.map { Line(id: $0.key, text: $0.amount.text.isEmpty ? $0.name : "\($0.name), \($0.amount.text)", aisle: $0.aisle) }
            + diff.change.map { Line(id: $0.key, text: $0.line, aisle: $0.aisle) }
    }

    private func put(_ diff: GroceryDiff) {
        let list = model.meals.list, rules = model.meals.shops
        model.setMeals { book in
            if let shop { book.putTogether(diff, for: shop) } else { book.list.apply(diff) }
        }
        before = model.meals.list == list ? nil : (list, rules, model.meals.list)
        isOnTheList = true
    }
}
