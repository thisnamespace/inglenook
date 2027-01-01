import InglenookCore
import SwiftUI

/// Everyone, in Calendar: the family's day at a glance, in one column on an iPhone and two on an iPad or a
/// Mac. It answers in the order a family asks: what is on now and what comes next, then the day as one list
/// in time order for everyone, tomorrow under it, and beside them the day's meals and each person's stars,
/// next thing and reminders. It opens on today and shows any other day from the strip, and a tap opens an event or a
/// reminder, as in Day and Week. The Board as a screen on a wall is `DockedBoardView`, set up in Settings, Screens.
/// The layout is worked out by `BoardDay`: plain code, no brain (rule 12), from sources read live.
struct EveryoneView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openTab) private var openTab
    /// The day Calendar has on show, kept between Day, Week and Everyone. Nil for today.
    @Binding var chosenDay: Date?
    /// The events of the week on show and the day after it, when the day isn't today: read live, and dropped as it goes.
    @State private var otherEvents: [FamilyEvent] = []
    @State private var viewing: FamilyEvent?
    @State private var editingReminder: ReminderSeed?
    @State private var problem: String?
    @State private var pageWidth: CGFloat = 0
    @State private var sharing: ShareTarget?
    @Environment(\.horizontalSizeClass) private var widthClass
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Whose day the share sheet opens on. Nil inside is Everyone.
    struct ShareTarget: Identifiable {
        let person: String?
        var id: String { person ?? "" }
    }

    private var calendarOn: Bool { model.vault.policy.grant(for: .calendar).access >= .read }
    /// The day on show. With Calendars off there is no strip to come back with, so it is today.
    private func shown(_ now: Date) -> Date { WeekStrip.selected(calendarOn ? chosenDay : nil, now: now, calendar: .current) }
    private func isToday(_ now: Date) -> Bool { Calendar.current.isDate(shown(now), inSameDayAs: now) }
    /// Never an event marked Only me: this is for the whole room.
    private func events(_ now: Date) -> [FamilyEvent] {
        guard calendarOn else { return [] }
        return isToday(now) ? model.eventsForOthers : otherEvents
    }
    /// Every event of the week on show, for the marks on its days.
    private func weekEvents(_ now: Date) -> [FamilyEvent] {
        let shown = events(now), ids = Set(shown.map(\.id))
        return calendarOn && isToday(now) ? otherEvents.filter { !ids.contains($0.id) } + shown : shown
    }
    private func clashes(_ now: Date) -> [Clash] {
        isToday(now) ? model.clashesForOthers : ClashDetector.clashes(in: otherEvents)
    }
    private var margin: CGFloat { widthClass == .compact ? 16 : 24 }
    /// The day on the left with meals and people beside it, once there is room for both. At the
    /// largest text sizes everything is one column, so no title is squeezed.
    private var twoColumns: Bool { pageWidth >= 760 && !typeSize.isAccessibilitySize }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // Each minute: the clock, what is on now and the countdown to what is next.
                TimelineView(.everyMinute) { context in
                    page(now: context.date)
                }
                // The other tabs' margin on an iPhone, and more room on an iPad or a Mac.
                .padding(margin)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { pageWidth = $0 }
            .refreshable { await model.refresh() }
            .sheet(item: $sharing) { DayShareSheet(person: $0.person).talksInFront() }
            .sheet(item: $editingReminder) { seed in ReminderEditorView(seed: seed).talksInFront() }
            .opensEvents($viewing, clashes: clashes(Date()))
            .stageProblem($problem)
            .onChange(of: chosenDay, initial: true) { load() }
            .onChange(of: model.calendarReads) { load() }
            // As Inglenook locks, another day goes from memory with the rest.
            .onChange(of: model.state == .unlocked) { load() }
            #if DEBUG
            // A screenshot of a part below the fold: "-InglenookBoardShow people" beside the seed.
            .task {
                guard let part = BoardSeed.partToShow, part != "week" else { return }
                try? await Task.sleep(for: .seconds(1))
                proxy.scrollTo(part, anchor: .top)
            }
            #endif
        }
    }

    private func load() {
        let now = Date(), days = WeekStrip.week(showing: shown(now), now: now, calendar: .current)
        guard calendarOn, let first = days.first, let after = Calendar.current.date(byAdding: .day, value: days.count + 1, to: first) else { return otherEvents = [] }
        // Of this week on today, only the days gone: the rest are held already.
        let end = isToday(now) ? Calendar.current.startOfDay(for: now) : after
        otherEvents = first < end ? model.eventsForOthers(from: first, to: end) : []
    }

    private func page(now: Date) -> some View {
        let shown = self.shown(now), isToday = self.isToday(now), events = self.events(now)
        // One just ticked off keeps its place, struck through, until its Undo is over.
        let open = model.remindersForOthers
        // Another day is built from its start, so the whole of it is there.
        let day = BoardDay.build(now: isToday ? now : shown, events: events,
                                 reminders: isToday ? open : WeekStrip.reminders(open, on: shown, calendar: .current),
                                 people: model.vault.everyone, calendar: .current)
        let meals = model.meals.lines(on: MealDay.stamp(shown, calendar: .current), for: nil, people: model.mealPeople)
        let weekEvents = self.weekEvents(now)
        return VStack(alignment: .leading, spacing: 24) {
            header(now)
            if calendarOn {
                WeekStripView(days: WeekStrip.week(showing: shown, now: now, calendar: .current), selected: shown, now: now,
                              count: { WeekStrip.events(weekEvents, on: $0, calendar: .current).count },
                              onSelect: { chosenDay = WeekStrip.kept($0, now: now, calendar: .current) },
                              onMove: { chosenDay = WeekStrip.kept(WeekStrip.moved(shown, weeks: $0, calendar: .current), now: now, calendar: .current) })
                    .frame(maxWidth: 672)
            }
            weather(shown)
            if isToday { AimsLine(now: now) }
            if twoColumns {
                HStack(alignment: .top, spacing: 24) {
                    VStack(alignment: .leading, spacing: 24) { dayColumn(day, now: now) }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if !meals.isEmpty || !day.people.isEmpty || !model.billsForBoard.isEmpty {
                        VStack(alignment: .leading, spacing: 24) { sideColumn(day, meals: meals, now: now) }
                            .frame(width: min(360, pageWidth * 0.38), alignment: .leading)
                    }
                }
            } else {
                dayColumn(day, now: now)
                sideColumn(day, meals: meals, now: now)
            }
        }
    }

    private func header(_ now: Date) -> some View {
        let shown = self.shown(now)
        return VStack(alignment: .leading, spacing: 4) {
            // The title style, so even "Wednesday 30 December" is one line at the default text size
            // (design pass, Round 2 item 4); it wraps at larger sizes. A large title where it fits,
            // through ViewThatFits, was reported clipped by the audit as the text size stepped.
            Text(shown.asHeading(now: now))
                .font(BrandLook.shared.display(.title, weight: .bold))
                .accessibilityIdentifier("board.date")
            if isToday(now) {
                Text(now, format: .dateTime.hour().minute())
                    .font(.title2.monospacedDigit())
                    .foregroundStyle(Brand.inkMuted)
                    .accessibilityIdentifier("board.time")
            }
            if let weekName = model.weekName(on: shown) {
                Text(weekName)
                    .font(.title3)
                    .foregroundStyle(Brand.inkMuted)
                    .accessibilityIdentifier("board.weekName")
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// The day's weather, under the date. At the accessibility sizes the link goes under the
    /// forecast, not beside it in two narrow columns.
    @ViewBuilder private func weather(_ day: Date) -> some View {
        if model.weather(on: day) != nil {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(spacing: 16))
            layout {
                WeatherLine(day: day).font(.title3)
                AppleWeatherLink()
            }
        }
    }

    // MARK: The day

    @ViewBuilder private func dayColumn(_ day: BoardDay, now: Date) -> some View {
        if !calendarOn {
            // Never asked: the choice, here. Off by choice: it says so (`SwitchOnInPlace.swift`).
            SourceOffCard(id: .calendar)
        } else if model.systemRefusesCalendars {
            // Not read is not free: say so, and never "Nothing on today or tomorrow".
            VStack(alignment: .leading, spacing: 16) {
                SystemRefusedRows(id: .calendar, chooseAgain: false)
            }
            .boardCard()
        } else if !day.hasEvents {
            EmptyState(title: isToday(now) ? "Nothing on today or tomorrow" : "Nothing on this day or the one after", systemImage: "sun.max",
                       message: "Enjoy it.")
        } else if !isToday(now) {
            if !day.today.isEmpty {
                BoardSection(name(of: shown(now), now: now)) { timeline(day.today, on: shown(now), now: now) }.id("today")
            }
            if !day.tomorrow.isEmpty {
                BoardSection(name(of: dayAfter(now), now: now)) { timeline(day.tomorrow, on: dayAfter(now), now: now) }.id("tomorrow")
            }
        } else {
            if !day.onNow.isEmpty || !day.next.isEmpty { nowAndNext(day, now: now) }
            // A clash is said once (item v of the 24 Dec review): on the lines of its events in
            // On now, Today and Tomorrow. Only one on a later day, which the Board doesn't list, is
            // summed up here.
            let later = WeekStrip.clashesElsewhere(model.clashesForOthers, shown: day.today + day.tomorrow, now: now)
            if !later.isEmpty { clashNotice(later) }
            // Without what is on now, which has just been said.
            if !day.restOfToday.isEmpty {
                BoardSection("Today") { timeline(day.restOfToday, on: shown(now), now: now) }.id("today")
            }
            if !day.tomorrow.isEmpty {
                BoardSection("Tomorrow") { timeline(day.tomorrow, on: dayAfter(now), now: now) }.id("tomorrow")
            }
        }
    }

    /// The day under the one on show.
    private func dayAfter(_ now: Date) -> Date { WeekStrip.start(after: shown(now), calendar: .current) }

    /// "Tomorrow", or "Saturday": the date itself is over the strip.
    private func name(of day: Date, now: Date) -> String {
        switch WeekStrip.relative(day, now: now, calendar: .current) {
        case .today: "Today"
        case .tomorrow: "Tomorrow"
        case .yesterday: "Yesterday"
        case .earlier, .later: day.formatted(.dateTime.weekday(.wide))
        }
    }

    private func clashNotice(_ clashes: [Clash]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label {
                Text("Clashes later this week")
            } icon: {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(Brand.ember)
            }
            .font(.title2.bold())
            ForEach(clashes) { clash in
                Text("\(clash.person): \(clash.first.title) overlaps \(clash.second.title), \(clash.second.start, format: .dateTime.weekday(.wide).hour().minute())")
                    .font(.title3)
            }
        }
        .accessibilityElement(children: .combine)
        .boardCard()
    }

    /// Two panels, side by side where both fit on a line each and one above the other where not.
    private func nowAndNext(_ day: BoardDay, now: Date) -> some View {
        let onNow = BoardPanel(heading: "On now", events: day.onNow, empty: "Nothing on now", now: now, showsEnd: true,
                               open: { viewing = $0 })
        let next = BoardPanel(heading: BoardDay.nextHeading(day.next, now: now, calendar: .current), events: day.next,
                              empty: "Nothing else today", now: now, showsEnd: false, open: { viewing = $0 })
        let stacked = VStack(alignment: .leading, spacing: 16) {
            onNow.boardCard()
            next.boardCard()
        }
        return Group {
            if typeSize.isAccessibilitySize {
                stacked
            } else {
                ViewThatFits(in: .horizontal) {
                    // Top-aligned and the same height, so the two read as one band.
                    HStack(alignment: .top, spacing: 16) {
                        onNow.frame(maxHeight: .infinity, alignment: .top).boardCard()
                        next.frame(maxHeight: .infinity, alignment: .top).boardCard()
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    stacked
                }
            }
        }
    }

    /// The day as one list for the whole family, in time order: the person's disc says whose.
    private func timeline(_ events: [FamilyEvent], on day: Date, now: Date) -> some View {
        let clashes = self.clashes(now)
        return VStack(alignment: .leading, spacing: 12) {
            ForEach(events) { event in
                if event.id != events.first?.id { Divider() }
                // Today's rows are the same line in the list's type. Never a clash with an event marked Only me.
                Button { viewing = event } label: {
                    DayEventLine(event: event, now: now, scale: .board, clashes: clashes,
                                 tomorrow: WeekStrip.relative(day, now: now, calendar: .current) == .tomorrow, day: day)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens it")
            }
        }
        .boardCard()
    }

    // MARK: Meals and people

    @ViewBuilder private func sideColumn(_ day: BoardDay, meals: [MealLine], now: Date) -> some View {
        if !meals.isEmpty {
            BoardSection("Meals") { mealsCard(meals) }.id("meals")
        }
        let due = isToday(now) ? model.billsForBoard : []
        if !due.isEmpty {
            BoardSection("Coming up") {
                VStack(alignment: .leading, spacing: 12) {
                    // No amounts: the Board is on show to anyone in the room.
                    ForEach(due) { line in Text(line.text).font(.title3) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .boardCard()
            }
            .id("bills")
        }
        if !day.people.isEmpty {
            BoardSection("People") {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(day.people) { person in
                        BoardPersonStrip(strip: person, day: shown(now), now: now, saysNothingOn: calendarOn && !model.systemRefusesCalendars,
                                         open: { viewing = $0 }, edit: { editingReminder = ReminderSeed(existing: $0) },
                                         openToDo: { openTab(.toDo) }, onError: { problem = $0 }) { sharing = ShareTarget(person: person.name) }
                            .boardCard()
                    }
                }
            }
            .id("people")
        }
    }

    /// Today's meals for the whole family: the Board is everyone's, so each dish says who it is for.
    private func mealsCard(_ meals: [MealLine]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(meals) { line in
                if line.id != meals.first?.id { Divider() }
                VStack(alignment: .leading, spacing: 2) {
                    Text(line.slot.label)
                        .font(.body)
                        .foregroundStyle(Brand.inkMuted)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(line.title).font(.title3)
                        if line.shared {
                            Image(systemName: "person.2.fill")
                                .accessibilityHidden(true)
                        }
                    }
                    if let with = line.with {
                        Text(with).font(.body).foregroundStyle(Brand.inkMuted)
                    }
                    if line.checkAllergies { AllergyMark() }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(line.spoken)
            }
        }
        .boardCard()
    }
}

/// A heading on the page with what belongs to it underneath, as a grouped list's section has.
struct BoardSection<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.title2.bold())
                .foregroundStyle(Color.primary)
                .accessibilityAddTraits(.isHeader)
            content
        }
    }
}

