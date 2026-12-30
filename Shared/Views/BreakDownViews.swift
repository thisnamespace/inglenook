import InglenookCore
import SwiftUI

// Break this down, and what's on my mind (Extra support). Both work with no brain: you write the steps, and
// plain code takes a rush of words apart (`TaskSplitter`). With a brain chosen it can draft them instead,
// each waiting for a tap. What is typed is in memory only and goes with the sheet, which asks before it closes on
// something typed. A lock keeps none of it.

/// Reminders made from what was sorted here: each a title you left ticked, written the way To do's own form
/// writes one, on your tap.
private struct TaskPicks: View {
    @Environment(AppModel.self) private var model
    let tasks: [String]
    let title: String
    /// The list they go in. Nil for the one a new reminder starts in.
    var listID: String?
    var due: Date?
    let added: (Int) -> Void
    @State private var leftOut: Set<String> = []
    @State private var problem: String?

    var body: some View {
        let kept = tasks.filter { !leftOut.contains($0) }
        Section {
            ForEach(tasks, id: \.self) { task in
                Toggle(task, isOn: Binding(get: { !leftOut.contains(task) }, set: { keep in
                    if keep { leftOut.remove(task) } else { leftOut.insert(task) }
                }))
            }
            if let problem { NoticeRow(problem, kind: .problem) }
            if model.canWriteReminders {
                Button(kept.count == 1 ? "Add 1 reminder" : "Add \(kept.count) reminders", systemImage: "checkmark.circle") { add(kept) }
                    .disabled(kept.isEmpty)
                    .accessibilityIdentifier("task-picks-add")
            } else {
                NoticeRow("To add them, set Reminders to Read and write in Settings, Connections.", kind: .warning)
            }
        } header: {
            SectionHeader(title)
        } footer: {
            FooterText("Switch off any you don't want. Nothing is added until you tap.")
        }
        .lookRows()
    }

    private func add(_ kept: [String]) {
        var done = 0
        for task in kept {
            do {
                _ = try model.saveReminder(ReminderDraft(title: task, due: due), listID: listID ?? model.sources.reminderListID(
                    forPerson: nil, personTags: model.vault.personTags))
                // One that is in goes from the list, so a second try adds only the rest.
                leftOut.insert(task)
                done += 1
            } catch {
                problem = done == 0 ? error.localizedDescription : "Added \(done). Then: \(error.localizedDescription)"
                return
            }
        }
        added(done)
    }
}

/// "Break this down" on a to-do: your own steps, or a brain's to confirm.
struct BreakDownSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let reminder: FamilyReminder
    @State private var words: String
    @State private var ask = InlineAsk()

    init(reminder: FamilyReminder, words: String = "") {
        self.reminder = reminder
        _words = State(initialValue: words)
    }

    var body: some View {
        let steps = TaskSplitter.steps(words)
        NavigationStack {
            List {
                Section {
                    Text(reminder.title)
                        .font(.headline)
                        .hosts(ask, model: model)
                    InlineAskRows(ask: ask)
                } footer: {
                    if model.brainAvailable(for: .breakDown) { FooterText("Nothing is added until you confirm it.") }
                }
                .lookRows()
                Section {
                    TextField("The first small thing to do", text: $words, axis: .vertical)
                        .lineLimit(3...10)
                        .accessibilityLabel("Your own steps, one on each line")
                        .accessibilityIdentifier("break-down-steps")
                } header: {
                    SectionHeader("Your own steps")
                } footer: {
                    FooterText("One on each line. A step that takes 15 minutes or less is easier to start.")
                }
                .lookRows()
                if !steps.isEmpty {
                    TaskPicks(tasks: steps, title: "Add as reminders", listID: reminder.listID, due: day) { _ in dismiss() }
                }
            }
            .lookPage()
            .navigationTitle("Break this down")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .wayOut(askingAbout: words)
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 480)
        #endif
        .task {
            guard case .idle = ask.phase, model.brainAvailable(for: .breakDown), let prompt = DayShaping.breakDown(title: reminder.title) else { return }
            ask.start(prompt, for: .breakDown, model: model)
        }
    }

    /// The to-do's own day, or today for one that is late.
    private var day: Date? { reminder.due.map { max($0, Calendar.current.startOfDay(for: Date())) } }
}

