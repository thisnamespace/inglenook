import InglenookCore
import SwiftUI

/// Settings, Week names: names that take turns week by week, for two-week timetables and shared care.
struct WeekNamesView: View {
    @Environment(AppModel.self) private var model
    @State private var newName = ""

    private var cycle: WeekCycle { model.vault.weekCycle }

    var body: some View {
        Form {
            Section {
                Toggle("Week names", isOn: Binding(
                    get: { cycle.on },
                    set: { on in model.setWeekCycle { $0.on = on } }))
                FamilySettingNote(.weekNames)
            } footer: {
                FooterText("For a two-week timetable or shared care. The name shows beside the date on the Board, and when you open Today in full.")
            }
            .lookRows()

            if cycle.on {
                Section {
                    let removable = cycle.names.count > WeekCycle.minNames
                    ForEach(Array(cycle.names.enumerated()), id: \.offset) { index, name in
                        HStack {
                            WeekNameField(index: index, name: name) { rename(at: index, to: $0) }
                            #if os(macOS)
                            // The Mac has no swipe, so the button stays, as in Shortcuts it may open.
                            if removable {
                                Button(role: .destructive) { remove(at: index) } label: {
                                    Label("Remove \(name)", systemImage: "minus.circle")
                                }
                                .labelStyle(.iconOnly)
                                .buttonStyle(.borderless)
                            }
                            #endif
                        }
                        .contextMenu {
                            if removable {
                                Button("Remove \(name)", role: .destructive) { remove(at: index) }
                            }
                        }
                        .deleteDisabled(!removable)
                    }
                    // Highest first, so each offset still points at its own name.
                    .onDelete { offsets in offsets.sorted(by: >).forEach(remove(at:)) }
                    if cycle.names.count < WeekCycle.maxNames {
                        AddRow("Another name", text: $newName, addLabel: "Add a name", add: addName)
                    }
                } header: {
                    SectionHeader("Names, in order")
                } footer: {
                    FooterText("Up to \(WeekCycle.maxNames) names of up to \(WeekCycle.maxNameLength) letters each."
                        + (cycle.names.count > WeekCycle.minNames ? " Swipe a name to remove it." : ""))
                }
                .lookRows()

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
                    TipText("After a holiday, set this week again if the school starts the cycle afresh.")
                }
                .lookRows()

                Section {
                    FooterText(model.vault.briefing.level == .details
                               ? "The widget and the morning notification say this week's name."
                               : "The widget and the morning notification say this week's name only when Briefing is set to Titles, times and names.")
                }
                .lookRows()
            }
        }
        .navigationTitle("Week names")
        .lookPage()
    }

    private func rename(at index: Int, to text: String) {
        model.setWeekCycle { cycle in
            var names = cycle.names
            guard names.indices.contains(index) else { return }
            names[index] = text
            cycle = cycle.renamed(names)
        }
    }

    private func addName() {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, cycle.names.count < WeekCycle.maxNames else { return }
        model.setWeekCycle { $0 = $0.renamed($0.names + [name]) }
        newName = ""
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
