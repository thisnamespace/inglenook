import InglenookCore
import SwiftUI

/// What Home shows, Extra support: an accessibility add-on, off until switched on, with a switch per
/// feature. A feature that is off is absent from the rest of Inglenook, not greyed out. Free.
struct ExtraSupportView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List {
            Section {
                Toggle("Extra support", isOn: Binding(
                    get: { model.extraSupport.isOn },
                    set: { on in Task { await model.setExtraSupport(on: on) } }))
            } footer: {
                FooterText("Extra help with remembering and starting things. Designed with ADHD in mind, and free. "
                    + "Inglenook never asks about a diagnosis and keeps none: it only remembers which of these are switched on, in the vault on this device.")
            }
            .lookRows()

            if model.extraSupport.isOn {
                ForEach(ExtraSupportFeature.allCases) { feature in
                    Section {
                        Toggle(feature.title, isOn: Binding(
                            get: { model.extraSupport.has(feature) },
                            set: { on in Task { await model.setExtraSupport(feature, on: on) } }))
                    } footer: {
                        FooterText(feature.detail)
                    }
                    .lookRows()
                }
            }
        }
        .pushedTitle("Extra support")
        .lookPage()
    }
}

/// The one setup question, shown on Home until it is answered. Not now, in its menu, is as good an answer as Yes, and What
/// Home shows has it either way.
struct HomeExtraSupportCard: View {
    @Environment(AppModel.self) private var model
    let card: HomeCard?

    var body: some View {
        if !model.extraSupport.asked {
            HomeNote(card, title: "Do you want extra help with remembering and starting things?", lines: [HomeNoteLine(words: "Designed with ADHD in mind")],
                     also: [HomeNoteChoice("Not now", "clock") { Task { await model.setExtraSupport(on: false) } }]) {
                Button("Yes, switch it on") { Task { await model.setExtraSupport(on: true) } }
            }
        }
    }
}