extension View {
    /// A card Inglenook draws: the grouped list's row colour, no border and no shadow.
    func boardCard() -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Surface.card, in: RoundedRectangle(cornerRadius: 16))
    }
}

/// What the Board says about one event, shared by its panels, its list and VoiceOver.
private struct BoardEventWords {
    let event: FamilyEvent
    let now: Date
    let clashes: [Clash]
    let leaveBy: [String: Date]

    var name: String { EventRowStyle.names(for: event) }
    /// Its time on the day it is next on: "Until 10:00" for one that began on an earlier day, never that day's start.
    var time: String {
        EventDayTime.on(max(now, event.start), for: event, calendar: .current)
            .words(range: false) { $0.formatted(.dateTime.hour().minute()) }
    }
    var clash: String? { EventRowStyle.clashLine(for: event, in: clashes) }
    /// What the Board shows: each other title cut at its first comma or about 24 characters.
    var shortClash: String? { EventRowStyle.shortClashLine(for: event, in: clashes) }
    var leave: String? { leaveBy[event.id].map { LeaveByPlanner.label($0, time: CheckInText.time) } }
    var isOnNow: Bool { !event.isAllDay && event.start <= now && event.end > now }

    /// "18:15, Dentist, Sam, Clashes with Piano, Leave by 17:50", with "Tomorrow" first on tomorrow's.
    /// Next leaves the clash out: the same event says it in the day's list below. On now says it, since what is on is
    /// said only there.
    func spoken(tomorrow: Bool = false, ends: Bool = false, saysClash: Bool = true) -> String {
        var parts = tomorrow ? ["Tomorrow"] : []
        parts.append(time)
        parts.append(event.title)
        parts.append(name)
        if ends { parts.append("until \(event.end.formatted(.dateTime.hour().minute()))") }
        if isOnNow, !ends { parts.append("On now") }
        if saysClash, let clash { parts.append(clash) }
        if let leave { parts.append(leave) }
        return parts.joined(separator: ", ")
    }
}

