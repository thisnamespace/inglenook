import InglenookCore
import SwiftUI

/// What the reminder form starts from, wrapped so a sheet can be presented for it.
struct ReminderSeed: Identifiable {
    let id = UUID()
    /// Nil for a new reminder.
    var existing: FamilyReminder?
    /// For a new reminder: whose list to offer first.
    var person: String?
    /// For a new reminder from Siri: what was said, and how often it repeats.
    var title: String?
    var repeats: ReminderRepeat?
}

/// Reminders and chores, read from the device's Reminders and sorted into sections by when they
/// are due, by whose they are or by list.
/// Everything here is the user's own action: no brain, nothing to confirm.
struct ToDoView: View {
    @Environment(AppModel.self) private var model
    /// Goes up each time Find is chosen from the menu or with Command-F.
    var findRequest = 0
    @State private var person: String?
    @State private var seed: ReminderSeed?
    @State private var error: String?
    @State private var search = ""
    @State private var findHandled = 0
    @FocusState private var searchFocused: Bool
    /// The row at the foot of the list: a title typed there is added on Return.
    @State private var quickTitle = ""
    @FocusState private var quickFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The sections with only the reminders that match the search, by title or by whose they are.
    private func matching(_ groups: [ToDoGroup]) -> [ToDoGroup] {
        let query = search.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return groups }
        return groups.compactMap { group in
            var group = group
            group.items = group.items.filter {
                $0.title.localizedStandardContains(query) || ($0.person ?? $0.listTitle).localizedStandardContains(query)
            }
            return group.items.isEmpty ? nil : group
        }
    }

    var body: some View {
        let filters = ToDoBoardBuilder.filters(people: model.vault.people, reminders: model.reminders)
        // A filter that no longer applies, such as after the last of someone's reminders is done, falls back to All.
        let shown = person.flatMap { filters.contains($0) ? $0 : nil }
        let board = model.toDoBoard(for: shown)
        // Grouped as the person last chose. The choice is in the vault; the reminders are read live (rule 6).
        let grouping = model.vault.app.toDoGrouping
        let sections = matching(ToDoBoardBuilder.groups(of: board, by: grouping, people: model.vault.people))
        // With everything on screen in one list, its name on every row says nothing. Nor does it
        // under a header that names the list, or a name under a header that names the person.
        let showsList = grouping != .list && Set(sections.flatMap(\.items).map(\.listTitle)).count > 1

        NavigationStack {
            List {
                if !model.remindersOn {
                    Section {
                        EmptyState(
                            title: "Reminders are off",
                            systemImage: "checklist",
                            message: "Turn them on in Settings, Connections. Inglenook reads them on this device only.")
                        NavigationLink("Open Reminders in Connections") {
                            ConnectorView(manifest: ConnectorManifest.manifest(for: .reminders))
                        }
                    }
                } else {
                    TaskTimerSection(onError: { error = $0 })

                    if !board.sections.isEmpty || !search.isEmpty {
                        Section { searchField }
                    }

                    if !filters.isEmpty {
                        Section {
                            Picker("Show", selection: Binding(get: { shown }, set: { person = $0 })) {
                                Text("All").tag(String?.none)
                                ForEach(filters, id: \.self) { name in
                                    Text(name).tag(String?.some(name))
                                }
                            }
                        }
                    }

                    if board.sections.isEmpty {
                        Section {
                            EmptyState(
                                title: "Nothing to do",
                                systemImage: "checkmark.circle",
                                message: model.canWriteReminders
                                    ? "Add a reminder or a chore, here or with the plus button."
                                    : "Reminders you add in Apple's Reminders app show here.")
                            if model.canWriteReminders {
                                Button("Add a reminder") { seed = ReminderSeed(person: newPerson(shown)) }
                            }
                        }
                    }

                    if !board.sections.isEmpty && sections.isEmpty {
                        Section {
                            EmptyState(title: "No matches", systemImage: "magnifyingglass",
                                       message: "No reminder or chore matches \u{201C}\(search)\u{201D}.")
                        }
                    }

                    ForEach(sections) { section in
                        Section {
                            ForEach(section.items) { reminder in
                                ReminderRow(
                                    reminder: reminder,
                                    showsList: showsList,
                                    showsPerson: grouping == .dueDate,
                                    showsRunningTimer: true,
                                    onEdit: { seed = ReminderSeed(existing: reminder) },
                                    onError: { error = $0 })
                            }
                        } header: {
                            SectionHeader(section.title)
                        }
                    }

                    // As at the foot of a list in Apple's Reminders: type a title, press Return.
                    // The person's own words and their own act, written the way the form writes one.
                    if model.canWriteReminders, search.isEmpty, !board.sections.isEmpty {
                        Section {
                            TextField("New reminder", text: $quickTitle)
                                .focused($quickFocused)
                                .submitLabel(.done)
                                .onSubmit { addQuick(for: newPerson(shown)) }
                        } footer: {
                            TipText("Press Return to add it, with no date. The plus button has the rest.")
                        }
                    }

                    if !model.canWriteReminders {
                        Section {
                            Label("Reminders are set to read only in Inglenook, so nothing can be added or ticked off here. Change it in Settings, Connections.",
                                  systemImage: "lock")
                        }
                    }
                }
            }
            .navigationTitle("To do")
            .safeAreaInset(edge: .bottom) {
                if let award = model.lastStar {
                    StarBanner(award: award)
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.default, value: model.lastStar?.id)
            .sensoryFeedback(trigger: model.lastStar?.id) { _, awarded in awarded == nil ? nil : .success }
            .asksFromHere()
            .toolbar {
                if model.remindersOn {
                    groupMenu(grouping)
                }
                if model.canWriteReminders {
                    Button {
                        seed = ReminderSeed(person: newPerson(shown))
                    } label: {
                        Label("Add reminder", systemImage: "plus")
                    }
                    .keyboardShortcut("n")
                }
            }
            .sheet(item: $seed) { seed in
                ReminderEditorView(seed: seed)
            }
            .refreshable { await model.refreshReminders() }
            // Find from the menu, or Command-F, puts the cursor in the search field. The view may be
            // new, so look at the first value too, and act on each request once.
            .onChange(of: findRequest, initial: true) { _, request in
                guard request != findHandled else { return }
                findHandled = request
                searchFocused = true
            }
            // From Siri's "Add a chore". The form opens filled in; nothing is saved until you tap Add.
            .onChange(of: IntentInbox.shared.pendingChore, initial: true) { _, chore in
                guard let chore else { return }
                IntentInbox.shared.pendingChore = nil
                if model.canWriteReminders {
                    seed = ReminderSeed(title: chore, repeats: .weekly)
                } else {
                    error = "Inglenook can't add reminders. Set Reminders to Read and write in Settings, Connections."
                }
            }
            .alert("That didn't work", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") { error = nil }
            } message: {
                Text(error ?? "")
            }
        }
    }
}

