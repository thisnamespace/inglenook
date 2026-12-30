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

/// Meals, Recipes and choices, Shops.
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
                // Upright, so the prompt wraps at large text on a narrow iPad instead of being cut off.
                AddRow("Somewhere else, such as Butcher", text: $newShop, addLabel: "Add this shop", wraps: true,
                       fieldLabel: "Another shop's name", add: addShop)
                FamilySettingNote(.shops)
            } header: {
                SectionHeader("Your shops")
            } footer: {
                FooterText("Inglenook can open a search for an item at most of these. The Co-op and shops you add yourself have none, and M&S opens Ocado, which sells its food.")
            }
            .lookRows()

            if !rules.shops.isEmpty {
                Section {
                    rulePicker("Everything else", subject: .everythingElse, none: "No shop", rules: rules)
                    ForEach(Aisle.allCases.filter { $0 != .other }, id: \.self) { aisle in
                        rulePicker(aisle.label, subject: .aisle, value: aisle.rawValue, none: "As everything else", rules: rules)
                    }
                    rulePicker("Name brands", subject: .nameBrands, none: "As their aisle", rules: rules, cheapest: true)
                } header: {
                    SectionHeader("Where things come from")
                } footer: {
                    FooterText("The most particular rule wins: an item you moved, then name brands, then its aisle, then everything else. Cheapest needs prices. Until some have been checked it uses the first of your shops.")
                }
                .lookRows()
            }

            if rules.shops.filter({ !$0.isCustom }).count > 1 {
                PriceCheckSettingsSection()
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
                    SectionHeader("Items you moved")
                } footer: {
                    TipText("Made when you choose a shop for one item. Swipe to remove one.")
                }
                .lookRows()
            }

            let prices = model.meals.prices
            if !prices.isEmpty {
                Section {
                    ForEach(prices, id: \.self) { price in
                        Text("\(model.meals.itemName(for: price)): \(price.shop.name) \(price.text), seen \(PriceCheck.dayText(price.seenAt))")
                    }
                    .onDelete { offsets in
                        let gone = offsets.compactMap { prices.indices.contains($0) ? prices[$0] : nil }
                        model.setMeals { book in book.prices.removeAll { gone.contains($0) } }
                    }
                    Button("Forget every price", role: .destructive) {
                        model.setMeals { $0.prices = [] }
                    }
                } header: {
                    SectionHeader("Prices seen")
                } footer: {
                    FooterText("Kept on your devices for a week, then dropped. Swipe to forget one.")
                }
                .lookRows()
            }
        }
        .navigationTitle("Shops")
        .lookPage()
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

/// Meals, Recipes and choices, Shops: whether prices are checked, and on which day.
private struct PriceCheckSettingsSection: View {
    @Environment(AppModel.self) private var model
    // Monday first, as `Calendar` numbers the days.
    private static let days: [(Int, String)] = [(2, "Mondays"), (3, "Tuesdays"), (4, "Wednesdays"), (5, "Thursdays"),
                                                (6, "Fridays"), (7, "Saturdays"), (1, "Sundays")]

    var body: some View {
        let settings = model.meals.priceChecks
        let brain = model.priceCheckBrain.kind
        let who = PriceCheck.searcher(brain).map { "\($0) on your own key" } ?? "Claude, ChatGPT or Gemini on your own key"
        let charges = PriceCheck.provider(brain).map { "\($0) charges" } ?? "The provider charges"
        Section {
            Toggle(model.priceChecker.map { "Check prices with \($0)" } ?? "Check prices", isOn: Binding(
                get: { settings.on },
                set: { on in model.setMeals { $0.priceChecks.on = on } }))
            if settings.on {
                Picker("Check each week", selection: Binding<Int?>(
                    get: { settings.weekday },
                    set: { day in model.setMeals { $0.priceChecks.weekday = day } })) {
                    Text("Only when I tap").tag(Int?.none)
                    ForEach(Self.days, id: \.0) { day in
                        Text("On \(day.1)").tag(Int?.some(day.0))
                    }
                }
                NoticeRow(PriceCheck.lastCheckedText(settings))
                if let problem = model.priceCheckProblem {
                    NoticeRow(problem, kind: .warning)
                }
            }
            HowThisWorksLink("What a price check sends", paragraphs: [
                "A check sends the names of the items on a Cheapest rule, and the names of your shops, to \(who), which searches the web for them. Nothing else goes.",
                "\(charges) your account for each search, and a check asks about 10 items at most.",
                "A weekly check runs when you next open Inglenook on or after its day.",
                "Every price is about: loyalty prices and multibuys aren't seen."
            ])
        } header: {
            SectionHeader("Prices")
        } footer: {
            FooterText("A check sends the names of the items on a Cheapest rule, and of your shops, to \(who). Nothing else goes.")
        }
        .lookRows()
    }
}

