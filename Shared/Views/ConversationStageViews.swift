import InglenookCore
import SwiftUI

// The stage beside the conversation (docs/plans/conversation-first.md). What it shows is picked by
// `StagePicker` in InglenookCore and drawn here from what is on the device, with the same rows and
// screens as Today, To do, Meals and the rest. A brain never draws it or puts words on it. Confirm
// on the stage is `PendingRow`, the same path as everywhere else, through `ActionValidator` (rule 4).

/// The stage: what is being talked about, with a Show menu to choose something yourself. A choice
/// made here wins over the next answer (`StageFollower`).
struct StagePane: View {
    @Environment(AppModel.self) private var model
    @Binding var follower: StageFollower
    /// A bar under the header, such as the switch at the largest text sizes.
    var below: AnyView? = nil
    /// Today's own screen, whole, from the Show menu: the stage is in its place on the tab.
    @State private var showingToday = false

    var body: some View {
        NavigationStack {
            StageContent(view: follower.showing, show: { follower.tapped($0) })
                .navigationTitle(StageTitle.words(follower.showing, model: model))
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItemGroup(placement: .primaryAction) {
                        if follower.showing != .today {
                            Button {
                                follower.tapped(.today)
                            } label: {
                                Label("Back to today", systemImage: "house")
                            }
                        }
                        showMenu
                    }
                }
                .safeAreaInset(edge: .top, spacing: 0) { below }
                .solidHeader()
                .settingsWithinReach()
        }
        .sheet(isPresented: $showingToday) {
            TodayInFull()
        }
    }

    /// Everything the stage can show, from the fixed list, chosen by you.
    private var showMenu: some View {
        Menu {
            Button("Today", systemImage: "sun.max") { follower.tapped(.today) }
            Button("Tomorrow", systemImage: "calendar") { tomorrow.map { follower.tapped(.day($0)) } }
            Button("This week", systemImage: "calendar.day.timeline.left") { follower.tapped(.week) }
            Button("To do", systemImage: "checklist") { follower.tapped(.toDos) }
            Button("Meals", systemImage: "fork.knife") { follower.tapped(.meals) }
            Button("Shopping list", systemImage: "cart") { follower.tapped(.shoppingList) }
            Button("Bills and renewals", systemImage: "doc.text") { follower.tapped(.bills) }
            let people = model.vault.profiles.people
            if !people.isEmpty {
                Menu("People") {
                    ForEach(people) { person in
                        Button(person.name) { follower.tapped(.person(person.id)) }
                    }
                }
            }
            Divider()
            Button("Open Today in full", systemImage: "rectangle.portrait") { showingToday = true }
        } label: {
            Label("Show", systemImage: "rectangle.on.rectangle")
        }
    }

    private var tomorrow: String? {
        Calendar.current.date(byAdding: .day, value: 1, to: Date()).map { MealDay.stamp($0, calendar: .current) }
    }
}

/// Today's own screen over the stage, from the Show menu. Today has its own navigation bar, so on
/// the Mac, where a sheet can't be swiped away, Done sits in a bar above it.
private struct TodayInFull: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        TodayView()
            #if os(macOS)
            .safeAreaInset(edge: .top, spacing: 0) {
                HStack {
                    Spacer()
                    Button("Done") { dismiss() }
                        .keyboardShortcut(.defaultAction)
                }
                .padding(10)
                .background(Brand.page)
            }
            .frame(minWidth: 520, minHeight: 600)
            #else
            .presentationDragIndicator(.visible)
            #endif
    }
}

/// The stage's title: fixed words, or the family's own name for a person or collection.
@MainActor
enum StageTitle {
    static func words(_ view: StageView, model: AppModel) -> String {
        switch view {
        case .today: return "Today"
        case .day(let stamp):
            guard let date = MealDay.date(stamp, calendar: .current) else { return "A day" }
            switch WeekStrip.relative(date, now: Date(), calendar: .current) {
            case .today: return "Today"
            case .tomorrow: return "Tomorrow"
            case .yesterday: return "Yesterday"
            default: return date.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))
            }
        case .week: return "This week"
        case .toDos: return "To do"
        case .meals: return "Meals"
        case .shoppingList: return "Shopping list"
        case .bills: return "Bills and renewals"
        case .person(let id): return model.vault.profiles.profile(id)?.name ?? "Person"
        case .collection(let id):
            return model.vault.collections.collections.first { $0.id == id }?.name ?? "Collection"
        case .mentioned: return "In the answer"
        }
    }
}

