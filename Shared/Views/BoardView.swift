import InglenookCore
import SwiftUI
#if os(iOS)
import UIKit
#endif

/// The family board, made for an iPad on the kitchen wall or a Mac window left open, and one
/// column on an iPhone. It answers a glance in the order a family asks: what is on now and what
/// comes next, then the day as one list in time order for everyone, tomorrow under it, and
/// beside them the day's meals and each person's stars, next thing and reminders.
/// The layout is worked out by `BoardDay`: plain code, no brain (rule 12), from sources read live.
struct BoardView: View {
    @Environment(AppModel.self) private var model
    @State private var keepAwake = false
    @State private var pageWidth: CGFloat = 0
    @State private var sharing: ShareTarget?
    /// The week in place of the day. Starts on the day each time: that is the glance the Board is for.
    @State private var showsWeek = false
    @Environment(\.horizontalSizeClass) private var widthClass
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Whose day the share sheet opens on. Nil inside is Everyone.
    struct ShareTarget: Identifiable {
        let person: String?
        var id: String { person ?? "" }
    }

    private var calendarOn: Bool { model.vault.policy.grant(for: .calendar).access >= .read }
    private var margin: CGFloat { widthClass == .compact ? 16 : 24 }
    /// The day on the left with meals and people beside it, once there is room for both. At the
    /// largest text sizes everything is one column, so no title is squeezed.
    private var twoColumns: Bool { pageWidth >= 760 && !typeSize.isAccessibilitySize }

