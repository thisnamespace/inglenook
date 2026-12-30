import InglenookCore
import SwiftUI

/// Calendar's day: the week in a strip, then one day's events, what is due and its meals. A tap on an event
/// opens it, and a swipe edits or deletes it. Calendar has the bar round it (`CalendarTabView`).
struct CalendarDayView: View {
    @Environment(AppModel.self) private var model
    /// The day picked in the week strip or with Go to date. Nil for today, so the day follows the date over
    /// midnight. Calendar holds it, in memory only: after a lock it is today.
    @Binding var chosenDay: Date?
    /// Calendar's own sheet, for any day at all.
    let goToDate: () -> Void
    /// The week of meals, and Bills and renewals, opened from the line at the top.
    @State private var showingMeals = false
    @State private var showingBills = false
    @State private var message: String?
    /// Whether `message` is a refusal or a failure, for the banner's symbol.
    @State private var messageIsProblem = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var editor: EditorSeed?
    @State private var now = Date()
    /// The event waiting for its delete to be confirmed.
    @State private var deleting: FamilyEvent?
    /// The events of a week paged to, read live as it comes on show and dropped as it goes
    /// (rule 6). The week that starts today is `model.events`, and is not held twice.
    @State private var weekEvents: [FamilyEvent] = []
    /// The event open to read.
    @State private var viewing: FamilyEvent?
    /// The event whose form opens once the sheet that shows it has closed.
    @State private var editAfterViewing: FamilyEvent?
    /// The row the summary line asked to show, scrolled to and then put back to nil.
    @State private var scrollTarget: String?
    @Environment(\.openTab) private var openTab
    /// A clashing event to open in the form at a new time, once its sheet has closed.
    @State private var moveAfterViewing: EditorSeed?
    /// The to-do open in its form, from a row under To do, as To do's own rows open it.
    @State private var editingReminder: ReminderSeed?
    #if DEBUG
    @State private var seedApplied = false
    #endif

    /// The day on show: the one picked in the strip or with Go to date, or today. With Calendars
    /// off there is no strip to come back with, so it is today.
    private var selectedDay: Date { WeekStrip.selected(calendarOn ? chosenDay : nil, now: now, calendar: .current) }
    private var showsToday: Bool { Calendar.current.isDate(selectedDay, inSameDayAs: now) }
    /// The seven days in the strip: the week, counted from today, that holds the day on show.
    private var weekDays: [Date] { WeekStrip.week(showing: selectedDay, now: now, calendar: .current) }
    private var showsThisWeek: Bool { WeekStrip.page(of: selectedDay, now: now, calendar: .current) == 0 }
    /// The events of the week on show.
    private var shownEvents: [FamilyEvent] { showsThisWeek ? model.events : weekEvents }
    private var shownClashes: [Clash] { showsThisWeek ? model.clashes : ClashDetector.clashes(in: weekEvents) }

    private var calendarOn: Bool { model.vault.policy.grant(for: .calendar).access >= .read }

