import InglenookCore
import SwiftUI

// Things the family usually buys (`UsualBuys`): a list they make, offered on the shopping list and when
// it is built from the meals. A tap adds one; nothing goes on by itself.

/// What they usually buy that isn't on the list yet. Draws nothing when there is nothing to offer.
struct UsualBuysSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let offered = model.meals.usualsToOffer
        if !offered.isEmpty {
            Section {
                ForEach(offered, id: \.self) { name in
                    Button { add([name]) } label: {
                        Label(name, systemImage: "plus.circle")
                    }
                    .accessibilityLabel("Add \(name) to the list")
                }
                if offered.count > 1 {
                    Button("Add all \(offered.count)") { add(offered) }
                        .accessibilityIdentifier("usual-add-all")
                }
            } header: {
                SectionHeader("Usually buy")
            } footer: {
                TipText("Tap what you need this time.")
            }
            .lookRows()
        }
    }

    private func add(_ names: [String]) {
        model.setMeals { _ = $0.list.add(names, reason: .added(by: nil)) }
    }
}

/// The way to the list itself, from the shopping list and What Inglenook knows.
struct UsualBuysLink: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationLink {
            UsualBuysView()
        } label: {
            ValueRow("Usually buy", value: model.meals.usuals.isEmpty ? "Nothing" : String(model.meals.usuals.count))
        }
    }
}

/// Says, on an item's menu, that they usually buy it, or no longer do.
struct UsualBuyButton: View {
    @Environment(AppModel.self) private var model
    let name: String

    var body: some View {
        let usual = model.meals.isUsual(name)
        Button(usual ? "Don't offer this again" : "We usually buy this") {
            model.setMeals { book in
                if usual { book.removeUsual(name) } else { book.addUsual(name) }
            }
        }
    }
}

/// What the family usually buys, to add to and remove from.
struct UsualBuysView: View {
    @Environment(AppModel.self) private var model
    @State private var newItem = ""

    var body: some View {
        let usuals = model.meals.usuals
        Form {
            Section {
                AddRow("Something you usually buy, such as milk", text: $newItem, addLabel: "Add to what you usually buy",
                       wraps: true, fieldLabel: "Something you usually buy", add: add)
            }
            .lookRows()
            Section {
                if usuals.isEmpty {
                    Text("Nothing yet").foregroundStyle(Brand.inkMuted)
                }
                ForEach(usuals, id: \.self) { Text($0) }
                    .onDelete { offsets in
                        let gone = offsets.compactMap { usuals.indices.contains($0) ? usuals[$0] : nil }
                        model.setMeals { book in gone.forEach { book.removeUsual($0) } }
                    }
            } footer: {
                FooterText("Offered on the shopping list whenever they aren't on it. Nothing is added until you tap. Swipe to remove one.")
            }
            .lookRows()
        }
        .pushedTitle("Usually buy")
        .lookPage()
    }

    private func add() {
        let name = newItem.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        model.setMeals { _ = $0.addUsual(name) }
        newItem = ""
    }
}
