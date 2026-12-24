import InglenookCore
import SwiftUI

struct TodayView: View {
    @Environment(AppModel.self) private var model
    @State private var message: String?
    /// Whether `message` is a refusal or a failure, for the banner's symbol.
    @State private var messageIsProblem = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var editor: EditorSeed?
    @State private var capturing = false
    @State private var captureOff = false
    @State private var checkIn: CheckIn?
    @State private var now = Date()
    @State private var roughDay: RoughDayProposal?
    @State private var showingNow = false
    @State private var sitting = false
    @State private var findingTime = false
    @State private var sharingDay = false
    /// Set after each Confirm: success when it ran, a warning when it was refused or failed.
    @State private var confirmFeedback: ConfirmFeedback?
    /// The event waiting for its delete to be confirmed.
    @State private var deleting: FamilyEvent?
    /// Clean up, Find or Tidy, opened from the More menu.
    @State private var tool: AskShortcut?
    /// The day picked in the week strip. Nil for today, so Today follows the date over midnight.
    /// In memory only: after a lock Today opens on today.
    @State private var chosenDay: Date?
    /// The event open to read.
    @State private var viewing: FamilyEvent?
    /// The event whose form opens once the sheet that shows it has closed.
    @State private var editAfterViewing: FamilyEvent?
    #if DEBUG
    @State private var seedApplied = false
    #endif

    /// The day on show: the one picked in the strip, or today.
    private var selectedDay: Date { WeekStrip.selected(chosenDay, now: now, calendar: .current) }
    private var showsToday: Bool { Calendar.current.isDate(selectedDay, inSameDayAs: now) }

    private var calendarOn: Bool { model.vault.policy.grant(for: .calendar).access >= .read }