    var body: some View {
        NavigationStack {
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
                .fadesUnderHeader()
                // The same ground as the lists on the other tabs, with the cards raised on it.
                .background(Surface.page)
                .navigationTitle("Board")
                .solidHeader()
                .settingsWithinReach()
                .asksFromHere()
                #if os(iOS)
                // The date below is the Board's headline, so the bar's own title stays small.
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    Toggle(isOn: $keepAwake) {
                        Label("Keep screen on", systemImage: keepAwake ? "sun.max.fill" : "sun.max")
                    }
                    .toggleStyle(.button)
                }
                // Held while the Board is on screen, and held again on coming back from another tab.
                .onChange(of: keepAwake) { _, on in ScreenAwake.board(keepOn: on, onScreen: true) }
                .onAppear { ScreenAwake.board(keepOn: keepAwake, onScreen: true) }
                .onDisappear { ScreenAwake.board(keepOn: keepAwake, onScreen: false) }
                #endif
                .offersDockedBoard()
                .refreshable { await model.refresh() }
                .sheet(item: $sharing) { DayShareSheet(person: $0.person).talksInFront() }
                #if DEBUG
                // A screenshot of a part below the fold: "-InglenookBoardShow people" beside the seed.
                .task {
                    guard let part = BoardSeed.partToShow else { return }
                    // "-InglenookBoardShow week" opens the week rather than scrolling.
                    if part == "week" { showsWeek = true; return }
                    try? await Task.sleep(for: .seconds(1))
                    proxy.scrollTo(part, anchor: .top)
                }
                #endif
            }
        }
    }

    private func page(now: Date) -> some View {
        let day = BoardDay.build(now: now, events: calendarOn ? model.eventsForOthers : [], reminders: model.remindersForOthers,
                                 people: model.vault.people, calendar: .current)
        let meals = model.meals.lines(on: MealDay.stamp(now, calendar: .current), for: nil, people: model.mealPeople)
        return VStack(alignment: .leading, spacing: 24) {
            header(now)
            if !showsWeek { weather(now) }
            if !showsWeek { AimsLine(now: now) }
            showControl
            if showsWeek {
                WeekBoardView(width: pageWidth, now: now)
            } else if twoColumns {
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
        VStack(alignment: .leading, spacing: 4) {
            // The title style, so even "Wednesday 30 December" is one line at the default text size
            // (design pass, Round 2 item 4); it wraps at larger sizes. A large title where it fits,
            // through ViewThatFits, was reported clipped by the audit as the text size stepped.
            Text(now, format: .dateTime.weekday(.wide).day().month(.wide))
                .font(BrandLook.shared.display(.title, weight: .bold))
                .accessibilityIdentifier("board.date")
            Text(now, format: .dateTime.hour().minute())
                .font(.title2.monospacedDigit())
                .foregroundStyle(Brand.inkMuted)
                .accessibilityIdentifier("board.time")
            if let weekName = model.weekName(on: now) {
                Text(weekName)
                    .font(.title3)
                    .foregroundStyle(Brand.inkMuted)
                    .accessibilityIdentifier("board.weekName")
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// Day or Week. A segmented control stays small while the text round it grows, so at the
    /// accessibility sizes it is two full-width buttons, the one on show ticked.
    @ViewBuilder private var showControl: some View {
        if typeSize.isAccessibilitySize {
            VStack(spacing: 8) {
                showButton("Day", week: false)
                showButton("Week", week: true)
            }
            .accessibilityIdentifier("board.show")
        } else {
            Picker("Show", selection: $showsWeek) {
                Text("Day").tag(false)
                Text("Week").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            // As wide as the cards under it.
            .frame(maxWidth: .infinity)
            .accessibilityIdentifier("board.show")
        }
    }

    private func showButton(_ title: String, week: Bool) -> some View {
        let shown = showsWeek == week
        return Button {
            showsWeek = week
        } label: {
            HStack {
                Text(title)
                Spacer(minLength: 8)
                Image(systemName: "checkmark")
                    .opacity(shown ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.bordered)
        .accessibilityLabel(title)
        .accessibilityAddTraits(shown ? .isSelected : [])
    }

    /// Today's weather, under the date. At the accessibility sizes the link goes under the
    /// forecast, not beside it in two narrow columns.
    @ViewBuilder private func weather(_ now: Date) -> some View {
        if model.weather(on: now) != nil {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(spacing: 16))
            layout {
                WeatherLine(day: now).font(.title3)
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
            EmptyState(title: "Nothing on today or tomorrow", systemImage: "sun.max", message: "Enjoy it.")
        } else {
            if !day.onNow.isEmpty || !day.next.isEmpty { nowAndNext(day, now: now) }
            // A clash is said once (item v of the 24 Dec review): on the lines of its events in
            // Today and Tomorrow below. Only one on a later day, which the Board doesn't list, is
            // summed up here.
            let later = WeekStrip.clashesElsewhere(model.clashesForOthers, shown: day.today + day.tomorrow, now: now)
            if !later.isEmpty { clashNotice(later) }
            if !day.today.isEmpty {
                BoardSection("Today") { timeline(day.today, now: now, tomorrow: false) }.id("today")
            }
            if !day.tomorrow.isEmpty {
                BoardSection("Tomorrow") { timeline(day.tomorrow, now: now, tomorrow: true) }.id("tomorrow")
            }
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
        let onNow = BoardPanel(heading: "On now", events: day.onNow, empty: "Nothing on now", now: now, showsEnd: true)
        let next = BoardPanel(heading: BoardDay.nextHeading(day.next, now: now, calendar: .current), events: day.next,
                              empty: "Nothing else today", now: now, showsEnd: false)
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
    private func timeline(_ events: [FamilyEvent], now: Date, tomorrow: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(events) { event in
                if event.id != events.first?.id { Divider() }
                BoardEventRow(event: event, now: now, tomorrow: tomorrow)
            }
        }
        .boardCard()
    }

    // MARK: Meals and people

    @ViewBuilder private func sideColumn(_ day: BoardDay, meals: [MealLine], now: Date) -> some View {
        if !meals.isEmpty {
            BoardSection("Meals") { mealsCard(meals) }.id("meals")
        }
        let due = model.billsForBoard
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
                        BoardPersonStrip(strip: person, now: now) { sharing = ShareTarget(person: person.name) }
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
    var leave: String? { leaveBy[event.id].map { LeaveByPlanner.label($0, calendar: .current) } }
    var isOnNow: Bool { !event.isAllDay && event.start <= now && event.end > now }

    /// "18:15, Dentist, Sam, Clashes with Piano, Leave by 17:50", with "Tomorrow" first on tomorrow's.
    /// On now and Next leave the clash out: the same event says it in the day's list below.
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
    /// False on On now and Next, so a clash is said once on the Board: in the day's list.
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
    /// On now says when each ends; Next says when each starts.
    let showsEnd: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(heading)
                .font(.headline)
                .foregroundStyle(Brand.inkMuted)
                .accessibilityAddTraits(.isHeader)
            if events.isEmpty {
                Text(empty).font(.title3)
            }
            ForEach(events) { event in
                let words = BoardEventWords(event: event, now: now, clashes: model.clashesForOthers, leaveBy: model.leaveByTimes)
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
                        BoardEventNotes(words: words, saysClash: false)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isStaticText)
                .accessibilityLabel(words.spoken(ends: showsEnd, saysClash: false))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One line of the day: the time, whose it is, and the title with anything to know under it.
/// Today's rows are the same line in the list's type (`DayEventLine`).
private struct BoardEventRow: View {
    @Environment(AppModel.self) private var model
    let event: FamilyEvent
    let now: Date
    let tomorrow: Bool

    /// Today or tomorrow, so an event over both shows each day's part of its time.
    private var day: Date {
        let today = Calendar.current.startOfDay(for: now)
        return tomorrow ? Calendar.current.date(byAdding: .day, value: 1, to: today) ?? today : today
    }

    var body: some View {
        // Never a clash with an event marked Only me: the Board is for the whole room.
        DayEventLine(event: event, now: now, scale: .board, clashes: model.clashesForOthers, tomorrow: tomorrow, day: day)
            .accessibilityAddTraits(.isStaticText)
    }
}

/// One family member: their stars, what they do next, what they still have to do, and the
/// button that shares their day. The Board only shows reminders: ticking is on To do.
private struct BoardPersonStrip: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let strip: BoardDay.Person
    let now: Date
    let share: () -> Void

    private var name: String { EventRowStyle.name(for: strip.name) }

    /// "On now", "Next: 18:15", "Next: All day", or "Next: Tomorrow, 09:00".
    private func when(_ event: FamilyEvent) -> String {
        let words = BoardEventWords(event: event, now: now, clashes: [], leaveBy: [:])
        if words.isOnNow { return "On now" }
        return "Next: " + (Calendar.current.isDate(event.start, inSameDayAs: now) ? words.time : "Tomorrow, \(words.time)")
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
                VStack(alignment: .leading, spacing: 2) {
                    Text(when(next))
                        .font(.body.monospacedDigit())
                        .foregroundStyle(Brand.inkMuted)
                    Text(next.title).font(.title3)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isStaticText)
                .accessibilityLabel("\(when(next)), \(next.title)")
            }
            ForEach(strip.reminders) { reminder in
                // The To do circle, as on To do.
                Label {
                    Text(reminder.title)
                } icon: {
                    Image(systemName: "circle").foregroundStyle(Brand.inkMuted)
                }
                .font(.title3)
            }
            if strip.moreReminders > 0 {
                Text("And \(strip.moreReminders) more on To do")
                    .font(.body)
                    .foregroundStyle(Brand.inkMuted)
            }
        }
    }
}