/// One view of the stage, drawn from the device's own data.
struct StageContent: View {
    @Environment(AppModel.self) private var model
    let view: StageView
    /// A tap on the stage that shows something else.
    let show: (StageView) -> Void

    var body: some View {
        switch view {
        case .today:
            StageTodayList(show: show)
        case .day(let stamp):
            if let date = MealDay.date(stamp, calendar: .current) {
                StageDayList(day: date)
                    .id(stamp)
            } else {
                StageNothing()
            }
        case .week:
            StageWaitingAbove {
                GeometryReader { proxy in
                    ScrollView {
                        WeekBoardView(width: max(proxy.size.width - 32, 0), now: Date())
                            .padding()
                    }
                }
            }
        case .toDos:
            StageToDoList()
        case .meals:
            StageWaitingAbove { MealWeekView() }
        case .shoppingList:
            StageWaitingAbove { GroceryListView() }
        case .bills:
            StageWaitingAbove { BillsView() }
        case .person(let id):
            if let profile = model.vault.profiles.profile(id) {
                StagePersonList(profile: profile)
                    .id(id)
            } else {
                StageNothing()
            }
        case .collection(let id):
            StageWaitingAbove { CollectionView(collectionID: id) }
                .id(id)
        case .mentioned(let items):
            StageMentionedList(items: items)
        }
    }
}

/// Something that is no longer there, such as a person deleted since. Nothing is made up in its place.
struct StageNothing: View {
    var body: some View {
        List {
            Section {
                EmptyState(title: "Nothing to show", systemImage: "rectangle.dashed",
                           message: "Choose something from Show, or ask about it.")
            }
            .lookRows()
        }
        .lookPage()
    }
}

extension EnvironmentValues {
    /// True on the home screen's stage, beside the conversation or one tap from it, where each change
    /// waits with its Confirm.
    @Entry var conversationIsBeside = false
}

/// A change waiting for a tap, on the stage. Beside the conversation it is only marked, since Confirm and
/// Skip are there, and asking twice reads as two changes (Michael, 27 Dec 2026; answer 104). With no
/// conversation to hold it (Quick add, with no brain), it is the card itself.
struct StagePendingRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.conversationIsBeside) private var beside
    let item: AppModel.PendingAction
    let onResult: (String, Bool) -> Void
    var showsWaitingLabel = false

    /// The conversation lists every change that waits, under its answer or at its foot, once it is a
    /// conversation at all.
    static func isOnlyMarked(beside: Bool, model: AppModel) -> Bool {
        beside && (model.brainAvailable || !model.exchanges.isEmpty)
    }

    var body: some View {
        if Self.isOnlyMarked(beside: beside, model: model) {
            VStack(alignment: .leading, spacing: 4) {
                if showsWaitingLabel { WaitingForYouLabel().font(.subheadline.weight(.semibold)) }
                Text(item.summary)
                Text("Confirm or skip it in the conversation").font(.footnote).foregroundStyle(Brand.inkMuted)
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
        } else {
            PendingRow(item: item, onResult: onResult, showsWaitingLabel: showsWaitingLabel)
        }
    }
}

/// The changes waiting for a tap that have no row of their own on show, above the rows. The same
/// card, with the same Confirm and Skip, as under the answer.
struct StageWaitingSection: View {
    let items: [AppModel.PendingAction]
    @State private var feedback: ConfirmFeedback?
    @State private var outcome: String?

    var body: some View {
        if !items.isEmpty || outcome != nil {
            Section {
                if let outcome { Label(outcome, systemImage: "checkmark.circle") }
                ForEach(items) { item in
                    StagePendingRow(item: item, onResult: { message, refused in
                        feedback = ConfirmFeedback(refused: refused)
                        outcome = message
                    })
                }
            } header: {
                WaitingForYouLabel().foregroundStyle(Brand.inkMuted)
            }
            .lookRows()
            .sensoryFeedback(trigger: feedback) { _, feedback in feedback.map { $0.refused ? .warning : .success } }
        }
    }
}

/// A screen of its own, such as the week of meals, with any change waiting for a tap above it, so
/// Confirm is on the stage next to what it changes.
struct StageWaitingAbove<Content: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.conversationIsBeside) private var beside
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            if !model.pending.isEmpty {
                List { StageWaitingSection(items: model.pending) }
                    .lookPage()
                    // Room for a card or two; more scroll inside it, so the screen below stays in view.
                    .frame(maxHeight: typeSize.isAccessibilitySize ? 320 : StagePendingRow.isOnlyMarked(beside: beside, model: model) ? 150 : 240)
                Divider()
            }
            content
        }
    }
}