/// The clash and leave-by lines under an event's title, said in words.
private struct BoardEventNotes: View {
    let words: BoardEventWords
    /// False on Next, so a clash is said once on the Board: in the day's list.
    var saysClash = true

    var body: some View {
        if saysClash, let clash = words.clash {
            // Said in words; the colour and the symbol only support it.
            Label {
                // Short on the Board, whole for VoiceOver.
                Text(words.shortClash ?? clash).accessibilityLabel(clash)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
            }
            .font(.body)
            .foregroundStyle(Brand.emberInk)
        }
        if let leave = words.leave {
            Label(leave, systemImage: "figure.walk.departure")
                .font(.body.weight(.semibold))
        }
    }
}

/// On now, or Next: the few events a glance is for, in the Board's largest type.
private struct BoardPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let heading: String
    let events: [FamilyEvent]
    /// What it says with nothing to show.
    let empty: String
    let now: Date
    /// On now says when each ends, and any clash; Next says when each starts.
    let showsEnd: Bool
    let open: (FamilyEvent) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(heading)
                .font(.headline)
                .foregroundStyle(Brand.inkMuted)
                .accessibilityAddTraits(.isHeader)
            if events.isEmpty {
                Text(empty).font(.title3)
            }
            // Worked out once for the panel, not again for each event.
            let clashes = model.clashesForOthers, leaveBy = model.leaveByTimes
            ForEach(events) { event in
                let words = BoardEventWords(event: event, now: now, clashes: clashes, leaveBy: leaveBy)
                Button { open(event) } label: {
                    HStack(alignment: .top, spacing: 12) {
                        // At the largest text sizes the title has the room; the name is in words below.
                        if !typeSize.isAccessibilitySize {
                            PersonAvatar(person: event.person,
                                         slot: EventRowStyle.colourSlot(for: event.person, among: model.vault.people))
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(event.title).font(.title2.bold())
                            Text(showsEnd
                                 ? "\(words.name), until \(event.end.formatted(.dateTime.hour().minute()))"
                                 : "\(words.name), \(words.time)")
                                .font(.title3.monospacedDigit())
                                .foregroundStyle(Brand.inkMuted)
                            BoardEventNotes(words: words, saysClash: showsEnd)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(words.spoken(ends: showsEnd, saysClash: showsEnd))
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens it")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One family member: their stars, what they do next, what they still have to do, each to tick or open, and the
/// button that shares their day.
private struct BoardPersonStrip: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let strip: BoardDay.Person
    /// The day on show.
    let day: Date
    let now: Date
    /// False while the calendar isn't read: not read is not free.
    let saysNothingOn: Bool
    let open: (FamilyEvent) -> Void
    let edit: (FamilyReminder) -> Void
    let openToDo: () -> Void
    let onError: (String) -> Void
    let share: () -> Void

    private var name: String { EventRowStyle.name(for: strip.name) }

    private var isToday: Bool { Calendar.current.isDate(day, inSameDayAs: now) }

    /// "On now", "Next: 18:15", "Next: All day", or "Next: Tomorrow, 09:00". On another day "First: 18:15", or
    /// "First: Saturday, 09:00".
    private func when(_ event: FamilyEvent) -> String {
        let words = BoardEventWords(event: event, now: isToday ? now : day, clashes: [], leaveBy: [:])
        if isToday, words.isOnNow { return "On now" }
        let after = WeekStrip.start(after: day, calendar: .current)
        // One that began before the day is on it.
        let later = event.start < after ? "" : isToday ? "Tomorrow, " : after.formatted(.dateTime.weekday(.wide)) + ", "
        return (isToday ? "Next: " : "First: ") + later + words.time
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                // At the largest text sizes the name has the room, so a long one isn't split mid-word.
                if !typeSize.isAccessibilitySize {
                    PersonAvatar(person: strip.name,
                                 slot: EventRowStyle.colourSlot(for: strip.name, among: model.vault.people))
                }
                Text(name).font(.title2.bold())
                Spacer()
                // What it shares is today.
                if isToday {
                    Button(action: share) {
                        // At least 44 points each way, the smallest area the audit accepts for a tap.
                        Image(systemName: "square.and.arrow.up")
                            .font(.title3)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    #if os(iOS)
                    .hoverEffect()
                    #endif
                    .accessibilityLabel("Share \(name)'s day")
                }
            }
            if let stars = model.starLine(for: strip.name) {
                // The star is the system's symbol, as in Settings, Stars, not a text glyph.
                Text("\(Image(systemName: "star.fill")) \(stars)")
                    .font(.title3.weight(.semibold))
                    .accessibilityLabel("Stars: \(stars)")
                // Their own screen: chores to tick, and what the stars can be traded for.
                NavigationLink {
                    ChildChoresView(person: strip.name ?? "")
                } label: {
                    Text("Chores and rewards")
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("\(name)'s chores and rewards")
            }
            if let next = strip.next {
                Button { open(next) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(when(next))
                            .font(.body.monospacedDigit())
                            .foregroundStyle(Brand.inkMuted)
                        Text(next.title).font(.title3)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(when(next)), \(next.title)")
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens it")
            } else if strip.reminders.isEmpty, saysNothingOn {
                Text("Nothing on").foregroundStyle(Brand.inkMuted)
            }
            if !strip.reminders.isEmpty {
                // The same rows as Home's, close together: each has its own room to tap.
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(strip.reminders) { reminder in
                        HomeToDoRow(reminder: reminder, showsPerson: false, openToDo: openToDo, edit: { edit(reminder) }, offerWriting: openToDo,
                                    onError: onError)
                    }
                }
                .padding(.leading, -11)
            }
            if strip.moreReminders > 0 {
                Button(action: openToDo) {
                    Text("And \(strip.moreReminders) more in To do")
                        .font(.body)
                        .foregroundStyle(Brand.tileInk)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}
