import InglenookCore
import SwiftUI

// Meals and groceries (roadmap 2.14, docs/plans/meals.md, section 8). Step 6: the family's shops,
// the rules that say where each kind of item comes from, and a list for each shop made from the
// one list that holds everything. "Find at" opens the shop's own search on a tap; Inglenook sends
// nothing itself, so there is no new host.

/// A rule's answer, as a picker offers it.
private enum ShopChoice: Hashable {
    case none
    case shop(ShopID)
    case cheapest
}

/// Settings, Meals, Shops.
struct ShopsSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var newShop = ""

    var body: some View {
        let rules = model.meals.shops
        let custom = rules.shops.filter(\.isCustom)
        Form {
            Section {
                ForEach(ShopID.known) { shop in
                    Toggle(shop.name, isOn: Binding(
                        get: { rules.shops.contains(shop) },
                        set: { on in model.setMeals { $0.shops.setUsed(shop, on) } }))
                }
                ForEach(custom) { shop in
                    Toggle(shop.name, isOn: Binding(
                        get: { true },
                        set: { on in model.setMeals { $0.shops.setUsed(shop, on) } }))
                }
                TextField("Somewhere else, such as Butcher", text: $newShop)
                    .accessibilityLabel("Another shop's name")
                    .onSubmit(addShop)
                Button("Add this shop", action: addShop)
                    .disabled(newShop.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } header: {
                Text("Your shops")
            } footer: {
                FooterText("Inglenook can open a search for an item at most of these. The Co-op and shops you add yourself have none, and M&S opens Ocado, which sells its food.")
            }

            if !rules.shops.isEmpty {
                Section {
                    rulePicker("Everything else", subject: .everythingElse, none: "No shop", rules: rules)
                    ForEach(Aisle.allCases.filter { $0 != .other }, id: \.self) { aisle in
                        rulePicker(aisle.label, subject: .aisle, value: aisle.rawValue, none: "As everything else", rules: rules)
                    }
                    rulePicker("Name brands", subject: .nameBrands, none: "As their aisle", rules: rules, cheapest: true)
                } header: {
                    Text("Where things come from")
                } footer: {
                    FooterText("The most particular rule wins: an item you moved, then name brands, then its aisle, then everything else. Cheapest needs prices, which Inglenook can't check yet, so until then it uses the first of your shops.")
                }
            }

            if !rules.itemRules.isEmpty {
                Section {
                    ForEach(rules.itemRules) { rule in
                        Text(rule.line)
                    }
                    .onDelete { offsets in
                        let gone = offsets.compactMap { rules.itemRules.indices.contains($0) ? rules.itemRules[$0].id : nil }
                        model.setMeals { book in book.shops.rules.removeAll { gone.contains($0.id) } }
                    }
                } header: {
                    Text("Items you moved")
                } footer: {
                    FooterText("Made when you choose a shop for one item. Swipe to remove one.")
                }
            }
        }
        .navigationTitle("Shops")
    }

    private func rulePicker(_ label: String, subject: ShopRule.Subject, value: String = "", none: String, rules: ShopRules,
                            cheapest: Bool = false) -> some View {
        Picker(label, selection: Binding<ShopChoice>(
            get: {
                guard let rule = rules.rule(subject, value), let first = rule.shops.first else { return .none }
                return rule.cheapest ? .cheapest : .shop(first)
            },
            set: { choice in
                model.setMeals { book in
                    switch choice {
                    case .none: book.shops.setRule(subject, value, shops: [])
                    case .shop(let shop): book.shops.setRule(subject, value, shops: [shop])
                    case .cheapest: book.shops.setRule(subject, value, shops: book.shops.shops.filter { !$0.isCustom }, cheapest: true)
                    }
                }
            })) {
            Text(none).tag(ShopChoice.none)
            ForEach(rules.shops) { shop in
                Text(shop.name).tag(ShopChoice.shop(shop))
            }
            if cheapest, rules.shops.filter({ !$0.isCustom }).count > 1 {
                Text("Cheapest of your shops").tag(ShopChoice.cheapest)
            }
        }
    }

    private func addShop() {
        let name = newShop.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        model.setMeals { $0.shops.setUsed(.custom(name), true) }
        newShop = ""
    }
}