    /// The day on show, said once, as the title: "Friday 25 December" on today. Another day is
    /// "Sat 9 Jan", or "Sat 9 Jan 2027" in another year: the bar has Today beside it then, and a
    /// longer title folded Add event away into a menu. At the largest text sizes the bar would cut
    /// the long form short ("Thursday 24 Dece…"), so there today is short too.
    private var title: String {
        let sameYear = Calendar.current.isDate(selectedDay, equalTo: now, toGranularity: .year)
        if typeSize.isAccessibilitySize || !showsToday {
            return sameYear
                ? selectedDay.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
                : selectedDay.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year())
        }
        // The day in full and the month short: "Wednesday 30 December" left no room for the
        // buttons beside it, and iOS moved them into the bar's overflow menu (26 Dec 2026).
        return sameYear
            ? selectedDay.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))
            : selectedDay.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).year())
    }

    /// The week's name under the title, on today and on the first day of each week: "Week A".
    private var subtitle: String { weekName(selectedDay) ?? "" }

    /// Shows the same weekday a number of weeks back or on.
    private func move(weeks: Int) {
        show(WeekStrip.moved(selectedDay, weeks: weeks, calendar: .current))
    }

    /// Shows a day. Today is kept as nil, so it still follows the date over midnight.
    private func show(_ day: Date) {
        chosenDay = Calendar.current.isDate(day, inSameDayAs: now) ? nil : Calendar.current.startOfDay(for: day)
        loadWeek(showing: day)
    }

    /// Reads the events of the week that holds a day, when it is not the week Inglenook already
    /// holds. They are read from the calendar each time and kept nowhere (rule 6).
    private func loadWeek(showing day: Date) {
        let calendar = Calendar.current
        guard calendarOn, WeekStrip.page(of: day, now: now, calendar: calendar) != 0 else {
            weekEvents = []
            return
        }
        let days = WeekStrip.week(showing: day, now: now, calendar: calendar)
        guard let start = days.first, let end = calendar.date(byAdding: .day, value: WeekStrip.length, to: start) else { return }
        weekEvents = model.events(from: start, to: end)
    }

    var body: some View {
        ScrollViewReader { proxy in
            page
                .onChange(of: scrollTarget) { _, target in
                    guard let target else { return }
                    withAnimation { proxy.scrollTo(target, anchor: .top) }
                    scrollTarget = nil
                }
        }
    }

    @ViewBuilder private var page: some View {
        Group {
            // One column, kept to a reading width. In a wide window, the week, the summary and the
            // day's events and clashes (marked `.readingColumn(.first)`) beside the rest: to do and
            // meals, in the order they have here.
            ReadingList(split: .marked) {
                // The week first, as in Calendar: a tap on a day shows that day.
                if calendarOn {
                    Section {
                        WeekStripView(days: weekDays, selected: selectedDay, now: now,
                                      count: { WeekStrip.events(shownEvents, on: $0, calendar: .current).count },
                                      onSelect: { show($0) },
                                      onMove: { move(weeks: $0) })
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                    .readingColumn(.first)
                    .lookRows()
                }

                summarySection

                SaveProblemSection()

                HiddenCalendarsNote()

                if showsToday {
                    todaySections
                } else {
                    otherDaySections
                }
            }
            #if os(iOS)
            // The week and the day sit close, as one block, with the space of a list's own sections.
            .listSectionSpacing(.compact)
            // The week straight under the title, with no empty band above it.
            .contentMargins(.top, 0, for: .scrollContent)
            #endif
            // The day on show, the one place its date is said.
            .navigationTitle(title)
            #if os(iOS)
            // In the bar's own row, so the week and the first event sit high on the screen, as in
            // Apple's Calendar. A large title took a quarter of the screen before the first event.
            .toolbarTitleDisplayMode(.inline)
            #endif
            .navigationSubtitle(subtitle)
            .navigationDestination(isPresented: $showingMeals) { MealWeekView() }
            .navigationDestination(isPresented: $showingBills) { BillsView() }
            // Moves the now line and the countdowns along while the day is on screen.
            .task {
                now = Date()
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(30))
                    now = Date()
                }
            }
            .toolbar {
                // The way back from another day, in words, only while one is on show.
                ToolbarItem(placement: .navigation) {
                    if !showsToday {
                        Button("Today") { show(now) }
                            .accessibilityIdentifier("today.back")
                            .accessibilityHint("Goes back to today")
                    }
                }
            }
            .toolbar { dayMenu }
            .sheet(item: $editor) { seed in
                // The day moves to the one the event is now on, so it is there to see.
                EventEditorView(seed: seed, onDelete: seed.existing.map { event in { deleting = event } },
                                onSaved: { show($0) })
                    .talksInFront()
            }
            // A day picked with Go to date, or the one an event was added to.
            .onChange(of: chosenDay) { loadWeek(showing: selectedDay) }
            // The week Inglenook holds was read again, after a change or a pull to refresh: a
            // week paged to is read again with it.
            .onChange(of: model.calendarReads) { loadWeek(showing: selectedDay) }
            // As Inglenook locks, a week paged to goes from memory with the rest: locked, it reads nothing.
            .onChange(of: model.state == .unlocked) { loadWeek(showing: selectedDay) }
            // Weeks are counted from today, so at midnight the day on show may be in another one.
            .onChange(of: Calendar.current.startOfDay(for: now)) { loadWeek(showing: selectedDay) }
            // An event, opened to read. Edit closes it, and then the form opens.
            .sheet(item: $viewing, onDismiss: {
                if let event = editAfterViewing {
                    editAfterViewing = nil
                    editor = EditorSeed(editing: event)
                }
                if let seed = moveAfterViewing {
                    moveAfterViewing = nil
                    editor = seed
                }
            }) { event in
                EventDetailView(event: event, onEdit: model.canChange(event) ? { editAfterViewing = event } : nil,
                                clashes: shownClashes, onMove: { moveAfterViewing = $0 })
                    .talksInFront()
            }
            #if DEBUG
            // Test mode only: opens the day and the event a screenshot asks for (see `TodaySeed`).
            .onChange(of: model.events.isEmpty, initial: true) { _, empty in
                guard model.isUITest, TodaySeed.isOn, !empty, !seedApplied else { return }
                seedApplied = true
                var day = Calendar.current.startOfDay(for: now)
                if let offset = TodaySeed.dayOffset, let asked = Calendar.current.date(byAdding: .day, value: offset, to: day) {
                    day = asked
                    show(day)
                }
                let list = WeekStrip.events(model.events, on: day, calendar: .current)
                let event = list.first { $0.notes != nil } ?? list.first
                // A moment later: a sheet asked for while the day is still being laid out is sometimes dropped.
                Task {
                    try? await Task.sleep(for: .milliseconds(700))
                    if TodaySeed.opensEvent { viewing = event }
                    if TodaySeed.opensGoToDate { goToDate() }
                    switch TodaySeed.opensForm {
                    case "new": editor = EditorSeed(draft: model.blankDraft(on: day))
                    case "edit": editor = event.map { EditorSeed(editing: $0) }
                    default: break
                    }
                }
            }
            #endif
            .sheet(item: $editingReminder) { seed in ReminderEditorView(seed: seed).talksInFront() }
            .refreshable {
                await model.refresh()
                loadWeek(showing: selectedDay)
            }
            // Deleting always takes a second tap: shared calendars lose it on every device too.
            .confirmationDialog("Delete \(deleting?.title ?? "event")?",
                                isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible, presenting: deleting) { event in
                // The same event in several calendars: one card offers every copy Inglenook may
                // change, and still waits for this tap (rule 4).
                let copies = event.changeableCopies.count
                if copies > 1 {
                    Button("Delete all \(copies) copies", role: .destructive) {
                        Task {
                            messageIsProblem = false
                            message = await model.deleteEvent(event, allCopies: true)
                            loadWeek(showing: selectedDay)
                        }
                    }
                }
                let repeats = model.eventRepeats(id: event.id)
                Button(copies > 1 ? "Delete only from \(event.calendarTitle.isEmpty ? "this calendar" : event.calendarTitle)"
                       : repeats ? EventSpan.thisEvent.title(deleting: true) : "Delete event",
                       role: .destructive) {
                    Task {
                        messageIsProblem = false
                        message = await model.deleteEvent(event)
                        loadWeek(showing: selectedDay)
                    }
                }
                // A repeating event: this and later ones, from the calendar it is in. No Undo follows.
                if repeats {
                    Button(EventSpan.futureEvents.title(deleting: true), role: .destructive) {
                        Task {
                            messageIsProblem = false
                            message = await model.deleteEvent(event, span: .futureEvents)
                            loadWeek(showing: selectedDay)
                        }
                    }
                }
            } message: { event in
                Text(deleteMessage(for: event))
            }
            // What happened, at the foot of the screen, with Undo after a delete: Apple's Calendar
            // has no bin, so the moment after a delete is the chance to undo it.
            .resultBanner($message, problem: messageIsProblem, undo: undoDelete)
            .undoesDeletedReminder()
            .undoesTick()
        }
    }

    /// Moving about the days, on the title.
    @ToolbarContentBuilder private var dayMenu: some ToolbarContent {
        // Moving about the days, on the title, as in Apple's apps: what the swipe on the
        // strip does, for a keyboard, a pointer and VoiceOver, and any date at all.
        if calendarOn {
            ToolbarTitleMenu {
                Button {
                    goToDate()
                } label: {
                    Label("Go to date", systemImage: "calendar")
                }
                if !showsToday {
                    Button {
                        show(now)
                    } label: {
                        Label("Go to today", systemImage: "arrow.uturn.backward")
                    }
                }
                Button {
                    move(weeks: -1)
                } label: {
                    Label("Previous week", systemImage: "chevron.backward")
                }
                Button {
                    move(weeks: 1)
                } label: {
                    Label("Next week", systemImage: "chevron.forward")
                }
            }
        }
    }

    /// What matters on the day on show, in one short line, each part opening what it names. Worked
    /// out each time from what was read live, and gone when there is nothing to say.
    @ViewBuilder private var summarySection: some View {
        let parts = TodaySummary.parts(day: selectedDay, now: now,
                                       events: calendarOn ? shownEvents : [], clashes: calendarOn ? shownClashes : [],
                                       reminders: model.reminders,
                                       needs: calendarOn ? EventNeeds.needs(on: selectedDay, events: shownEvents, facts: model.vault.memory,
                                                                            people: model.vault.people, calendar: .current) : [],
                                       dinner: model.meals.plan.meal(on: MealDay.stamp(selectedDay, calendar: .current), at: .dinner)?
                                           .dishes.first?.title,
                                       bills: model.billsComingUp, calendar: .current,
                                       // As every time under it is written: with 24-hour time on, this said 3:15 beside 03:15.
                                       time: { $0.formatted(.dateTime.hour().minute()) })
        if !parts.isEmpty {
            // A header with no rows: a row has iOS's minimum row height, which pushed the first
            // event out of the top quarter of the screen.
            Section {
            } header: {
                TodaySummaryLine(parts: parts, onOpen: openSummary)
                    .textCase(nil)
            }
            #if os(iOS)
            // Close to the strip above and the events below: the line is a caption to the day,
            // and the first event should start in the top quarter of the screen.
            .listSectionSpacing(4)
            #endif
            // Over the day it sums up, in a wide window's first column.
            .readingColumn(.first)
            .lookRows()
        }
    }

    /// Opens what a part of the summary names.
    private func openSummary(_ target: TodaySummary.Target) {
        switch target {
        case .events:
            scrollTarget = WeekStrip.events(shownEvents, on: selectedDay, calendar: .current).first?.id
        case .event(let id):
            viewing = shownEvents.first { $0.id == id }
        case .overdue:
            model.toDoShowsOverdue = true
            openTab(.toDo)
        case .due:
            scrollTarget = WeekStrip.reminders(model.reminders, on: selectedDay, calendar: .current).first?.id
        case .meals:
            showingMeals = true
        case .bills:
            showingBills = true
        }
    }

    /// Today itself: the day's events, clashes on other days, what is still to do and the meals. What waits for
    /// you, check-ins and the rest are on Home.
    @ViewBuilder private var todaySections: some View {
        // Never asked: the choice comes first, since without it there are no days to show. It is
        // the same choice the set-up guide offers, in place (`SwitchOnInPlace.swift`).
        if !calendarOn, model.vault.whyOff(.calendar) != .chosen {
            Section {
                SourceOffRows(id: .calendar, brief: true)
            }
            .lookRows()
        }

        // What is on, with the line for now.
        if calendarOn {
            daySection(selectedDay).readingColumn(.first)
        }

        // A clash is said once (item v of the 24 Dec review): on the rows of its own events,
        // above. Only one on another day, whose rows are not on show, is listed here.
        let elsewhere = WeekStrip.clashesElsewhere(
            model.clashes, shown: WeekStrip.events(model.events, on: selectedDay, calendar: .current))
        if calendarOn, !elsewhere.isEmpty {
            Section {
                ForEach(elsewhere) { clash in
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
            } header: {
                SectionHeader("Clashes on other days")
            }
            .readingColumn(.first)
            .lookRows()
        }

        if !toDoNow.isEmpty {
            Section {
                ForEach(toDoNow.prefix(maxToDo)) { reminder in
                    ReminderRow(reminder: reminder,
                                onEdit: { editingReminder = ReminderSeed(existing: reminder) },
                                onError: { showProblem($0) })
                }
                if toDoNow.count > maxToDo {
                    Button("\(toDoNow.count - maxToDo) more in To do") { openTab(.toDo) }
                        .contentTransition(.numericText())
                }
            } header: {
                SectionHeader("To do")
            }
            .lookRows()
        }

        MealsTodaySection(day: selectedDay)

        if !calendarOn, model.vault.whyOff(.calendar) == .chosen {
            // Off by choice: one line, which opens Calendars in Settings (`SwitchOnInPlace.swift`).
            Section {
                SourceOffRows(id: .calendar, brief: true)
            }
            .lookRows()
        }
    }

    /// Another day from the strip: its events, what is due, and its meals. Clashes stay on today.
    @ViewBuilder private var otherDaySections: some View {
        daySection(selectedDay).readingColumn(.first)

        let _ = model.tickMoments
        let due = model.ticks.listed(WeekStrip.reminders(model.reminders, on: selectedDay, calendar: .current), now: Date())
        if !due.isEmpty {
            Section {
                ForEach(due) { reminder in
                    ReminderRow(reminder: reminder,
                                onEdit: { editingReminder = ReminderSeed(existing: reminder) },
                                onError: { showProblem($0) })
                }
            } header: {
                SectionHeader("To do")
            }
            .lookRows()
        }

        MealsTodaySection(day: selectedDay)
    }

    private let maxToDo = 5

    /// Where a delete reaches. What happens to a series is said only for an event that is one of a
    /// series, and copies in calendars Inglenook can't change are said to stay.
    private func deleteMessage(for event: FamilyEvent) -> String {
        var text: String
        if event.changeableCopies.count > 1 {
            text = "It's in \(EventRowStyle.list(event.changeableCopies.map(\.calendarTitle))). It goes from each calendar you choose, on every device that shares it."
        } else {
            text = "It goes from \(event.calendarTitle.isEmpty ? "its calendar" : event.calendarTitle), on every device that shares it."
        }
        let fixed = event.fixedCopies.map(\.calendarTitle).filter { !$0.isEmpty }
        if !fixed.isEmpty {
            text += " \(EventRowStyle.list(fixed)) can't be changed from here, so \(fixed.count == 1 ? "its copy stays" : "their copies stay")."
        }
        if model.eventRepeats(id: event.id) { text += " " + EventSpan.question(deleting: true, changesRepeat: false) }
        return text
    }

    /// Undo, while the banner is still the one about the event just deleted.
    private var undoDelete: (() -> Void)? {
        guard let deleted = model.deletedEvent, deleted.message == message else { return nil }
        return {
            Task {
                let result = await model.undoDeleteEvent()
                loadWeek(showing: selectedDay)
                messageIsProblem = false
                message = result
            }
        }
    }

    private func showProblem(_ text: String) {
        messageIsProblem = true
        message = text
    }

    /// One day's events, with the line for now on today's. A tap opens one to read.
    @ViewBuilder
    private func daySection(_ day: Date) -> some View {
        let relative = WeekStrip.relative(day, now: now, calendar: .current)
        // No header: the title says the day.
        Section {
            let list = WeekStrip.events(shownEvents, on: day, calendar: .current)
            if model.systemRefusesCalendars {
                // Not read is not free: say so, and never "Nothing on today".
                SystemRefusedRows(id: .calendar, chooseAgain: false)
            } else if list.isEmpty {
                Text(nothingOn(day, relative)).foregroundStyle(Brand.inkMuted)
            }
            let nowAt = DayTimeline.nowIndex(list, day: day, now: now, calendar: .current)
            ForEach(Array(list.enumerated()), id: \.element.id) { index, event in
                if index == nowAt { NowLine(now: now) }
                // The Board's line, in the list's type. A tap opens it to read, with Directions there.
                Button { viewing = event } label: {
                    DayEventLine(event: event, now: now, clashes: shownClashes, showsEnd: true, showsPlace: true,
                                 countdown: DayTimeline.countdown(event, now: now, calendar: .current), day: day)
                        .contentShape(Rectangle())
                }
                // Plain, so the list doesn't tint the words as a link.
                .buttonStyle(.plain)
                .accessibilityHint("Opens it")
                .modifier(EventActions(event: event, canChange: model.canChange(event),
                                       onEdit: { editor = EditorSeed(editing: event) },
                                       onDelete: { deleting = event }))
            }
            if let nowAt, nowAt == list.count, !list.isEmpty { NowLine(now: now) }
        }
        .lookRows()
    }

    private func nothingOn(_ day: Date, _ relative: WeekStrip.Relative) -> String {
        switch relative {
        case .today: "Nothing on today"
        case .tomorrow: "Nothing on tomorrow"
        case .yesterday: "Nothing was on yesterday"
        // The title says which day, so the date isn't said twice.
        case .earlier: "Nothing was on that day"
        case .later: "Nothing on that day"
        }
    }

    /// Overdue and due today, for everyone.
    private var toDoNow: [FamilyReminder] {
        let board = model.toDoBoard()
        // A row ticked a moment ago stays, ticked, then leaves, as on To do.
        let _ = model.tickMoments
        return model.ticks.listed(board.items(.overdue) + board.items(.today), now: Date())
    }

    /// The week's name, "Week A", on today and on the first day of each new week. Nil otherwise.
    private func weekName(_ day: Date) -> String? {
        guard let name = model.weekName(on: day) else { return nil }
        let calendar = Calendar.current
        let isFirst = calendar.isDateInToday(day)
        let startsWeek = calendar.dateInterval(of: .weekOfYear, for: day)?.start == calendar.startOfDay(for: day)
        return isFirst || startsWeek ? name : nil
    }
}

