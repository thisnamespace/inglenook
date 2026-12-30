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

/// The one setup question, shown on Today until it is answered. Not now is as good an answer as Yes.
struct ExtraSupportQuestion: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section {
            Text("Do you want extra help with remembering and starting things?")
            Button("Yes, switch it on") { Task { await model.setExtraSupport(on: true) } }
            Button("Not now") { Task { await model.setExtraSupport(on: false) } }
        } footer: {
            FooterText("Extra support is designed with ADHD in mind. You can change this in What Home shows, under your face on Home.")
        }
        .lookRows()
    }
}
