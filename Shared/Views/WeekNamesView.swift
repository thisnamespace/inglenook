import InglenookCore
import SwiftUI

/// Settings, Week names: names that take turns week by week, for two-week timetables and shared care.
struct WeekNamesView: View {
    @Environment(AppModel.self) private var model

    private var cycle: WeekCycle { model.vault.weekCycle }

    var body: some View {
        Form {
            Section {
                Toggle("Week names", isOn: Binding(
                    get: { cycle.on },
                    set: { on in model.setWeekCycle { $0.on = on } }))
            } footer: {
                FooterText("For a two-week timetable or shared care. The name shows beside the date on Today and the Board.")
            }

            if cycle.on {
                Section {
                    ForEach(Array(cycle.names.enumerated()), id: \.offset) { index, name in
                        HStack {
                            WeekNameField(index: index, name: name) { rename(at: index, to: $0) }
                            if cycle.names.count > WeekCycle.minNames {
                                Button("Remove", role: .destructive) { remove(at: index) }
                                    .buttonStyle(.borderless)
                                    .accessibilityLabel("Remove \(name)")
                            }
                        }
                    }
                    if cycle.names.count < WeekCycle.maxNames {
                        Button("Add a name") {
                            model.setWeekCycle { $0 = $0.renamed($0.names + [WeekCycle.fallbackName($0.names.count)]) }
                        }
                    }
                } header: {
                    Text("Names, in order")
                } footer: {
                    FooterText("Up to \(WeekCycle.maxNames) names of up to \(WeekCycle.maxNameLength) letters each.")
                }

                Section {
                    // By position, so two weeks given the same name can still be told apart.
                    Picker("This week is", selection: Binding(
                        get: { cycle.index(on: Date(), calendar: .current) },
                        set: { index in
                            model.setWeekCycle { $0 = $0.anchored(to: Date(), index: index, calendar: .current) }
                        })) {
                        ForEach(Array(cycle.names.enumerated()), id: \.offset) { index, name in
                            Text(name).tag(index)
                        }
                    }
                } footer: {
                    FooterText("After a holiday, set this week again if the school starts the cycle afresh.")
                }

                Section {
                    FooterText(model.vault.briefing.level == .details
                               ? "The widget and the morning notification say this week's name."
                               : "The widget and the morning notification say this week's name only when Briefing is set to Titles, times and names.")
                }
            }
        }
        .navigationTitle("Week names")
    }

    private func rename(at index: Int, to text: String) {
        model.setWeekCycle { cycle in
            var names = cycle.names
            guard names.indices.contains(index) else { return }
            names[index] = text
            cycle = cycle.renamed(names)
        }
    }

    private func remove(at index: Int) {
        model.setWeekCycle { cycle in
            var names = cycle.names
            guard names.indices.contains(index), names.count > WeekCycle.minNames else { return }
            names.remove(at: index)
            cycle = cycle.renamed(names)
        }
    }
}

/// One name, kept as typed while it is edited and saved when editing ends, so a space between
/// two words isn't trimmed away before the second is typed.
private struct WeekNameField: View {
    let index: Int
    let name: String
    let save: (String) -> Void
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("Name", text: $draft)
            .focused($focused)
            .accessibilityLabel("Name of week \(index + 1)")
            .onAppear { draft = name }
            .onChange(of: name) { _, saved in draft = saved }
            .onSubmit { commit() }
            .onChange(of: focused) { _, now in if !now { commit() } }
            .onDisappear { commit() }
    }

    private func commit() {
        guard draft != name else { return }
        save(draft)
        // A tidied name that comes back the same as before doesn't change `name`, so show it again here.
        draft = name
    }
}
