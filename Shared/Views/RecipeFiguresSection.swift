import InglenookCore
import SwiftUI

/// On a recipe: what one adult portion holds, for an adult who tracks a figure on this device. Out of sight
/// while health numbers are hidden, and never there for a child.
struct RecipeFiguresSection: View {
    @Environment(AppModel.self) private var model
    /// The recipe as it stands in the form, so the figures follow a change to it.
    let ingredients: [Ingredient]
    let serves: Int

    var body: some View {
        if !model.numbersHidden,
           let figures = RecipeFigures(for: Recipe(title: "", serves: serves, ingredients: ingredients), people: model.trackedPeople, in: model.meals) {
            Section {
                ForEach(figures.rows) { row in
                    ValueRow(row.pick.label, value: "About \(row.text)")
                }
            } header: {
                SectionHeader("In one adult portion")
            } footer: {
                FooterText("Worked out on this device \(figures.coverage ?? "from every ingredient"). A guide, not advice. Shown because you track these in Settings, Meals.")
            }
            .lookRows()
        }
    }
}