/// The changes under each row, and the rest, for a list the stage draws itself.
@MainActor
private struct StageWaiting {
    let byID: [UUID: AppModel.PendingAction]
    let placed: StagePlacement.Placed

    init(pending: [AppModel.PendingAction], rows: Set<StagePlacement.Anchor>) {
        byID = Dictionary(pending.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        placed = StagePlacement.place(pending.map { (id: $0.id, action: $0.action) }, rows: rows)
    }

    var onTop: [AppModel.PendingAction] { placed.onTop.compactMap { byID[$0] } }

    func under(_ anchor: StagePlacement.Anchor) -> [AppModel.PendingAction] {
        (placed.underRow[anchor] ?? []).compactMap { byID[$0] }
    }
}

/// The card under a row whose change waits for a tap: the same Confirm and Skip as under the answer.
private struct StageRowWaiting: View {
    let items: [AppModel.PendingAction]
    @State private var feedback: ConfirmFeedback?
    @State private var outcome: String?

    var body: some View {
        if let outcome { Label(outcome, systemImage: "checkmark.circle") }
        ForEach(items) { item in
            StagePendingRow(item: item, onResult: { message, refused in
                feedback = ConfirmFeedback(refused: refused)
                outcome = message
            }, showsWaitingLabel: true)
        }
        .sensoryFeedback(trigger: feedback) { _, feedback in feedback.map { $0.refused ? .warning : .success } }
    }
}

/// One event on the stage, as on Today: a tap opens it to read.
private struct StageEventLine: View {
    let event: FamilyEvent
    let day: Date
    let now: Date
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            DayEventLine(event: event, now: now, showsEnd: true, showsPlace: true,
                         countdown: DayTimeline.countdown(event, now: now, calendar: .current), day: day)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens it")
    }
}

/// An event opened from the stage, and its form after Edit, as on Today.
private struct OpensEvents: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var viewing: FamilyEvent?
    @State private var editAfterViewing: FamilyEvent?
    @State private var editor: EditorSeed?

    func body(content: Content) -> some View {
        content
            .sheet(item: $viewing, onDismiss: {
                if let event = editAfterViewing {
                    editAfterViewing = nil
                    editor = EditorSeed(editing: event)
                }
            }) { event in
                EventDetailView(event: event, onEdit: model.canChange(event) ? { editAfterViewing = event } : nil)
            }
            .sheet(item: $editor) { seed in
                EventEditorView(seed: seed)
            }
    }
}

private extension View {
    func opensEvents(_ viewing: Binding<FamilyEvent?>) -> some View {
        modifier(OpensEvents(viewing: viewing))
    }
}

/// Before anything is said: today, what's due, tonight's meal and anything waiting for a tap.
/// With no brain this and Quick add beside it are the home screen (rule 12).
private struct StageTodayList: View {
    @Environment(AppModel.self) private var model
    let show: (StageView) -> Void
    @State private var viewing: FamilyEvent?
    @State private var problem: String?

    private var calendarOn: Bool { model.vault.policy.allows(.read, on: .calendar) }

    var body: some View {
        let now = Date()
        let today = Calendar.current.startOfDay(for: now)
        let events = calendarOn ? WeekStrip.events(model.events, on: today, calendar: .current) : []
        let _ = model.tickMoments
        let toDo = model.ticks.listed(model.toDoBoard().items(.overdue) + model.toDoBoard().items(.today), now: now)
        let waiting = StageWaiting(pending: model.pending, rows: Set(toDo.map { .reminder($0.id) }))
        List {
            summary(now: now)
            StageWaitingSection(items: waiting.onTop)
            Section {
                if !calendarOn {
                    SourceOffRows(id: .calendar, brief: true)
                } else if model.systemRefusesCalendars {
                    SystemRefusedRows(id: .calendar, chooseAgain: false)
                } else if events.isEmpty {
                    Text("Nothing on today").foregroundStyle(Brand.inkMuted)
                }
                ForEach(events) { event in
                    StageEventLine(event: event, day: today, now: now) { viewing = event }
                }
            } header: {
                SectionHeader("On today")
            }
            .lookRows()
            if !toDo.isEmpty {
                Section {
                    ForEach(toDo.prefix(5)) { reminder in
                        ReminderRow(reminder: reminder, onError: { problem = $0 })
                        StageRowWaiting(items: waiting.under(.reminder(reminder.id)))
                    }
                    if toDo.count > 5 {
                        Button("\(toDo.count - 5) more to do") { show(.toDos) }
                    }
                } header: {
                    SectionHeader("To do")
                }
                .lookRows()
            }
            MealsTodaySection()
            BillsTodaySection()
        }
        .lookPage()
        .opensEvents($viewing)
        .stageProblem($problem)
    }