    var body: some View {
        NavigationStack {
            List {
                // The week first, as in Calendar: a tap on a day shows that day.
                if calendarOn {
                    Section {
                        WeekStripView(days: WeekStrip.days(from: now, calendar: .current), selected: selectedDay, now: now,
                                      count: { WeekStrip.events(model.events, on: $0, calendar: .current).count },
                                      onSelect: { chosenDay = $0 })
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                }

                SaveProblemSection()

                if showsToday {
                    todaySections
                } else {
                    otherDaySections
                }
            }
            // After a lock, reopens the screen you were on, where you were (Michael's decision, 23 Dec 2026).
            .reopensKeptPlace(.today)
            .navigationTitle("Today")
            // The date under the title, in the navigation bar's own subtitle: "Wednesday 23 December, Week A".
            .navigationSubtitle(dayHeader(Calendar.current.startOfDay(for: now)))
            .navigationDestination(item: $tool) { tool in
                switch tool {
                case .cleanUpPhotos: PhotoCleanupView()
                case .findPhotos: PhotoFindView()
                case .tidy: TidyView()
                }
            }
            .asksFromHere()
            // Moves the now line and the countdowns along while Today is on screen.
            .task {
                now = Date()
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(30))
                    now = Date()
                }
            }
            .toolbar {
                if model.extraSupport.has(.nowView) {
                    Button {
                        showingNow = true
                    } label: {
                        Label("Now", systemImage: "scope")
                    }
                    .accessibilityHint("Shows only what is on, the one thing to do, and what is next")
                }
                // The rest in one menu, as in Apple's apps, so the bar keeps to what's used most.
                if model.captureOn || calendarOn || !tools.isEmpty {
                    Menu {
                        if calendarOn {
                            Button {
                                findingTime = true
                            } label: {
                                Label("Find a time", systemImage: "calendar.badge.clock")
                            }
                            .accessibilityHint("Finds when everyone is free")
                            Button {
                                sharingDay = true
                            } label: {
                                Label("Share the day", systemImage: "square.and.arrow.up")
                            }
                        }
                        if model.captureOn {
                            Button {
                                capturing = true
                            } label: {
                                Label("Capture", systemImage: "text.viewfinder")
                            }
                        }
                        // Clean up, Find and Tidy are things to do, so they are here and not in Settings.
                        if !tools.isEmpty {
                            Section {
                                ForEach(tools, id: \.self) { item in
                                    Button {
                                        tool = item
                                    } label: {
                                        Label(item.menuTitle, systemImage: item.systemImage)
                                    }
                                }
                            }
                        }
                    } label: {
                        Label("More", systemImage: "ellipsis.circle")
                    }
                }
                if calendarOn {
                    Button {
                        editor = EditorSeed(draft: model.blankDraft())
                    } label: {
                        Label("Add event", systemImage: "plus")
                    }
                    .keyboardShortcut("n")
                }
            }
            .sheet(item: $editor) { seed in
                // Today moves to the day the event is now on, so it is there to see.
                EventEditorView(seed: seed, onDelete: seed.existing.map { event in { deleting = event } },
                                onSaved: { chosenDay = $0 })
            }
            // An event, opened to read. Edit closes it, and then the form opens.
            .sheet(item: $viewing, onDismiss: {
                if let event = editAfterViewing {
                    editAfterViewing = nil
                    editor = EditorSeed(editing: event)
                }
            }) { event in
                EventDetailView(event: event, onEdit: model.canChange(event) ? { editAfterViewing = event } : nil)
            }
            #if DEBUG
            // Test mode only: opens the day and the event a screenshot asks for (see `TodaySeed`).
            .onChange(of: model.events.isEmpty, initial: true) { _, empty in
                guard model.isUITest, TodaySeed.isOn, !empty, !seedApplied else { return }
                seedApplied = true
                let days = WeekStrip.days(from: now, calendar: .current)
                if let offset = TodaySeed.dayOffset, offset < days.count { chosenDay = days[offset] }
                if TodaySeed.opensEvent {
                    let list = WeekStrip.events(model.events, on: selectedDay, calendar: .current)
                    viewing = list.first { $0.notes != nil } ?? list.first
                }
            }
            #endif
            // The walk-through, once, on the first run. Putting it away any way counts as seen.
            .sheet(isPresented: Binding(
                get: { !model.vault.app.setupHidden && !model.vault.app.welcomeSeen },
                set: { if !$0 { model.update { $0.app.welcomeSeen = true } } }
            )) { OnboardingView() }
            .sheet(isPresented: $capturing) { CaptureView() }
            .sheet(item: $checkIn) { item in CheckInSheet(checkIn: item) }
            .sheet(item: $roughDay) { proposal in RoughDaySheet(proposal: proposal) }
            .sheet(isPresented: $showingNow) { NowView() }
            .sheet(isPresented: $sharingDay) { DayShareSheet() }
            .sheet(isPresented: $sitting) { SitWithMeView() }
            .sheet(isPresented: $findingTime, onDismiss: { Task { await model.refresh() } }) { FindTimeView() }
            // "Read this in Inglenook": Capture picks the item up. If Capture is off, it is dropped unread.
            .onChange(of: IntentInbox.shared.pendingCapture != nil, initial: true) { _, pending in
                guard pending else { return }
                if model.captureOn {
                    capturing = true
                } else {
                    IntentInbox.shared.pendingCapture = nil
                    captureOff = true
                }
            }
            .alert("Capture is off", isPresented: $captureOff) {
                Button("OK") {}
            } message: {
                Text("Inglenook didn't read what you shared and hasn't kept it. To use Read this in Inglenook, turn on Capture in Settings, Connections.")
            }
            .refreshable { await model.refresh() }
            // Deleting always takes a second tap: shared calendars lose it on every device too.
            .confirmationDialog("Delete \(deleting?.title ?? "event")?",
                                isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible, presenting: deleting) { event in
                Button("Delete event", role: .destructive) {
                    Task {
                        messageIsProblem = false
                        message = await model.deleteEvent(event)
                    }
                }
            } message: { event in
                Text("It goes from \(event.calendarTitle.isEmpty ? "its calendar" : event.calendarTitle), on every device that shares it. If it repeats, only this one goes.")
            }
            // Here, not on the row: the row leaves the list as soon as Confirm is tapped.
            .sensoryFeedback(trigger: confirmFeedback) { _, feedback in
                feedback.map { $0.refused ? .warning : .success }
            }
            // What happened, at the foot of the screen, with Undo after a delete: Apple's Calendar
            // has no bin, so the moment after a delete is the chance to undo it.
            .resultBanner($message, problem: messageIsProblem, undo: undoDelete)
        }
    }

    /// Today itself, in the order it is needed: what waits for you, the day's events, what is
    /// still to do, meals, then support.
    @ViewBuilder private var todaySections: some View {
        SetupSection()

        TaskTimerSection(onError: { showProblem($0) })

        if !model.pending.isEmpty {
            Section {
                ForEach(model.pending) { item in
                    PendingRow(item: item) { result, refused in
                        confirmFeedback = ConfirmFeedback(refused: refused)
                        messageIsProblem = refused
                        message = result
                    }
                }
            } header: {
                WaitingForYouLabel()
            }
        }

        // What is on, with the line for now.
        if calendarOn {
            daySection(selectedDay)
        }

        // After the day they belong to: each row above already says what it clashes with.
        if !model.clashes.isEmpty {
            Section("Clashes") {
                ForEach(model.clashes) { clash in
                    VStack(alignment: .leading, spacing: 4) {
                        Label {
                            Text(clash.person).font(.headline)
                        } icon: {
                            Image(systemName: "exclamationmark.triangle").foregroundStyle(Brand.ember)
                        }
                        Text("\(clash.first.title) overlaps \(clash.second.title), \(clash.second.start, format: .dateTime.weekday(.wide).hour().minute())")
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }

        CheckInSection(open: $checkIn)

        if !toDoNow.isEmpty {
            Section("To do") {
                ForEach(toDoNow.prefix(maxToDo)) { reminder in
                    ReminderRow(reminder: reminder, onError: { showProblem($0) })
                }
                if toDoNow.count > maxToDo {
                    Text("\(toDoNow.count - maxToDo) more in To do")
                        .foregroundStyle(Brand.inkMuted)
                        .contentTransition(.numericText())
                }
            }
        }

        MealsTodaySection()

        if !model.extraSupport.asked {
            ExtraSupportQuestion()
        }

        if model.extraSupport.has(.sitWithMe)
            || (model.extraSupport.has(.roughDay) && !model.roughDayProposal(now: now).isEmpty) {
            Section {
                // Two real buttons side by side, stacked at the largest text sizes, in place
                // of two lines of tinted text in a card.
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: 8))
                    : AnyLayout(HStackLayout(spacing: 12))
                layout {
                    if model.extraSupport.has(.sitWithMe) {
                        Button { sitting = true } label: {
                            Text("Sit with me").frame(maxWidth: .infinity)
                        }
                        .accessibilityHint("A timed session for one task, with Inglenook counting down beside you")
                    }
                    if model.extraSupport.has(.roughDay), !model.roughDayProposal(now: now).isEmpty {
                        Button { roughDay = model.roughDayProposal() } label: {
                            Text("Rough day?").frame(maxWidth: .infinity)
                        }
                        .accessibilityHint("Moves what can wait to tomorrow")
                    }
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
        }

        if !calendarOn {
            Section {
                EmptyState(
                    title: "Calendars are off",
                    systemImage: "calendar.badge.exclamationmark",
                    message: "Turn them on in Settings, Connections. Inglenook reads them on this device only.")
                NavigationLink("Open Calendars in Connections") {
                    ConnectorView(manifest: ConnectorManifest.manifest(for: .calendar))
                }
            }
        }
    }

    /// Another day from the strip: its events, what is due, and its meals. What waits for you,
    /// clashes and check-ins stay on today.
    @ViewBuilder private var otherDaySections: some View {
        daySection(selectedDay)

        let due = WeekStrip.reminders(model.reminders, on: selectedDay, calendar: .current)
        if !due.isEmpty {
            Section("To do") {
                ForEach(due) { reminder in
                    ReminderRow(reminder: reminder, onError: { showProblem($0) })
                }
            }
        }

        MealsTodaySection(day: selectedDay)
    }

    private let maxToDo = 5

    /// Undo, while the banner is still the one about the event just deleted.
    private var undoDelete: (() -> Void)? {
        guard let deleted = model.deletedEvent, deleted.message == message else { return nil }
        return {
            Task {
                let result = await model.undoDeleteEvent()
                messageIsProblem = false
                message = result
            }
        }
    }

    private func showProblem(_ text: String) {
        messageIsProblem = true
        message = text
    }

    /// Clean up, Find and Tidy, for the sources that are switched on.
    private var tools: [AskShortcut] {
        AskShortcut.allCases.filter { $0.isAvailable(policy: model.vault.policy) }
    }

    /// One day's events, with the line for now on today's. A tap opens one to read.
    @ViewBuilder
    private func daySection(_ day: Date) -> some View {
        let relative = WeekStrip.relative(day, now: now, calendar: .current)
        Section(dayTitle(day, relative)) {
            let list = WeekStrip.events(model.events, on: day, calendar: .current)
            if list.isEmpty {
                Text(nothingOn(day, relative)).foregroundStyle(Brand.inkMuted)
            }
            let nowAt = DayTimeline.nowIndex(list, day: day, now: now, calendar: .current)
            ForEach(Array(list.enumerated()), id: \.element.id) { index, event in
                if index == nowAt { NowLine(now: now) }
                EventRow(event: event,
                         countdown: DayTimeline.countdown(event, now: now, calendar: .current),
                         onOpen: { viewing = event })
                    .modifier(EventActions(event: event, canChange: model.canChange(event),
                                           onEdit: { editor = EditorSeed(editing: event) },
                                           onDelete: { deleting = event }))
            }
            if let nowAt, nowAt == list.count, !list.isEmpty { NowLine(now: now) }
        }
    }

    /// "On today", "Tomorrow, Friday 25 December", or "Saturday 26 December".
    private func dayTitle(_ day: Date, _ relative: WeekStrip.Relative) -> String {
        switch relative {
        case .today: "On today"
        case .tomorrow: "Tomorrow, \(dayHeader(day))"
        case .later: dayHeader(day)
        }
    }

    private func nothingOn(_ day: Date, _ relative: WeekStrip.Relative) -> String {
        switch relative {
        case .today: "Nothing on today"
        case .tomorrow: "Nothing on tomorrow"
        case .later: "Nothing on \(day.formatted(.dateTime.weekday(.wide)))"
        }
    }

    /// Overdue and due today, for everyone.
    private var toDoNow: [FamilyReminder] {
        let board = model.toDoBoard()
        return board.items(.overdue) + board.items(.today)
    }

    /// "Monday 14 December", with the week's name on today and on the first day of each new week:
    /// "Monday 21 December, Week A".
    private func dayHeader(_ day: Date) -> String {
        let date = day.formatted(.dateTime.weekday(.wide).day().month(.wide))
        guard let name = model.weekName(on: day) else { return date }
        let calendar = Calendar.current
        let isFirst = calendar.isDateInToday(day)
        let startsWeek = calendar.dateInterval(of: .weekOfYear, for: day)?.start == calendar.startOfDay(for: day)
        return isFirst || startsWeek ? "\(date), \(name)" : date
    }
}

extension AskShortcut {
    /// The name in Today's More menu, where "Open" would be one word too many.
    var menuTitle: String {
        switch self {
        case .cleanUpPhotos: "Clean up photos"
        case .findPhotos: "Find photos"
        case .tidy: "Tidy calendars and reminders"
        }
    }

    var systemImage: String {
        switch self {
        case .cleanUpPhotos: "photo.stack"
        case .findPhotos: "photo.badge.magnifyingglass"
        case .tidy: "calendar.badge.checkmark"
        }
    }
}

/// Edit and Delete on an event's row, by swipe and by long press or right click. Only for an event
/// Inglenook may change.
struct EventActions: ViewModifier {
    let event: FamilyEvent
    let canChange: Bool
    let onEdit: () -> Void
    let onDelete: () -> Void

    func body(content: Content) -> some View {
        if canChange {
            content
                .swipeActions(allowsFullSwipe: false) {
                    // Red, without the destructive role, so the row stays put until the dialog is answered.
                    Button("Delete", action: onDelete).tint(.red)
                    // The system's own grey, as on Reminders' Details: the default was too pale to read.
                    Button("Edit", action: onEdit).tint(.gray)
                }
                .contextMenu {
                    Button("Edit", systemImage: "pencil", action: onEdit)
                    Button("Delete", systemImage: "trash", role: .destructive, action: onDelete)
                }
        } else {
            content
        }
    }
}

/// The line for now in today's events, with the time.
struct NowLine: View {
    let now: Date

    var body: some View {
        HStack(spacing: 8) {
            Text("Now, \(now.formatted(date: .omitted, time: .shortened))")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tint)
            Capsule().fill(.tint).frame(height: 2)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }
}

struct PendingRow: View {
    @Environment(AppModel.self) private var model
    let item: AppModel.PendingAction
    /// What happened, and whether it was refused or failed.
    let onResult: (String, Bool) -> Void

    /// In an Ask conversation there is no section header, so the card says it is waiting itself.
    var showsWaitingLabel = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                if showsWaitingLabel {
                    WaitingForYouLabel().font(.subheadline.weight(.semibold))
                }
                Text(item.summary)
                if let from = item.from {
                    Text("From: \(from)").font(.footnote).foregroundStyle(Brand.inkMuted)
                }
            }
            .accessibilityElement(children: .combine)
            // A photo has no title to name, so a card that asks to move photos shows them, read from
            // this device while the card is on screen. Confirm is the tap rule 4 rests on.
            if item.action.tool == "photos.delete", model.vault.policy.allows(.read, on: .photos) {
                PhotoTileStrip(tiles: PhotoCleanupRules.tiles(ids: AppModel.photoIDs(item.action.arguments)))
            }
            // A message, an email, an invite or a Shortcut leaves the device once you send it.
            if let destination = ToolDescriptor.descriptor(item.action.tool)?.leavesDeviceTo {
                BoundaryBadge(leavesTo: destination)
            }
            ConfirmSkipButtons(onConfirm: confirm, onSkip: { model.skip(item) })
        }
        .padding(.vertical, 6)
        // The same two choices as the buttons, each still the user's own tap.
        .swipeActions(allowsFullSwipe: false) {
            Button("Skip") { model.skip(item) }
        }
        .contextMenu {
            Button("Confirm", systemImage: "checkmark", action: confirm)
            Button("Skip", systemImage: "xmark") { model.skip(item) }
        }
    }

    private func confirm() {
        Task {
            let result = await model.confirm(item)
            onResult(result.message, result.refused)
        }
    }
}

/// "Waiting for you" with the ember dot, the one place the dot appears. The words say it; the dot
/// supports them.
struct WaitingForYouLabel: View {
    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(Brand.ember).frame(width: 8, height: 8).accessibilityHidden(true)
            Text("Waiting for you")
        }
    }
}

/// One Confirm's haptic. A new value each time, so two confirms in a row both play.
struct ConfirmFeedback: Equatable {
    let id = UUID()
    let refused: Bool
}