/// The shopping list's "By shop" section: a row for each shop with something on its list.
struct ShopListsSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let book = model.meals
        if !book.shops.shops.isEmpty, !book.list.items.isEmpty {
            let lists = book.shops.shopLists(for: book.list, prices: book.prices)
            let small = ShopRules.smallBaskets(in: lists)
            Section {
                ForEach(lists) { list in
                    NavigationLink {
                        ShopListView(shop: list.shop)
                    } label: {
                        let open = list.items.filter { !$0.ticked }.count
                        let total = list.roughTotalPence.map { ", about \(PriceSeen.pounds($0))" } ?? ""
                        ValueRow(list.shop?.name ?? "No shop yet", value: open == 0 ? "All bought" : "\(open) to buy\(total)")
                    }
                }
                if book.priceChecks.on {
                    Button(model.checkingPrices ? "Checking prices" : "Check prices now") {
                        Task { await model.checkPrices() }
                    }
                    .disabled(model.checkingPrices)
                    NoticeRow(model.priceNote ?? PriceCheck.lastCheckedText(book.priceChecks))
                }
            } header: {
                SectionHeader("By shop")
            } footer: {
                if let first = small.first, let shop = first.shop {
                    let count = first.items.filter { !$0.ticked }.count
                    FooterText("Only \(count == 1 ? "1 item is" : "\(count) items are") at \(shop.name). A separate trip may cost more than it saves: open an item there to move it.")
                } else {
                    FooterText("Each item is on one shop's list, by the rules in Family, Shopping list, Shops.\(lists.contains { $0.roughTotalPence != nil } ? " Totals add up only the items with a price seen, and every price is about." : "")")
                }
            }
            .lookRows()
        }
    }
}

/// One shop's list: a view of the list that holds everything.
struct ShopListView: View {
    @Environment(AppModel.self) private var model
    let shop: ShopID?

    var body: some View {
        let book = model.meals
        let list = book.shops.shopLists(for: book.list, prices: book.prices).first { $0.shop == shop }
        let items = list?.items ?? []
        let open = items.filter { !$0.ticked && !$0.isForNextShop() }
        let later = items.filter { $0.isForNextShop() }
        Form {
            if let total = list?.roughTotalPence {
                Section {
                    ValueRow("Items with a price seen", value: "About \(PriceSeen.pounds(total))")
                } footer: {
                    FooterText("A rough total. Loyalty prices and multibuys aren't seen, and items with no price aren't counted.")
                }
                .lookRows()
            }
            if items.isEmpty {
                Section {
                    Text("Nothing on this list").foregroundStyle(Brand.inkMuted)
                }
                .lookRows()
            }
            ForEach(Aisle.allCases, id: \.self) { aisle in
                let inAisle = open.filter { $0.aisle == aisle }
                if !inAisle.isEmpty {
                    Section(aisle.label) {
                        ForEach(inAisle) { item in
                            ShopItemRow(item: item)
                        }
                    }
                    .lookRows()
                }
            }
            if !later.isEmpty {
                Section("For the next shop") {
                    ForEach(later) { item in
                        ShopItemRow(item: item)
                    }
                }
                .lookRows()
            }
            let bought = items.filter(\.ticked)
            if !bought.isEmpty {
                Section("Bought") {
                    ForEach(bought) { item in
                        ShopItemRow(item: item)
                    }
                }
                .lookRows()
            }
        }
        .pushedTitle(shop?.name ?? "No shop yet")
        .comesBackInTheShop()
        .lookPage()
    }
}