extension ToDoView {
    /// Whose list a new reminder is offered for: the person shown, or no one for All and Everyone.
    private func newPerson(_ shown: String?) -> String? {
        shown == ToDoBoardBuilder.everyone ? nil : shown
    }

    /// Adds what was typed at the foot of the list, in the list the form would start on, with no
    /// date. The field keeps the cursor, so several can be typed one after another.
    private func addQuick(for person: String?) {
        let draft = ReminderDraft(title: quickTitle.trimmingCharacters(in: .whitespacesAndNewlines))
        guard draft.problems.isEmpty else { return }
        do {
            _ = try model.saveReminder(
                draft, listID: model.sources.reminderListID(forPerson: person, personTags: model.vault.personTags))
            quickTitle = ""
            quickFocused = true
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// The sections To do is sorted into: by due date, by person or by list. The choice is one of
    /// the app's own settings, so it is kept in the vault and nowhere else (rule 10).
    private func groupMenu(_ grouping: ToDoGrouping) -> some View {
        Menu {
            Picker("Group by", selection: Binding(
                get: { grouping },
                set: { choice in model.update { $0.app.toDoGrouping = choice } })) {
                ForEach(ToDoGrouping.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.inline)
        } label: {
            Label("Group by", systemImage: "square.grid.3x1.below.line.grid.1x2")
        }
        .accessibilityValue(grouping.label)
    }

    /// Inglenook's own field, not `.searchable`: the system's field clips its text at the largest
    /// sizes, and Apple's accessibility audit fails it (as with `EmptyState`).
    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("Search", text: $search)
                .focused($searchFocused)
                .submitLabel(.search)
                .autocorrectionDisabled()
            if !search.isEmpty {
                Button {
                    search = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Clear search")
            }
        }
    }
}

/// One reminder: a circle to tick it off, its title, then when it's due, whose it is and how
/// often it repeats.
struct ReminderRow: View {
    @Environment(AppModel.self) private var model
    let reminder: FamilyReminder
    /// False where every row on screen is in the same list, so its name isn't repeated.
    var showsList = true
    /// False under a header that already says whose it is.
    var showsPerson = true
    /// True on To do, where a row with the timer running on it says so with a button.
    var showsRunningTimer = false
    /// Set where tapping the title should open the form.
    var onEdit: (() -> Void)?
    let onError: (String) -> Void
    @State private var choosingTimer = false

    private var detail: String {
        var parts: [String] = []
        if let due = ToDoBoardBuilder.dueLabel(for: reminder, now: Date(), calendar: .current) { parts.append(due) }
        if let person = reminder.person {
            if showsPerson { parts.append(person) }
        } else if showsList, !reminder.listTitle.isEmpty {
            parts.append(reminder.listTitle)
        }
        if reminder.isChore { parts.append(reminder.repeats.label) }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Button(action: toggleDone) {
                Image(systemName: reminder.isDone ? "checkmark.circle.fill" : "circle")
                    .imageScale(.large)
                    .symbolEffect(.bounce, value: reminder.isDone)
            }
            .sensoryFeedback(trigger: reminder.isDone) { _, done in done ? .success : nil }
            .buttonStyle(.borderless)
            .disabled(!model.canWriteReminders)
            .accessibilityLabel(reminder.isDone ? "Mark \(reminder.title) as not done" : "Mark \(reminder.title) as done")

            if let onEdit, model.canWriteReminders, !reminder.isDone {
                Button(action: onEdit) { text }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens it to change")
            } else {
                text
            }

            // Only while a timer is running on this to-do: the way to see it, change it or stop it.
            if showsRunningTimer, timerIsOnThis {
                Button {
                    choosingTimer = true
                } label: {
                    Image(systemName: "timer")
                        .imageScale(.large)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Timer running on \(reminder.title)")
                .accessibilityHint("Changes or stops it")
            }
        }
        // Swipe right to tick off, as in Apple's Reminders.
        .swipeActions(edge: .leading) {
            if model.canWriteReminders {
                Button(reminder.isDone ? "Not done" : "Done", systemImage: reminder.isDone ? "circle" : "checkmark.circle",
                       action: toggleDone)
                    .tint(.accentColor)
            }
            if !reminder.isDone {
                Button("Timer", systemImage: "timer") { choosingTimer = true }
            }
        }
        // No full swipe: deleting a chore removes every repeat of it.
        .swipeActions(allowsFullSwipe: false) {
            if model.canWriteReminders {
                Button("Delete", role: .destructive, action: delete)
            }
        }
        // The same actions as the swipes, for a long press or a right click.
        .contextMenu {
            if !reminder.isDone {
                Button("Start a timer", systemImage: "timer") { choosingTimer = true }
            }
            if model.canWriteReminders {
                Button(reminder.isDone ? "Mark as not done" : "Mark as done",
                       systemImage: reminder.isDone ? "circle" : "checkmark.circle", action: toggleDone)
                if let onEdit, !reminder.isDone {
                    Button("Edit", systemImage: "pencil", action: onEdit)
                }
                Button("Delete", systemImage: "trash", role: .destructive, action: delete)
            }
            // Part of Extra support, and only with an AI model: Ask drafts the steps as reminders,
            // each waiting for a tap.
            if model.brainAvailable(for: .breakDown), model.extraSupport.has(.breakDown), !reminder.isDone,
               let prompt = DayShaping.breakDown(title: reminder.title) {
                Button("Break this down", systemImage: "list.bullet.indent") {
                    IntentInbox.shared.pendingAsk = HandedAsk(prompt, for: .breakDown)
                }
            }
        }
        // A timer is the person's own tap and changes nothing in Reminders.
        .confirmationDialog("Timer on \(reminder.title)", isPresented: $choosingTimer, titleVisibility: .visible) {
            ForEach(TaskTimer.presets, id: \.self) { minutes in
                Button("\(minutes) minutes") { Task { await model.startTimer(on: reminder, minutes: minutes) } }
            }
            if timerIsOnThis {
                Button("Stop the timer") { Task { await model.stopTimer() } }
            }
        } message: {
            Text(model.taskTimer == nil ? "It shows on Today and on the Lock Screen while it runs."
                                        : "This takes the place of the timer already running.")
        }
    }

    private var timerIsOnThis: Bool { model.taskTimer?.reminderID == reminder.id }

    private func toggleDone() {
        do { try model.setReminder(reminder, done: !reminder.isDone) } catch { onError(error.localizedDescription) }
    }

    private func delete() {
        do { try model.deleteReminder(reminder) } catch { onError(error.localizedDescription) }
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(reminder.title)
                .strikethrough(reminder.isDone)
            if !detail.isEmpty {
                Text(detail).font(.footnote).foregroundStyle(Brand.inkMuted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// The form for a new reminder or chore, or for changing one.
struct ReminderEditorView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    /// The reminder being changed. Nil for a new one.
    let existingID: String?
    let person: String?
    /// True when this reminder already has a rule Inglenook doesn't offer.
    let offersOtherRepeat: Bool
    @State private var title: String
    @State private var hasDue: Bool
    @State private var hasTime: Bool
    @State private var due: Date
    @State private var repeats: ReminderRepeat
    @State private var listID: String
    @State private var error: String?
    /// The form as it opened, so a lock keeps a change to a reminder only once there is one. Nil for
    /// a form put back after a lock, which was worth keeping then and still is.
    private let started: KeptReminder?

    init(seed: ReminderSeed) {
        let opened = KeptReminder(
            existingID: seed.existing?.id, person: seed.person, title: seed.existing?.title ?? seed.title ?? "",
            hasDue: seed.existing?.due != nil, hasTime: seed.existing?.dueHasTime ?? false,
            due: seed.existing?.due ?? QuickEntry.nextHour(after: Date(), calendar: .current),
            repeats: seed.existing?.repeats ?? seed.repeats ?? .never, listID: seed.existing?.listID ?? "")
        self.init(kept: opened, started: opened)
    }

    /// The form as it was left when Inglenook locked.
    init(kept: KeptReminder) {
        self.init(kept: kept, started: nil)
    }

    private init(kept: KeptReminder, started: KeptReminder?) {
        existingID = kept.existingID
        person = kept.person
        offersOtherRepeat = (started ?? kept).repeats == .other
        self.started = started
        _title = State(initialValue: kept.title)
        _hasDue = State(initialValue: kept.hasDue)
        _hasTime = State(initialValue: kept.hasTime)
        _due = State(initialValue: kept.due)
        _repeats = State(initialValue: kept.repeats)
        _listID = State(initialValue: kept.listID)
    }

    private var draft: ReminderDraft {
        ReminderDraft(title: title, due: hasDue ? due : nil, dueHasTime: hasDue && hasTime, repeats: repeats)
    }

    /// The form as it stands, for keeping across a lock.
    private var kept: KeptReminder {
        KeptReminder(existingID: existingID, person: person, title: title, hasDue: hasDue, hasTime: hasTime, due: due,
                     repeats: repeats, listID: listID)
    }

    /// The usual choices, plus "Repeats" when this reminder already has a rule Inglenook doesn't offer.
    private var repeatChoices: [ReminderRepeat] {
        ReminderRepeat.choices + (offersOtherRepeat ? [.other] : [])
    }

    var body: some View {
        let lists = model.sources.writableReminderLists()
        NavigationStack {
            Form {
                if !model.canWriteReminders {
                    Section {
                        Label("Reminders aren't set to read and write in Inglenook. Change it in Settings, Connections.",
                              systemImage: "lock")
                    }
                }

                Section {
                    TextField("Title", text: $title)
                    Toggle("Due date", isOn: $hasDue)
                    if hasDue {
                        Toggle("At a time", isOn: $hasTime)
                        DatePicker("Due", selection: $due, displayedComponents: hasTime ? [.date, .hourAndMinute] : [.date])
                    }
                }

                Section {
                    Picker("Repeats", selection: $repeats) {
                        ForEach(repeatChoices, id: \.self) { choice in
                            Text(choice.label).tag(choice)
                        }
                    }
                    if repeats != .never && !hasDue {
                        Label("Something that repeats needs a first date.", systemImage: "exclamationmark.triangle")
                    }
                } footer: {
                    TipText("A chore is a reminder that repeats.")
                }

                if !lists.isEmpty {
                    Section {
                        Picker("List", selection: $listID) {
                            ForEach(lists) { list in
                                Text(label(for: list)).tag(list.id)
                            }
                        }
                    } footer: {
                        FooterText("A list you share in Apple's Reminders app reaches the family through iCloud. Inglenook sends nothing itself.")
                    }
                }

                if let error {
                    Section { Label(error, systemImage: "exclamationmark.octagon") }
                }
            }
            .navigationTitle(existingID == nil ? "New reminder" : "Reminder")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(existingID == nil ? "Add" : "Save") { save() }
                        .disabled(!model.canWriteReminders || !draft.problems.isEmpty)
                }
            }
            .onAppear {
                if listID.isEmpty {
                    listID = model.sources.reminderListID(forPerson: person, personTags: model.vault.personTags) ?? ""
                }
            }
            // Picking a repeat turns the date on, since a repeat needs one.
            .onChange(of: repeats) { _, new in
                if new != .never { hasDue = true }
            }
            // A lock keeps the form as it is, to open again after Face ID (Michael's decision, 23 Dec 2026).
            .keepsPlaceOnLock { place in
                let now = kept
                if started.map({ now.isWorthKeeping(started: $0) }) ?? true { place.form = .reminder(now) }
            }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 420)
        #endif
    }

    private func label(for list: DeviceSources.CalendarInfo) -> String {
        if let name = model.vault.personTags[list.id] { return "\(list.title) (\(name))" }
        return list.title
    }

    private func save() {
        do {
            _ = try model.saveReminder(draft, listID: listID.isEmpty ? nil : listID, id: existingID)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
