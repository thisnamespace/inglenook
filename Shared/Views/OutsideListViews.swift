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
            .lookRows()
            RemindersListSection()
            HomeAssistantListSection()
        }
        .scrollDismissesKeyboard(.immediately)
        .pushedTitle("Add by voice")
        .lookPage()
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
                NoticeRow(problem, kind: .warning)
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
                    // Who sees what, said before anything is written.
                    NoticeRow(OutsideListKind.reminders.sees(entry.access))
                    if entry.access != .off {
                        Button("Check now") { Task { await model.syncOutsideLists() } }
                    }
                    if let note = model.outsideListNotes[OutsideListKind.reminders.rawValue] {
                        NoticeRow(note)
                    }
                }
            }
        } header: {
            SectionHeader("Reminders")
        } footer: {
            FooterText(entry == nil
                ? "Pick a list of its own for shopping, such as Groceries. Then say \"Siri, add milk to the Groceries list\" on an iPhone, a Watch or a HomePod."
                : "Say \"Siri, add milk to the \(entry?.name ?? "Groceries") list\". It appears here the next time Inglenook is open. Its items stay off To do.")
        }
        .task { lists = model.sources.writableReminderLists() }
        .lookRows()
    }
}

/// A to-do list in Home Assistant, which is how Alexa's shopping list is reached. Inglenook talks
/// only to the address typed here, with the user's token, and never to Amazon (rule 1).
private struct HomeAssistantListSection: View {
    @Environment(AppModel.self) private var model
    @State private var host = ""
    @State private var token = ""
    @State private var lists: [HomeAssistantList] = []
    @State private var problem: String?
    @State private var busy = false
    @State private var confirmingDisconnect = false

    var body: some View {
        let entry = model.meals.outsideList(.homeAssistant)
        let ready = model.homeAssistantReady
        Section {
            if !ready {
                FamilyHomeAddressOffer { host = $0 }
                // Short, so it isn't cut off at the largest text sizes: the example is in the footer.
                TextField("Address", text: $host)
                    .accessibilityLabel("Home Assistant address")
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    #endif
                SecureField("Token", text: $token)
                    .accessibilityLabel("Home Assistant long-lived access token")
                Button(busy ? "Connecting" : "Connect") { connect() }
                    .disabled(busy || host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                              || token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } else {
                AddressRow("Address", address: model.vault.homeAssistantHost)
                Picker("List", selection: Binding(
                    get: { entry?.listID ?? "" },
                    set: { id in
                        let name = lists.first { $0.entity == id }?.name ?? ""
                        Task { await model.setOutsideList(.homeAssistant, listID: id, name: name, access: entry?.access ?? .bothWays) }
                    })) {
                    Text("None").tag("")
                    ForEach(lists) { list in
                        Text(list.name).tag(list.entity)
                    }
                    if let entry, !lists.contains(where: { $0.entity == entry.listID }) {
                        Text(entry.name).tag(entry.listID)
                    }
                }
                if let entry {
                    Picker("Keep in step", selection: Binding(
                        get: { entry.access },
                        set: { choice in
                            Task { await model.setOutsideList(.homeAssistant, listID: entry.listID, name: entry.name, access: choice) }
                        })) {
                        ForEach(OutsideListAccess.allCases, id: \.self) { choice in
                            Text(choice.label).tag(choice)
                        }
                    }
                    NoticeRow(OutsideListKind.homeAssistant.sees(entry.access))
                    if entry.access != .off {
                        Button("Check now") { Task { await model.syncOutsideLists() } }
                    }
                    if let note = model.outsideListNotes[OutsideListKind.homeAssistant.rawValue] {
                        NoticeRow(note)
                    }
                }
                Button("Find lists again") { Task { await loadLists() } }
                Button("Disconnect Home Assistant", role: .destructive) { confirmingDisconnect = true }
            }
            if let problem {
                NoticeRow(problem, kind: .problem)
            }
            HowThisWorksLink(ready ? "How Alexa adds to the list" : "Setting up Home Assistant", paragraphs: ready
                ? ["Pick Alexa's shopping list, then say \"Alexa, add milk to my shopping list\".",
                   "It appears here the next time Inglenook is open and can reach your Home Assistant.",
                   "To stop Alexa seeing the list, choose Voice adds only or Off.",
                   "Inglenook talks only to your Home Assistant, never to Amazon."]
                : ["For Echo devices. The address is your Home Assistant's, such as homeassistant.local:8123, and the token is a long-lived access token.",
                   "Make the token in Home Assistant under your profile, Security.",
                   "Home Assistant 2026.7 or later shows Alexa's shopping list as a to-do list through its Alexa Devices integration.",
                   "Inglenook talks only to your Home Assistant, never to Amazon.",
                   "That integration rests on an Amazon interface that isn't published, so it may stop working without notice."])
        } header: {
            SectionHeader("Alexa, through Home Assistant")
        } footer: {
            FooterText(ready
                ? "Say \"Alexa, add milk to my shopping list\", and it appears here the next time Inglenook can reach your Home Assistant."
                : "For Echo devices, with your Home Assistant's address and a token. Inglenook talks only to your Home Assistant, never to Amazon.")
        }
        .task { if ready { await loadLists() } }
        .confirmationDialog("Disconnect Home Assistant?", isPresented: $confirmingDisconnect, titleVisibility: .visible) {
            Button("Disconnect", role: .destructive) {
                Task {
                    await model.disconnectHomeAssistant()
                    lists = []
                    problem = nil
                }
            }
        } message: {
            Text("Inglenook forgets the token and stops reading the list. Items on both lists stay where they are.")
        }
        .lookRows()
    }

    private func connect() {
        busy = true
        Task {
            problem = await model.connectHomeAssistant(host: host, token: token)
            token = ""
            busy = false
            if problem == nil { await loadLists() }
        }
    }

    private func loadLists() async {
        do {
            lists = try await model.homeAssistantLists()
            problem = lists.isEmpty && !model.isUITest ? "Home Assistant has no to-do lists yet." : nil
        } catch {
            problem = "The lists couldn't be read. Check the address and that this device can reach your Home Assistant."
        }
    }
}