    /// Today's line, as at the top of Today, each part showing what it names on the stage.
    @ViewBuilder private func summary(now: Date) -> some View {
        let parts = TodaySummary.parts(day: now, now: now,
                                       events: calendarOn ? model.events : [], clashes: calendarOn ? model.clashes : [],
                                       reminders: model.reminders,
                                       needs: calendarOn ? EventNeeds.needs(on: now, events: model.events, facts: model.vault.memory,
                                                                            people: model.vault.people, calendar: .current) : [],
                                       dinner: model.meals.plan.meal(on: MealDay.stamp(now, calendar: .current), at: .dinner)?
                                           .dishes.first?.title,
                                       bills: model.billsComingUp, calendar: .current,
                                       time: { $0.formatted(date: .omitted, time: .shortened) })
        if !parts.isEmpty {
            Section {
            } header: {
                TodaySummaryLine(parts: parts) { target in
                    switch target {
                    case .events, .due: show(.day(MealDay.stamp(now, calendar: .current)))
                    case .event(let id): viewing = model.events.first { $0.id == id }
                    case .overdue: show(.toDos)
                    case .meals: show(.meals)
                    case .bills: show(.bills)
                    }
                }
                .textCase(nil)
            }
            .lookRows()
        }
    }
}

/// One day: its events, what is due, and its meals. A change to one of its events waits under it.
private struct StageDayList: View {
    @Environment(AppModel.self) private var model
    let day: Date
    /// The events of a day outside the week Inglenook holds, read live as it comes on show and
    /// dropped as it goes (rule 6), as Today reads a week paged to.
    @State private var otherWeek: [FamilyEvent] = []
    @State private var viewing: FamilyEvent?
    @State private var problem: String?

    private var calendarOn: Bool { model.vault.policy.allows(.read, on: .calendar) }
    private var inHeldWeek: Bool { WeekStrip.page(of: day, now: Date(), calendar: .current) == 0 }

    var body: some View {
        let now = Date()
        let events = calendarOn ? WeekStrip.events(inHeldWeek ? model.events : otherWeek, on: day, calendar: .current) : []
        let _ = model.tickMoments
        let due = model.ticks.listed(WeekStrip.reminders(model.reminders, on: day, calendar: .current), now: now)
        let rows = Set(events.map { StagePlacement.Anchor.event($0.id) } + due.map { .reminder($0.id) })
        let waiting = StageWaiting(pending: model.pending, rows: rows)
        List {
            StageWaitingSection(items: waiting.onTop)
            Section {
                if !calendarOn {
                    SourceOffRows(id: .calendar, brief: true)
                } else if model.systemRefusesCalendars {
                    SystemRefusedRows(id: .calendar, chooseAgain: false)
                } else if events.isEmpty {
                    Text("Nothing on").foregroundStyle(Brand.inkMuted)
                }
                let nowAt = DayTimeline.nowIndex(events, day: day, now: now, calendar: .current)
                ForEach(Array(events.enumerated()), id: \.element.id) { index, event in
                    if index == nowAt { NowLine(now: now) }
                    StageEventLine(event: event, day: day, now: now) { viewing = event }
                    StageRowWaiting(items: waiting.under(.event(event.id)))
                }
                if let nowAt, nowAt == events.count, !events.isEmpty { NowLine(now: now) }
            }
            .lookRows()
            if !due.isEmpty {
                Section {
                    ForEach(due) { reminder in
                        ReminderRow(reminder: reminder, onError: { problem = $0 })
                        StageRowWaiting(items: waiting.under(.reminder(reminder.id)))
                    }
                } header: {
                    SectionHeader("To do")
                }
                .lookRows()
            }
            MealsTodaySection(day: day)
        }
        .lookPage()
        .opensEvents($viewing)
        .stageProblem($problem)
        .onAppear(perform: load)
        .onChange(of: model.calendarReads) { load() }
    }

    private func load() {
        guard calendarOn, !inHeldWeek else {
            otherWeek = []
            return
        }
        let start = Calendar.current.startOfDay(for: day)
        guard let end = Calendar.current.date(byAdding: .day, value: 1, to: start) else { return }
        otherWeek = model.events(from: start, to: end)
    }
}

