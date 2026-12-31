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
    /// For a new reminder from Capture: when it is due, and whether at a time.
    var due: Date?
    var dueHasTime = false
}

/// Reminders and chores, read from the device's Reminders and sorted into sections by when they
/// are due, by whose they are or by list.
/// Everything here is the user's own action: no brain, nothing to confirm.
struct ToDoView: View {
    @Environment(AppModel.self) private var model
    /// Above 0 where Find or Command-F opened it, with the cursor in Search.
    var findRequest = 0
    /// Whose reminders are showing. Nil for All. This screen's own filter, not kept.
    @State private var person: String? = ToDoView.seeded("-InglenookToDoShow")
    @State private var seed: ReminderSeed?
    @State private var error: String?
    @State private var search = ToDoView.seeded("-InglenookToDoSearch") ?? ""
    @State private var findHandled = 0
    /// True while Search is open, with the cursor in it.
    @State private var searching = ToDoView.seeded("-InglenookToDoSearch") != nil
    /// The row at the foot of the list: a title typed there is added on Return.
    @State private var quickTitle = ""
    @FocusState private var quickFocused: Bool
    /// The reminders there were as one was added on the form, until the new one is read and scrolled to.
    @State private var beforeAdding: Set<String>?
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
        ScrollViewReader { proxy in
            page
                // From Today's summary line: everyone's reminders, at the first that is overdue.
                // The view may be new, so look at the first value too.
                .onChange(of: model.toDoShowsOverdue, initial: true) { _, asked in
                    guard asked else { return }
                    model.toDoShowsOverdue = false
                    person = nil
                    search = ""
                    guard let first = firstOverdue else { return }
                    // A moment later, once the list has its rows.
                    Task {
                        try? await Task.sleep(for: .milliseconds(300))
                        withAnimation { proxy.scrollTo(first, anchor: .top) }
                    }
                }
                // One added on the form may belong further down, so the list goes to it.
                .onChange(of: model.reminders.map(\.id)) { _, now in
                    guard let before = beforeAdding, let added = now.first(where: { !before.contains($0) }) else { return }
                    beforeAdding = nil
                    Task {
                        try? await Task.sleep(for: .milliseconds(300))
                        withAnimation(reduceMotion ? nil : .default) { proxy.scrollTo(added, anchor: .center) }
                    }
                }
        }
    }

    /// The first overdue reminder in the order To do lists them, for everyone.
    private var firstOverdue: String? {
        let board = model.toDoBoard()
        let overdue = Set(board.items(.overdue).map(\.id))
        let groups = ToDoBoardBuilder.groups(of: board, by: model.vault.app.toDoGrouping, people: model.vault.people)
        return groups.flatMap(\.items).first { overdue.contains($0.id) }?.id
    }

    @ViewBuilder private var page: some View {
        // "Me" is the list of whoever this device belongs to (Settings, People and invites, You are). It only
        // narrows this screen, and the choice is not kept.
        let choices = ToDoBoardBuilder.showChoices(people: model.vault.people, reminders: model.reminders,
                                                   owner: model.vault.profiles.ownerProfile?.name)
        // A filter that no longer applies, such as after the last of someone's reminders is done, falls back to All.
        let shown = person.flatMap { name in choices.contains { $0.person == name } ? name : nil }
        let board = model.toDoBoard(for: shown)
        // Grouped as the person last chose. The choice is in the vault; the reminders are read live (rule 6).
        let grouping = model.vault.app.toDoGrouping
        // A row ticked a moment ago stays where it is, struck through, until Reminders is written.
        let sections = matching(ToDoBoardBuilder.groups(of: board, by: grouping, people: model.vault.people))
        let empty = ToDoEmpty.of(hasAny: !board.sections.isEmpty, showsAny: !sections.isEmpty, search: search)
        // With everything on screen in one list, its name on every row says nothing. Nor does it
        // under a header that names the list, or a name under a header that names the person.
        let showsList = grouping != .list && Set(sections.flatMap(\.items).map(\.listTitle)).count > 1

        // By due date, rows say whose they are. Once any does, the rest say Everyone.
        let saysEveryone = grouping == .dueDate && sections.contains { $0.items.contains { $0.person != nil } }

        Group {
            // One column, kept to a reading width, or in a wide window the sections in two.
            ReadingList(split: .balanced) {
                if !model.remindersOn {
                    // Never asked: the choice, here. Off by choice: it says so (`SwitchOnInPlace.swift`).
                    Section {
                        SourceOffRows(id: .reminders)
                    }
                    .lookRows()
                } else {
                    TaskTimerSection(onError: { error = $0 })

                    // Search is in the navigation bar, out of sight until the list is pulled down, and
                    // Show is in the View menu, so the first reminder is at the top.

                    if model.systemRefusesReminders {
                        // Not read is not done: say so, and never "Nothing to do".
                        Section {
                            SystemRefusedRows(id: .reminders, chooseAgain: false)
                        }
                        .lookRows()
                    } else if empty == .nothingToDo {
                        Section {
                            EmptyState(
                                title: "Nothing to do",
                                systemImage: "checkmark.circle",
                                message: model.canWriteReminders
                                    ? "Add a reminder or a chore, here or with the plus button."
                                    : "Reminders you add in Apple's Reminders app show here.",
                                tip: model.canWriteReminders)
                            if model.canWriteReminders {
                                Button("Add a reminder") { seed = ReminderSeed(person: newPerson(shown)) }
                            }
                        }
                        .lookRows()
                    }

                    if case .noMatches(let words) = empty {
                        Section {
                            EmptyState(title: "No matches", systemImage: "magnifyingglass",
                                       message: "No reminder or chore matches \u{201C}\(words)\u{201D}.")
                        }
                        .lookRows()
                    }

                    ForEach(sections) { section in
                        Section {
                            ForEach(section.items) { reminder in
                                ReminderRow(
                                    reminder: reminder,
                                    showsList: showsList,
                                    showsPerson: grouping == .dueDate,
                                    saysEveryone: saysEveryone,
                                    showsRunningTimer: true,
                                    onEdit: { seed = ReminderSeed(existing: reminder) },
                                    onError: { error = $0 })
                            }
                        } header: {
                            SectionHeader(section.title)
                        }
                        .lookRows()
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
                            TipText("Press Return to add it, with no date.")
                        }
                        .lookRows()
                    }

                    // Chores from a sentence, for whoever is shown: below the list, so the first to-do stays
                    // at the top. Never on a child's own screen (`ChildChoresView`), which a child may be holding.
                    if model.canWriteReminders, !model.systemRefusesReminders, search.isEmpty {
                        AskToBuildSection(build: .chores(person: newPerson(shown)))
                    }

                    if !model.systemRefusesReminders, search.isEmpty { BrainDumpSection() }

                    if !model.canWriteReminders {
                        // Read only by choice says so. Otherwise the change is offered here.
                        Section {
                            AllowWritingRows(id: .reminders)
                        }
                        .lookRows()
                    }
                }

                // Below the to-dos, so the first of those stays at the top, and there with Reminders off as well.
                if search.isEmpty { ToDoMoreSection() }
            }
            .navigationTitle("To do")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .solidHeader()
            .modifier(ToDoSearch(isOn: model.remindersOn, text: $search, isPresented: $searching))
            .safeAreaInset(edge: .bottom) {
                // One bar at a time.
                if let award = model.lastStar, ResultDesk.shared.line == nil {
                    StarBanner(award: award)
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.default, value: model.lastStar?.id)
            .sensoryFeedback(trigger: model.lastStar?.id) { _, awarded in awarded == nil ? nil : .success }
            .saysWhatHappened()
            // What is ticked, added or deleted moves the rows calmly. A search changes them at once, as you type.
            .animation(reduceMotion ? nil : .default, value: board.sections.map { $0.items.map(\.id) })
            // Nothing ticked moves under a finger.
            .onScrollPhaseChange { _, phase in model.holdTicks(phase != .idle, for: "to-do-list") }
            .onDisappear { model.holdTicks(false, for: "to-do-list") }
            .scrollDismissesKeyboard(.immediately)
            .toolbar {
                if model.remindersOn {
                    viewMenu(grouping, choices: choices, shown: shown)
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
            .sheet(item: $seed, onDismiss: { if seed == nil { model.sheetTurns.closed(.asked) } }) { seed in
                ReminderEditorView(seed: seed, onSaved: {
                    if seed.existing == nil { beforeAdding = Set(model.reminders.map(\.id)) }
                })
                .talksInFront()
            }
            .refreshable { await model.refreshReminders() }
            // Find from the menu, or Command-F, opens Search with the cursor in it. The view may be
            // new, so look at the first value too, and act on each request once.
            .onChange(of: findRequest, initial: true) { _, request in
                guard request != findHandled else { return }
                findHandled = request
                searching = true
            }
            // From Siri's "Add a chore". The form opens filled in; nothing is saved until you tap Add.
            .onChange(of: choreNow, initial: true) { _, asked in
                // Looked at again: a form put back after a lock may have opened in the same moment.
                guard asked != nil, let chore = choreNow else { return }
                IntentInbox.shared.pendingChore = nil
                if model.canWriteReminders {
                    model.sheetTurns.take(.asked)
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
    /// The chore Siri handed over, once no form put back after a lock is in front of it.
    private var choreNow: String? { model.sheetTurns.mayOpen(.asked) ? IntentInbox.shared.pendingChore : nil }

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

    /// One menu for what is on screen: whose reminders (Show), and the sections they are sorted
    /// into (Group by). Show is this screen's own filter and is not kept. The grouping is one of the
    /// app's own settings, so it is kept in the vault and nowhere else (rule 10).
    ///
    /// The button says View in words, since the symbol alone says nothing. With a filter on it
    /// says whose reminders are showing instead, now that Show has no row of its own.
    private func viewMenu(_ grouping: ToDoGrouping, choices: [ToDoShowChoice], shown: String?) -> some View {
        let showing = choices.first { $0.person == shown }?.label ?? ToDoBoardBuilder.all
        return Menu {
            if !choices.isEmpty {
                Picker("Show", selection: Binding(get: { shown }, set: { person = $0 })) {
                    ForEach(choices) { Text($0.label).tag($0.person) }
                }
                .pickerStyle(.inline)
            }
            Picker("Group by", selection: Binding(
                get: { grouping },
                set: { choice in model.update { $0.app.toDoGrouping = choice } })) {
                ForEach(ToDoGrouping.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.inline)
        } label: {
            // Words only: a toolbar draws a label as its symbol alone, whatever style it is given.
            Text(shown == nil ? "View" : showing)
        }
        .accessibilityLabel("View")
        .accessibilityValue(choices.isEmpty ? "Grouped by \(grouping.label)" : "Showing \(showing), grouped by \(grouping.label)")
    }

    /// What Show and Search start with, for a screenshot, which can't tap the menu or type:
    /// "-InglenookToDoShow Ella" and "-InglenookToDoSearch bins", in test mode only.
    fileprivate static func seeded(_ name: String) -> String? {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-InglenookUITestMode"), let flag = arguments.firstIndex(of: name), flag + 1 < arguments.count {
            return arguments[flag + 1]
        }
        #endif
        return nil
    }
}

/// What goes with to-dos and has a page of its own: questions asked at a time, chore stars, and the family's aims.
private struct ToDoMoreSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section {
            NavigationLink { CheckInsSettingsView() } label: { ValueRow("Check-ins", value: model.checkIns.isEmpty ? "None" : "\(model.checkIns.count)") }
                .accessibilityIdentifier("todo-check-ins")
            NavigationLink { StarsSettingsView() } label: { ValueRow(SettingsPlace.stars.title, value: model.vault.stars.on ? "On" : "Off") }
                .accessibilityIdentifier("todo-stars")
            NavigationLink { AimsView() } label: { ValueRow("Family aims", value: "\(model.vault.aims.aims.count)") }
                .accessibilityIdentifier("todo-aims")
        }
        .lookRows()
    }
}

/// The system's search field for To do. On iPhone and iPad it is under the title and out of sight
/// until the list is pulled down, so it takes no room from the reminders. On the Mac it is in the
/// toolbar. It is left off while Reminders is off, when there is nothing to search.
private struct ToDoSearch: ViewModifier {
    let isOn: Bool
    @Binding var text: String
    @Binding var isPresented: Bool

    func body(content: Content) -> some View {
        if isOn {
            content
                .searchable(text: $text, isPresented: $isPresented, placement: placement, prompt: "Search")
                // The View menu and the plus button stay while searching.
                .searchPresentationToolbarBehavior(.avoidHidingContent)
        } else {
            content
        }
    }

    private var placement: SearchFieldPlacement {
        #if os(iOS)
        .navigationBarDrawer(displayMode: .automatic)
        #else
        .automatic
        #endif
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
    /// True where other rows name a person: a reminder in a list that is no one's then says
    /// Everyone, as on Today and the Board, in place of its list's name.
    var saysEveryone = false
    /// True on To do, where a row with the timer running on it says so with a button.
    var showsRunningTimer = false
    /// Set where tapping the title should open the form.
    var onEdit: (() -> Void)?
    let onError: (String) -> Void
    @State private var choosingTimer = false
    @State private var confirmingDelete = false
    @State private var breakingDown = false

    private var detail: String {
        var parts: [String] = []
        if let due = ToDoBoardBuilder.dueLabel(for: reminder, now: Date(), calendar: .current, time: CheckInText.time) { parts.append(due) }
        if let person = reminder.person {
            if showsPerson { parts.append(person) }
        } else if saysEveryone {
            parts.append(ToDoBoardBuilder.everyone)
        } else if showsList, !reminder.listTitle.isEmpty {
            parts.append(reminder.listTitle)
        }
        if reminder.repeats != .never { parts.append(reminder.repeats.label) }
        return parts.joined(separator: " · ")
    }

    /// Done in Reminders, or ticked a moment ago and waiting for its Undo time.
    private var isTicked: Bool { reminder.isDone || model.ticks.isTicked(reminder.id) }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Button(action: toggleDone) {
                Image(systemName: isTicked ? "checkmark.circle.fill" : "circle")
                    .imageScale(.large)
                    .symbolEffect(.bounce, value: isTicked)
            }
            // The tick is felt as it is made, chore or not: the row shows it at once.
            .sensoryFeedback(trigger: isTicked) { _, done in done ? .success : nil }
            .buttonStyle(.borderless)
            .disabled(!model.canWriteReminders)
            .accessibilityLabel(isTicked ? "Mark \(reminder.title) as not done" : "Mark \(reminder.title) as done")

            // One that is done opens as well: Delete is on its form.
            if let onEdit, model.canWriteReminders {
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
                Button(isTicked ? "Not done" : "Done", systemImage: isTicked ? "circle" : "checkmark.circle",
                       action: toggleDone)
                    .tint(.accentColor)
            }
            if !isTicked {
                Button("Timer", systemImage: "timer") { choosingTimer = true }
            }
        }
        // No full swipe: deleting a chore removes every repeat of it.
        .swipeActions(allowsFullSwipe: false) {
            if model.canWriteReminders {
                // Not a destructive role: that takes the row off the list before the second tap.
                Button("Delete") { confirmingDelete = true }
                    .tint(.red)
            }
        }
        // The same actions as the swipes, for a long press or a right click.
        .contextMenu {
            if !isTicked {
                Button("Start a timer", systemImage: "timer") { choosingTimer = true }
            }
            if model.canWriteReminders {
                Button(isTicked ? "Mark as not done" : "Mark as done",
                       systemImage: isTicked ? "circle" : "checkmark.circle", action: toggleDone)
                if let onEdit {
                    Button("Edit", systemImage: "pencil", action: onEdit)
                }
                Button("Delete", systemImage: "trash", role: .destructive) { confirmingDelete = true }
            }
            // Part of Extra support: your own steps, or a brain's drafts, in a sheet over this screen. Each
            // waits for a tap.
            if model.canWriteReminders, model.extraSupport.has(.breakDown), !isTicked,
               DayShaping.breakDown(title: reminder.title) != nil {
                Button("Break this down", systemImage: "list.bullet.indent") { breakingDown = true }
            }
        }
        .sheet(isPresented: $breakingDown) {
            BreakDownSheet(reminder: reminder)
                .environment(model)
                .talksInFront()
        }
        .asksToDelete(reminder, isAsking: $confirmingDelete, delete: delete)
        // The row stays while it asks something: moving would take the question with it.
        .holdsTicks(confirmingDelete || choosingTimer || breakingDown, for: reminder.id)
        // A timer is the person's own tap and changes nothing in Reminders.
        .confirmationDialog("Timer on \(reminder.title)", isPresented: $choosingTimer, titleVisibility: .visible) {
            ForEach(TaskTimer.presets, id: \.self) { minutes in
                Button("\(minutes) minutes") { Task { await model.startTimer(on: reminder, minutes: minutes) } }
            }
            if timerIsOnThis {
                Button("Stop the timer") { Task { await model.stopTimer() } }
            }
        } message: {
            Text(model.taskTimer == nil ? "It shows on Home and on the Lock Screen while it runs."
                                        : "This takes the place of the timer already running.")
        }
    }

    private var timerIsOnThis: Bool { model.taskTimer?.reminderID == reminder.id }

    private func toggleDone() {
        if model.ticks.isTicked(reminder.id) { return model.undoTick(reminder.id) }
        // Ticking off waits a moment, with Undo; ticking one back on is written at once.
        guard reminder.isDone else { return model.tick(reminder) }
        do { try model.setReminder(reminder, done: false) } catch { onError(error.localizedDescription) }
    }

    private func delete() {
        do { try model.deleteReminder(reminder) } catch { onError(error.localizedDescription) }
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(reminder.title)
                .strikethrough(isTicked)
            if !detail.isEmpty {
                Text(detail).font(.footnote).foregroundStyle(Brand.inkMuted)
            }
            if let made = model.vault.madeByAI.made(calendarItem: reminder.id) { AIMark(item: made) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct HoldsTicks: ViewModifier {
    @Environment(AppModel.self) private var model
    let isHeld: Bool
    let id: String

    func body(content: Content) -> some View {
        content
            .onChange(of: isHeld) { _, held in model.holdTicks(held, for: id) }
            .onDisappear { model.holdTicks(false, for: id) }
    }
}

extension View {
    /// On a row that is asking something: what is ticked is written, and moves, only once it has been answered.
    func holdsTicks(_ isHeld: Bool, for id: String) -> some View { modifier(HoldsTicks(isHeld: isHeld, id: id)) }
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
    /// Who takes turns at it, for a chore shared out by the week. Off unless someone chooses it.
    @State private var turns: ChoreTurns?
    @State private var turnsAtFirst: ChoreTurns?
    /// A person chosen under Who who has no list of their own here, so the list stayed as it was.
    /// Only on screen: otherwise Who is read from whose the list is, and nothing is kept.
    @State private var unmatchedWho: FormWho?
    @State private var error: String?
    /// The form as it opened, so a lock keeps a change to a reminder only once there is one. Nil for
    /// a form put back after a lock, which was worth keeping then and still is.
    private let started: KeptReminder?
    /// The form once it has picked a list as it opens, so only the person's own changes make
    /// Cancel ask first.
    @State private var baseline: KeptReminder?
    /// Told once the reminder is saved, as Capture takes its draft off the list.
    private var onSaved: (() -> Void)?
    /// The reminder being changed, to delete from here. Nil for a new one, and for a form put back after a lock.
    private let existing: FamilyReminder?
    @State private var confirmingDelete = false
    @FocusState private var titleFocused: Bool

    /// Something typed or picked would be lost by Cancel or a swipe down. A form put back after a
    /// lock always has: it was kept because it held changes.
    private var hasChanges: Bool {
        guard started != nil else { return true }
        return baseline.map { kept != $0 } ?? false
    }

    init(seed: ReminderSeed, onSaved: (() -> Void)? = nil) {
        let opened = KeptReminder(
            existingID: seed.existing?.id, person: seed.person, title: seed.existing?.title ?? seed.title ?? "",
            hasDue: seed.existing.map { $0.due != nil } ?? (seed.due != nil),
            hasTime: seed.existing?.dueHasTime ?? seed.dueHasTime,
            due: seed.existing?.due ?? seed.due ?? QuickEntry.nextHour(after: Date(), calendar: .current),
            repeats: seed.existing?.repeats ?? seed.repeats ?? .never, listID: seed.existing?.listID ?? "")
        self.init(kept: opened, started: opened, existing: seed.existing, onSaved: onSaved)
    }

    /// The form as it was left when Inglenook locked.
    init(kept: KeptReminder, onSaved: (() -> Void)? = nil) {
        self.init(kept: kept, started: nil, onSaved: onSaved)
    }

    private init(kept: KeptReminder, started: KeptReminder?, existing: FamilyReminder? = nil, onSaved: (() -> Void)? = nil) {
        self.onSaved = onSaved
        self.existing = existing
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
        _turns = State(initialValue: kept.turns)
    }

    private var draft: ReminderDraft {
        ReminderDraft(title: title, due: hasDue ? due : nil, dueHasTime: hasDue && hasTime, repeats: repeats)
    }

    /// The reminder as it was when the form opened, so Save writes only what was changed. Nil for a
    /// new one, and for a form put back after a lock.
    private var original: ReminderDraft? {
        guard existingID != nil, let started else { return nil }
        return ReminderDraft(title: started.title, due: started.hasDue ? started.due : nil,
                             dueHasTime: started.hasDue && started.hasTime, repeats: started.repeats)
    }

    /// The form as it stands, for keeping across a lock.
    private var kept: KeptReminder {
        KeptReminder(existingID: existingID, person: person, title: title, hasDue: hasDue, hasTime: hasTime, due: due,
                     repeats: repeats, listID: listID,
                     turns: turns == turnsAtFirst ? nil : turns ?? ChoreTurns(people: [], now: Date(), calendar: .current))
    }

    /// The usual choices, plus "Repeats" when this reminder already has a rule Inglenook doesn't offer.
    private var repeatChoices: [ReminderRepeat] {
        ReminderRepeat.choices + (offersOtherRepeat ? [.other] : [])
    }

    var body: some View {
        let lists = model.reminderFormLists
        NavigationStack {
            Form {
                if !model.canWriteReminders {
                    Section {
                        AllowWritingRows(id: .reminders, always: true)
                    }
                    .lookRows()
                }

                Section {
                    TextField("Title", text: $title)
                        .focused($titleFocused)
                    Toggle("Due date", isOn: $hasDue)
                    if hasDue {
                        Toggle("At a time", isOn: $hasTime)
                        DatePicker("Due", selection: $due, displayedComponents: hasTime ? [.date, .hourAndMinute] : [.date])
                    }
                }
                .lookRows()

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
                .lookRows()

                if repeats != .never { TakeTurnsSection(turns: $turns) }

                if !lists.isEmpty {
                    Section {
                        WhoPicker(matcher: model.whoMatcher(for: lists), calendarID: $listID, unmatched: $unmatchedWho,
                                  preferred: model.sources.reminderListID(forPerson: nil, personTags: [:]))
                        Picker("List", selection: Binding(
                            get: { listID },
                            set: { listID = $0; unmatchedWho = nil })) {
                            ForEach(lists) { list in
                                Text(label(for: list)).tag(list.id)
                            }
                        }
                    } footer: {
                        VStack(alignment: .leading, spacing: 8) {
                            if let unmatchedWho, let current = lists.first(where: { $0.id == listID }) {
                                FooterText(FormWhoMatcher.note(for: unmatchedWho, reminder: true, stayingIn: current.title))
                            }
                            FooterText("A list you share in Apple's Reminders app reaches the family through iCloud.")
                        }
                    }
                    .lookRows()
                }

                if existing != nil, model.canWriteReminders {
                    Section { DangerButton("Delete reminder") { confirmingDelete = true } }
                        .lookRows()
                }

                if let error {
                    Section { Label(error, systemImage: "exclamationmark.octagon") }
                    .lookRows()
                }
            }
            .asksToDelete(existing, isAsking: $confirmingDelete, delete: delete)
            .navigationTitle(existingID == nil ? "New reminder" : "Reminder")
            .wayOut(.cancel(hasChanges: hasChanges))
            .saveButton(existingID == nil ? "Add" : "Save", missing: WhatIsMissing.reminder(draft, mayAdd: model.canWriteReminders)) { save() }
            .onAppear {
                // A new one starts in its title, as a new event does.
                if existingID == nil && title.isEmpty { titleFocused = true }
                // Once, as it first opens, after the list below is picked: coming back from a
                // picker shows it again.
                defer { if baseline == nil { baseline = kept } }
                if baseline == nil {
                    turnsAtFirst = existingID.flatMap { model.choreTurns($0) }
                    if turns == nil { turns = turnsAtFirst }
                }
                if listID.isEmpty {
                    listID = model.sources.reminderListID(forPerson: person, personTags: model.vault.personTags) ?? ""
                }
                // A reminder being changed stays in its own list.
                guard existingID == nil, !lists.isEmpty else { return }
                let matcher = model.whoMatcher(for: lists)
                let wanted = matcher.who(named: person)
                // The row shows a list the form can save to, never an empty value.
                if !lists.contains(where: { $0.id == listID }) {
                    listID = matcher.calendar(for: wanted, current: listID) ?? lists[0].id
                }
                // Opened for someone with no list of their own: Who still says whose it is.
                if person != nil, matcher.who(forCalendar: listID) != wanted { unmatchedWho = wanted }
            }
            // Picking a repeat turns the date on, since a repeat needs one.
            .onChange(of: repeats) { _, new in
                if new != .never { hasDue = true }
            }
            // A lock keeps the form as it is, to open again after Face ID (Michael's decision, 23 Dec 2026).
            .keepsPlaceOnLock { place in
                let now = kept
                if hasChanges || started.map({ now.isWorthKeeping(started: $0) }) ?? true { place.form = .reminder(now) }
            }
            .lookPage()
        }
        // Page-sized on an iPad, as an event's form is.
        .presentationSizing(.page)
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 420)
        #endif
    }

    private func label(for list: DeviceSources.CalendarInfo) -> String {
        ToDoBoardBuilder.listLabel(title: list.title, person: model.vault.personTags[list.id])
    }

    private func save() {
        do {
            try model.saveReminder(draft, from: original, listID: listID.isEmpty ? nil : listID, id: existingID, turns: turns)
            // First, so that a screen with words of its own for it has the last word.
            ResultDesk.shared.say((existingID == nil ? "Added " : "Saved ") + draft.cleanTitle)
            onSaved?()
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func delete() {
        guard let existing else { return }
        do {
            try model.deleteReminder(existing)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