/// "What's on my mind": say it all in any order, then sort it into reminders, by plain code or by a brain.
struct BrainDumpSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeTalk.self) private var talk
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var words: String
    @State private var tasks: [String]
    @State private var ask = InlineAsk()
    @FocusState private var typing: Bool

    init(words: String = "") {
        _words = State(initialValue: words)
        _tasks = State(initialValue: TaskSplitter.tasks(words))
    }

    private var isEmpty: Bool { words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    // The example doesn't fit in the field at the largest text.
                    TextField(typeSize.isAccessibilitySize ? "Type it all" : "Ring the plumber, new shoes for Percy, the car needs its MOT", text: $words, axis: .vertical)
                        .lineLimit(4...12)
                        .accessibilityLabel("Everything on your mind")
                        .accessibilityIdentifier("brain-dump-words")
                        .focused($typing)
                        .disabled(ask.isWorking)
                        .hosts(ask, model: model)
                    Button("Sort into tasks", systemImage: "list.bullet", action: sortHere)
                        .disabled(isEmpty || ask.isWorking)
                        .accessibilityIdentifier("brain-dump-sort")
                    if model.brainAvailable(for: .breakDown), !ask.isWorking {
                        Button("Ask \(model.brain(for: .breakDown).kind.noun) to sort it", systemImage: "sparkles", action: askToSort)
                            .disabled(isEmpty)
                    }
                    InlineAskRows(ask: ask)
                } footer: {
                    FooterText("In any order, as it comes. Sort into tasks happens on this device, and nothing typed here is kept.")
                }
                .lookRows()
                if !tasks.isEmpty {
                    TaskPicks(tasks: tasks, title: tasks.count == 1 ? "1 task" : "\(tasks.count) tasks") { _ in dismiss() }
                        // Sorted again: every one starts ticked.
                        .id(tasks)
                }
            }
            .lookPage()
            .navigationTitle("What's on my mind")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .wayOut(askingAbout: words)
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 480)
        #endif
    }

    private func sortHere() {
        typing = false
        // Nothing is sent, so nothing is held back: the card is there, over the tasks.
        if DistressCheck.spots(words) { talk.distressCard = DistressCardRequest() }
        ask.clear()
        tasks = TaskSplitter.tasks(words)
    }

    /// The same check every word meant for a brain has in the conversation.
    private func askToSort() {
        typing = false
        guard let prompt = DayShaping.brainDump(words) else { return }
        let send: () -> Void = {
            tasks = []
            ask.start(prompt, for: .breakDown, model: model)
        }
        if let card = DistressCardRequest.holding(words, send: send) { talk.distressCard = card } else { send() }
    }
}

/// The way in from To do. There while Extra support has it on.
struct BrainDumpSection: View {
    @Environment(AppModel.self) private var model
    @State private var isOpen = false

    var body: some View {
        if model.extraSupport.has(.breakDown), model.canWriteReminders {
            Section {
                Button("What's on my mind", systemImage: "text.bubble") { isOpen = true }
                    .accessibilityHint("Type everything on your mind and sort it into tasks")
                    .accessibilityIdentifier("brain-dump")
                    .sheet(isPresented: $isOpen) { BrainDumpSheet().talksInFront() }
            }
            .lookRows()
        }
    }
}

/// Either sheet with something in it, for a shot (`SettingsScreen`).
struct BreakDownShot: View {
    let dump: Bool
    @State private var isOpen = false

    var body: some View {
        List { Text("To do") }
            .lookPage()
            .task {
                // A sheet opened as the tabs appear is sometimes dropped.
                try? await Task.sleep(for: .seconds(0.7))
                isOpen = true
            }
            .sheet(isPresented: $isOpen) {
                Group {
                    if dump {
                        BrainDumpSheet(words: "ring the plumber, new shoes for Percy, and the car needs its MOT")
                    } else {
                        BreakDownSheet(reminder: FamilyReminder(id: "seed-shed", title: "Sort the shed", due: nil, listID: "seed-family", listTitle: "Home"),
                                       words: "Clear the bench\nFill two bags")
                    }
                }
                .talksInFront()
            }
    }
}