/// To do, as on its tab: overdue, today, the next seven days and the rest. A change to a to-do
/// waits under it.
private struct StageToDoList: View {
    @Environment(AppModel.self) private var model
    @State private var problem: String?

    var body: some View {
        let _ = model.tickMoments
        let board = model.toDoBoard()
        let sections = board.sections.filter { $0.kind != .done && !$0.items.isEmpty }
        let rows = Set(sections.flatMap(\.items).map { StagePlacement.Anchor.reminder($0.id) })
        let waiting = StageWaiting(pending: model.pending, rows: rows)
        List {
            StageWaitingSection(items: waiting.onTop)
            if !model.remindersOn {
                Section { SourceOffRows(id: .reminders) }.lookRows()
            } else if model.systemRefusesReminders {
                Section { SystemRefusedRows(id: .reminders, chooseAgain: false) }.lookRows()
            } else if sections.isEmpty {
                Section {
                    EmptyState(title: "Nothing to do", systemImage: "checklist", message: "Add one in To do, or ask.")
                }
                .lookRows()
            }
            ForEach(sections) { section in
                Section {
                    ForEach(model.ticks.listed(section.items, now: Date())) { reminder in
                        ReminderRow(reminder: reminder, onError: { problem = $0 })
                        StageRowWaiting(items: waiting.under(.reminder(reminder.id)))
                    }
                } header: {
                    SectionHeader(section.kind.title)
                }
                .lookRows()
            }
        }
        .lookPage()
        .stageProblem($problem)
    }
}

/// One person: their week's events, their to-dos and their collections, with their page a tap away.
private struct StagePersonList: View {
    @Environment(AppModel.self) private var model
    let profile: FamilyProfile
    @State private var viewing: FamilyEvent?
    @State private var problem: String?

    var body: some View {
        let events = model.vault.policy.allows(.read, on: .calendar)
            ? model.events.filter { $0.person == profile.name } : []
        let _ = model.tickMoments
        let board = model.toDoBoard(for: profile.name)
        let toDo = board.sections.filter { $0.kind != .done }.flatMap(\.items)
        List {
            StageWaitingSection(items: model.pending)
            Section {
                NavigationLink { ProfileEditor(profileID: profile.id) } label: {
                    ProfileRow(profile: profile)
                }
            }
            .lookRows()
            if !events.isEmpty {
                Section {
                    ForEach(events) { event in
                        EventRow(event: event, showsDay: true, onOpen: { viewing = event })
                    }
                } header: {
                    SectionHeader("This week")
                }
                .lookRows()
            }
            if !toDo.isEmpty {
                Section {
                    ForEach(toDo.prefix(8)) { reminder in
                        ReminderRow(reminder: reminder, showsPerson: false, onError: { problem = $0 })
                    }
                } header: {
                    SectionHeader("To do")
                }
                .lookRows()
            }
            PersonCollectionsSection(profile: profile)
        }
        .lookPage()
        .opensEvents($viewing)
        .stageProblem($problem)
    }
}

/// The events, reminders and facts an answer is about, as the rows under it show them: found by id
/// in what Inglenook has read, so the brain can't make one up or change how it reads.
private struct StageMentionedList: View {
    @Environment(AppModel.self) private var model
    let items: [ContextItem]
    @State private var problem: String?

    var body: some View {
        let rows = Set(items.compactMap { item -> StagePlacement.Anchor? in
            switch item.source {
            case .calendar: .event(item.id)
            case .reminders: .reminder(item.id)
            default: nil
            }
        })
        let waiting = StageWaiting(pending: model.pending, rows: rows)
        List {
            StageWaitingSection(items: waiting.onTop)
            Section {
                ForEach(items) { item in
                    MentionedItemRow(item: item) { problem = $0 }
                    switch item.source {
                    case .calendar: StageRowWaiting(items: waiting.under(.event(item.id)))
                    case .reminders: StageRowWaiting(items: waiting.under(.reminder(item.id)))
                    default: EmptyView()
                    }
                }
            }
            .lookRows()
        }
        .lookPage()
        .stageProblem($problem)
    }
}

private extension View {
    /// A tick or a delete that failed on the stage, said in an alert.
    func stageProblem(_ problem: Binding<String?>) -> some View {
        alert("That didn't work", isPresented: Binding(get: { problem.wrappedValue != nil },
                                                      set: { if !$0 { problem.wrappedValue = nil } })) {
            Button("OK") { problem.wrappedValue = nil }
        } message: {
            Text(problem.wrappedValue ?? "")
        }
    }
}
