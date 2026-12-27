import InglenookCore
import SwiftUI

/// Family, Meals: one meal week and one recipe book shared with the family, off until each adult
/// switches it on. Allergies, portions and prices stay on each phone.
struct FamilyMealsChoiceSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section {
            Toggle("Share meals with the family", isOn: Binding(get: { model.vault.family?.sharing.meals == true },
                                                                set: { on in Task { await model.setFamilyMeals(on) } }))
            ForEach(model.familyActivity.mealsKeptBack, id: \.self) { NoticeRow($0, kind: .note) }
        } header: {
            SectionHeader("Meals")
        } footer: {
            FooterText("The week's meals, recipes and who eats elsewhere, the same on both phones once you both switch it on. Allergies, portions and prices stay on each phone, and each phone checks a dish against the allergies it knows.")
        }
        .lookRows()
    }
}

/// On the meal week: what a brain changed that the family hasn't seen, until the user taps Share
/// (rule 4). Shown only while something waits.
struct FamilyHeldMealsSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let held = model.vault.family?.heldMealCount ?? 0
        if held > 0 {
            Section {
                Text(held == 1 ? "1 change Inglenook made isn't shared with your family yet."
                               : "\(held) changes Inglenook made aren't shared with your family yet.")
                    .fixedSize(horizontal: false, vertical: true)
                Button("Share with your family") { Task { await model.shareHeldFamilyMeals() } }
            } footer: {
                FooterText("Your family sees them once you tap Share. Until then they're only on this phone.")
            }
            .lookRows()
        }
    }
}