extension AskShortcut {
    /// The name in Tidy up, where "Open" would be one word too many.
    var menuTitle: String {
        switch self {
        case .cleanUpPhotos: "Clean up photos"
        case .findPhotos: "Find photos"
        case .tidy: "Tidy calendars and reminders"
        case .mailDates: "Dates in your email"
        case .cleanUpMail: "Clean up email"
        case .pinAtHome: "Pin a picture at home"
        }
    }

    var systemImage: String {
        switch self {
        case .cleanUpPhotos: "photo.stack"
        case .findPhotos: "photo.badge.magnifyingglass"
        case .tidy: "calendar.badge.checkmark"
        case .mailDates: "envelope.open"
        case .cleanUpMail: "envelope.badge"
        case .pinAtHome: "pin"
        }
    }
}

/// Go to date: a calendar to pick any day from, past or to come. A tap on a day shows it.
struct GoToDateSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var day: Date
    private let onPick: (Date) -> Void

    init(day: Date, onPick: @escaping (Date) -> Void) {
        _day = State(initialValue: day)
        self.onPick = onPick
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    DatePicker("Date", selection: $day, displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .accessibilityIdentifier("goToDate.picker")
                }
                .lookRows()
                Section {
                    Button("Today") {
                        onPick(Date())
                        dismiss()
                    }
                    .accessibilityIdentifier("goToDate.today")
                    .accessibilityHint("Goes back to today")
                }
                .lookRows()
            }
            .lookPage()
            .navigationTitle("Go to date")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                CloseToolbarItem()
            }
            // The tap on a day is the choice: it shows that day and puts the calendar away.
            .onChange(of: day) { _, picked in
                onPick(picked)
                dismiss()
            }
        }
        // Full height, as the opened event is: a half-height sheet makes the rows behind count as clipped.
        .presentationDetents([.large])
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 460)
        #endif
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
            Text("Now, \(now.formatted(.dateTime.hour().minute()))")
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
        // An event in several calendars: the card offers every copy Inglenook may change, as the
        // hand-made cards do, and still waits for this tap (rule 4).
        let copies = model.copies(of: item)
        // Read live: whether the event repeats, and so whether to ask this one or this and later ones.
        let spans = model.spans(for: item)
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                if showsWaitingLabel {
                    WaitingForYouLabel().font(.subheadline.weight(.semibold))
                }
                Text(item.summary)
                if let line = ProposedCopies.line(copies) {
                    Text(line).font(.footnote).foregroundStyle(Brand.inkMuted)
                }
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
            // A repeating event: this and later ones is its own tap, and Confirm is only this one. A
            // change to how it repeats can only be for this and later ones, so Confirm is that.
            if spans.count > 1 {
                Button(role: deleting ? .destructive : nil) { confirmSpan(.futureEvents) } label: {
                    Text(EventSpan.futureEvents.title(deleting: deleting)).frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .buttonBorderShape(.capsule)
            }
            if spans.count > 1, copies.isEmpty {
                ConfirmSkipButtons(confirmTitle: LocalizedStringKey(EventSpan.thisEvent.title(deleting: deleting)),
                                   onConfirm: { confirmSpan(.thisEvent) }, onSkip: { model.skip(item) })
            } else if spans == [.futureEvents] {
                ConfirmSkipButtons(confirmTitle: LocalizedStringKey(EventSpan.futureEvents.title(deleting: deleting)),
                                   onConfirm: { confirmSpan(.futureEvents) }, onSkip: { model.skip(item) })
            } else if let lead = copies.first {
                Button(role: item.action.tool == "calendar.delete" ? .destructive : nil, action: confirmAll) {
                    Text(ProposedCopies.allTitle(item.action.tool, count: copies.count)).frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .buttonBorderShape(.capsule)
                ConfirmSkipButtons(confirmTitle: LocalizedStringKey(ProposedCopies.onlyTitle(item.action.tool, copy: lead)),
                                   onConfirm: confirm, onSkip: { model.skip(item) })
            } else {
                ConfirmSkipButtons(onConfirm: confirm, onSkip: { model.skip(item) })
            }
        }
        .padding(.vertical, 6)
        // The same choices as the buttons, each still the user's own tap.
        .swipeActions(allowsFullSwipe: false) {
            Button("Skip") { model.skip(item) }
        }
        .contextMenu {
            if spans.count > 1 {
                Button(EventSpan.futureEvents.title(deleting: deleting), systemImage: "checkmark.circle") { confirmSpan(.futureEvents) }
            }
            if spans == [.futureEvents] {
                Button(EventSpan.futureEvents.title(deleting: deleting), systemImage: "checkmark") { confirmSpan(.futureEvents) }
            } else if let lead = copies.first {
                Button(ProposedCopies.allTitle(item.action.tool, count: copies.count), systemImage: "checkmark.circle", action: confirmAll)
                Button(ProposedCopies.onlyTitle(item.action.tool, copy: lead), systemImage: "checkmark", action: confirm)
            } else if spans.count > 1 {
                Button(EventSpan.thisEvent.title(deleting: deleting), systemImage: "checkmark", action: confirm)
            } else {
                Button("Confirm", systemImage: "checkmark", action: confirm)
            }
            Button("Skip", systemImage: "xmark") { model.skip(item) }
        }
    }

    private var deleting: Bool { item.action.tool == "calendar.delete" }

    private func confirm() {
        confirmSpan(nil)
    }

    /// - Parameter span: the button tapped on a repeating event, or nil for the card's own Confirm.
    private func confirmSpan(_ span: EventSpan?) {
        Task {
            let result = await model.confirm(item, span: span)
            onResult(result.message, result.refused)
            // A lock, a garage door or the alarm still moving at home: how it ended follows.
            if let ended = await model.followHome(item.id) { onResult(ended.words, ended.failed) }
        }
    }

    private func confirmAll() {
        Task {
            let result = await model.confirmAllCopies(item)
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
