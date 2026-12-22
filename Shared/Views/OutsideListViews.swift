import InglenookCore
import SwiftUI

// Meals and groceries, step 5b (docs/plans/meals.md, section 7): adding to the shopping list by
// voice, through a list outside Inglenook. Off until a list is picked. Each outside list has its
// own setting, and the screen says who will see what before anything is written.

/// Settings, Meals, Add by voice.
struct OutsideListsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            Section {
                Text("Keep the shopping list in step with a list you can add to by voice. Nothing is read or written until you pick a list.")
            }
            RemindersListSection()
        }
        .navigationTitle("Add by voice")
    }
}

/// A Reminders list, for Siri on iPhone, Watch, CarPlay and HomePod.
private struct RemindersListSection: View {
    @Environment(AppModel.self) private var model
    @State private var lists: [DeviceSources.CalendarInfo] = []

    var body: some View {
        let entry = model.meals.outsideList(.reminders)
        let access = entry?.access ?? .bothWays
        Section {
            if let problem = model.remindersListProblem {
                Text(problem)
            } else {
                Picker("List", selection: Binding(
                    get: { entry?.listID ?? "" },
                    set: { id in
                        let name = lists.first { $0.id == id }?.title ?? ""
                        Task { await model.setOutsideList(.reminders, listID: id, name: name, access: access) }
                    })) {
                    Text("None").tag("")
                    ForEach(lists) { list in
                        Text(list.title).tag(list.id)
                    }
                    // A list that has since gone still shows as the choice, so it can be changed.
                    if let entry, !lists.contains(where: { $0.id == entry.listID }) {
                        Text(entry.name).tag(entry.listID)
                    }
                }
                if let entry {
                    Picker("Keep in step", selection: Binding(
                        get: { entry.access },
                        set: { choice in
                            Task { await model.setOutsideList(.reminders, listID: entry.listID, name: entry.name, access: choice) }
                        })) {
                        ForEach(OutsideListAccess.allCases, id: \.self) { choice in
                            Text(choice.label).tag(choice)
                        }
                    }
                    Text(OutsideListKind.reminders.sees(entry.access))
                    if entry.access != .off {
                        Button("Check now") { Task { await model.syncOutsideLists() } }
                    }
                    if let note = model.outsideListNotes[OutsideListKind.reminders.rawValue] {
                        Text(note)
                    }
                }
            }
        } header: {
            Text("Reminders")
        } footer: {
            FooterText(entry == nil
                ? "Pick a list of its own for shopping, such as Groceries. Then say \"Siri, add milk to the Groceries list\" on an iPhone, a Watch or a HomePod."
                : "Say \"Siri, add milk to the \(entry?.name ?? "Groceries") list\". It appears here the next time Inglenook is open. Its items stay off To do.")
        }
        .task { lists = model.sources.writableReminderLists() }
    }
}