/// The shopping list's "By shop" section: a row for each shop with something on its list.
struct ShopListsSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let book = model.meals
        if !book.shops.shops.isEmpty, !book.list.items.isEmpty {
            let lists = book.shops.shopLists(for: book.list)
            let small = ShopRules.smallBaskets(in: lists)
            Section {
                ForEach(lists) { list in
                    NavigationLink {
                        ShopListView(shop: list.shop)
                    } label: {
                        let open = list.items.filter { !$0.ticked }.count
                        ValueRow(list.shop?.name ?? "No shop yet", value: open == 0 ? "All bought" : "\(open) to buy")
                    }
                }
            } header: {
                Text("By shop")
            } footer: {
                if let first = small.first, let shop = first.shop {
                    let count = first.items.filter { !$0.ticked }.count
                    FooterText("Only \(count == 1 ? "1 item is" : "\(count) items are") at \(shop.name). A separate trip may cost more than it saves: open an item there to move it.")
                } else {
                    FooterText("Each item is on one shop's list, by the rules in Settings, Meals, Shops.")
                }
            }
        }
    }
}

/// One shop's list: a view of the list that holds everything.
struct ShopListView: View {
    @Environment(AppModel.self) private var model
    let shop: ShopID?

    var body: some View {
        let book = model.meals
        let items = book.shops.shopLists(for: book.list).first { $0.shop == shop }?.items ?? []
        let open = items.filter { !$0.ticked }
        Form {
            if items.isEmpty {
                Section {
                    Text("Nothing on this list")
                }
            }
            ForEach(Aisle.allCases, id: \.self) { aisle in
                let inAisle = open.filter { $0.aisle == aisle }
                if !inAisle.isEmpty {
                    Section(aisle.label) {
                        ForEach(inAisle) { item in
                            ShopItemRow(item: item)
                        }
                    }
                }
            }
            let bought = items.filter(\.ticked)
            if !bought.isEmpty {
                Section("Bought") {
                    ForEach(bought) { item in
                        ShopItemRow(item: item)
                    }
                }
            }
        }
        .navigationTitle(shop?.name ?? "No shop yet")
    }
}

/// An item on a shop's list: a tick button, and the item itself, which opens its details.
private struct ShopItemRow: View {
    @Environment(AppModel.self) private var model
    let item: GroceryItem

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Button {
                model.setMeals { $0.list.tick(item.id, !item.ticked) }
            } label: {
                Image(systemName: item.ticked ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(Color.primary)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(item.ticked ? "Put \(item.name) back" : "Tick off \(item.name)")

            NavigationLink {
                GroceryItemView(itemID: item.id)
            } label: {
                Text(item.line)
                    .strikethrough(item.ticked)
            }
        }
    }
}

/// One item: why it is there, a search at its shop, which shop it comes from, and a brand.
struct GroceryItemView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let itemID: UUID
    @State private var brand = ""
    @State private var loaded = false

    var body: some View {
        let book = model.meals
        Form {
            if let item = book.list.items.first(where: { $0.id == itemID }) {
                let placement = book.shops.placement(for: item)
                let why = item.why(calendar: .current)
                Section {
                    Text(item.line)
                    if !why.isEmpty {
                        Text(why)
                    }
                    Button(item.ticked ? "Put back on the list" : "Tick off") {
                        model.setMeals { $0.list.tick(item.id, !item.ticked) }
                    }
                }

                if let shop = placement.shop, let url = GroceryLink.url(for: item.name, at: shop) {
                    Section {
                        Link("Find at \(GroceryLink.searchName(for: shop))", destination: url)
                    } footer: {
                        FooterText("Opens \(GroceryLink.searchName(for: shop))'s own search for \"\(item.name)\". Only the item's name goes, and only when you tap.")
                    }
                }

                if !book.shops.shops.isEmpty {
                    Section {
                        Picker("Buy at", selection: Binding<ShopID?>(
                            get: { placement.shop },
                            set: { shop in
                                guard let shop else { return }
                                model.setMeals { $0.shops.move(item, to: shop) }
                            })) {
                            if placement.shop == nil {
                                Text("No shop yet").tag(ShopID?.none)
                            }
                            ForEach(book.shops.shops) { shop in
                                Text(shop.name).tag(ShopID?.some(shop))
                            }
                        }
                    } footer: {
                        FooterText("Choosing a shop here is remembered for this item from now on.")
                    }
                }

                Section {
                    TextField("Brand, if it matters", text: $brand)
                        .accessibilityLabel("Brand")
                        .onSubmit { saveBrand() }
                } footer: {
                    FooterText("An item with a brand follows your rule for name brands.")
                }

                Section {
                    Button("Remove from the list", role: .destructive) {
                        model.setMeals { $0.list.remove(itemID) }
                        dismiss()
                    }
                }
            } else {
                Section {
                    Text("This item is no longer on the list")
                }
            }
        }
        .navigationTitle("Item")
        .onAppear {
            guard !loaded else { return }
            loaded = true
            brand = book.list.items.first { $0.id == itemID }?.brand ?? ""
        }
        .onDisappear { saveBrand() }
    }

    private func saveBrand() {
        model.setMeals { $0.list.setBrand(brand, for: itemID) }
    }
}