/// An item on a shop's list: a tick button, and the item itself, which opens its details.
private struct ShopItemRow: View {
    @Environment(AppModel.self) private var model
    let item: GroceryItem
    @State private var missing = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Button {
                model.setMeals { $0.list.tick(item.id, !item.ticked) }
            } label: {
                // The accent, as the circle on the shopping list and in To do.
                Image(systemName: item.ticked ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(Color.accentColor)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(item.ticked ? "Put \(item.name) back" : "Tick off \(item.name)")

            NavigationLink {
                GroceryItemView(itemID: item.id)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.line)
                        .strikethrough(item.ticked)
                    if let note = item.missedNote() {
                        Text(note).font(.footnote).foregroundStyle(Brand.inkMuted)
                    }
                }
            }
        }
        .swipeActions(edge: .trailing) {
            if !item.ticked { Button("Didn't have it") { missing = true } }
        }
        .asksAboutMissing(item, isPresented: $missing)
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
                let placement = book.shops.placement(for: item, prices: book.prices)
                let why = item.why(calendar: .current)
                Section {
                    Text(item.line)
                    if !why.isEmpty {
                        Text(why).font(.footnote).foregroundStyle(Brand.inkMuted)
                    }
                    Button(item.ticked ? "Put back on the list" : "Tick off") {
                        model.setMeals { $0.list.tick(item.id, !item.ticked) }
                    }
                }
                .lookRows()

                MissedItemSection(item: item)

                if let shop = placement.shop, let url = GroceryLink.url(for: item.name, at: shop) {
                    Section {
                        Link("Find at \(GroceryLink.searchName(for: shop))", destination: url)
                    } footer: {
                        FooterText("Opens \(GroceryLink.searchName(for: shop))'s own search for \"\(item.name)\". Only the item's name goes, and only when you tap.")
                    }
                    .lookRows()
                }

                if !book.shops.shops.isEmpty {
                    Section {
                        Picker("Buy at", selection: Binding<ShopID?>(
                            get: { placement.shop },
                            set: { shop in
                                guard let shop else { return }
                                model.setMeals { book in
                                    book.list.forgetMissed(item.id)
                                    book.shops.move(item, to: shop)
                                }
                            })) {
                            if placement.shop == nil {
                                Text("No shop yet").tag(ShopID?.none)
                            }
                            ForEach(book.shops.shops) { shop in
                                Text(shop.name).tag(ShopID?.some(shop))
                            }
                        }
                        // Plain text: the audit's flow reads these two rows as they stand.
                        if let seen = placement.whySeen() {
                            Text("Cheapest: \(seen)").foregroundStyle(Brand.inkMuted)
                        } else if placement.pricesNotChecked {
                            Text("Prices not checked, so this is the first of your shops").foregroundStyle(Brand.inkMuted)
                        }
                    } footer: {
                        TipText("Choosing a shop here is remembered for this item from now on.")
                    }
                    .lookRows()
                }

                Section {
                    if let label = book.label(for: item.name) {
                        NavigationLink {
                            FoodLabelView(barcode: label.barcode)
                        } label: {
                            Text("Label: \(label.title)")
                        }
                    } else {
                        NavigationLink("Look up its barcode") { FoodLabelsView(standsFor: item.name) }
                    }
                } footer: {
                    FooterText("A product's label gives its allergens, figures and brand, from Open Food Facts.")
                }
                .lookRows()

                Section {
                    TextField("Brand, if it matters", text: $brand)
                        .accessibilityLabel("Brand")
                        .onSubmit { saveBrand() }
                } footer: {
                    TipText("An item with a brand follows your rule for name brands.")
                }
                .lookRows()

                Section {
                    Button("Remove from the list", role: .destructive) {
                        model.setMeals { $0.list.remove(itemID) }
                        dismiss()
                    }
                }
                .lookRows()
            } else {
                Section {
                    NoticeRow("This item is no longer on the list")
                }
                .lookRows()
            }
        }
        .navigationTitle("Item")
        .onAppear {
            // Read again each time: a label looked up from here may have given the item its brand.
            loaded = true
            brand = book.list.items.first { $0.id == itemID }?.brand ?? ""
        }
        .savesAsItGoes(saveBrand)
        .lookPage()
    }

    private func saveBrand() {
        guard let item = model.meals.list.items.first(where: { $0.id == itemID }), brand != item.brand ?? "" else { return }
        model.setMeals { $0.list.setBrand(brand, for: itemID) }
    }
}
