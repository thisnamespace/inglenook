import InglenookCore
import SwiftUI

// The home screen's own day (Michael, 29 Dec 2026: "I thought we were getting revamped home page"). It was
// the same grouped list as Settings. Now it is the date and the weather, the week, one event large, then
// what is left of the day, the to-dos, and a tile for each part of the house that has something in it.
// Drawn from what is on the device, with no brain (rule 12); nothing here is new to read, send or keep.
// Which parts are on it, and in what order, is `HomeLayout`, changed in `EditHomeView`.

/// Today on the stage, before anything is said and whenever you go back to it.
struct HomeDayView: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeDoor.self) private var door
    @Environment(\.dynamicTypeSize) private var typeSize
    let show: (StageView) -> Void
    @State private var viewing: FamilyEvent?
    @State private var problem: String?
    /// Its own width, not the window's: beside the conversation it has about three fifths of it.
    @State private var width: CGFloat = 0
    @State private var now = Date()

    private var calendarOn: Bool { model.vault.policy.allows(.read, on: .calendar) }
    private var isLarge: Bool { typeSize.isAccessibilitySize }
    /// Two columns, each still wider than a phone's.
    private var isWide: Bool { !isLarge && width >= 760 }

    var body: some View {
        let today = Calendar.current.startOfDay(for: now)
        let events = calendarOn ? WeekStrip.events(model.events, on: today, calendar: .current) : []
        let ahead = calendarOn ? HomeAhead(after: HomeDay(events, now: now), events: model.events, now: now, calendar: .current) : nil
        let _ = model.tickMoments
        let layout = model.vault.homeLayout
        let house = model.aroundTheHouse(now: now)
        let toDo = model.homeToDos(now: now)
        let rows = layout.toDoRows(toDo)
        let waiting = StageWaiting(pending: model.pending, rows: Set(rows.map { .reminder($0.id) }))
        let drawn = layout.drawn(with: model.homeHolds(house: house, now: now))
        let columns = layout.columns(drawn: drawn)
        let isTwo = isWide && !columns.right.isEmpty
        let home = HomeNow(layout: layout, drawn: drawn, today: today, events: events, ahead: ahead, toDo: toDo, rows: rows,
                           waiting: waiting, house: house)
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header(today, layout)
                always(layout, waiting)
                if isTwo {
                    blocks(columns.across, home)
                    HStack(alignment: .top, spacing: 20) {
                        VStack(spacing: 20) { blocks(columns.left, home) }
                            .frame(maxWidth: .infinity)
                        VStack(spacing: 20) { blocks(columns.right, home) }
                            .frame(maxWidth: .infinity)
                    }
                } else {
                    blocks(layout.blocks(drawn: drawn), home)
                }
                if model.weather(on: today) != nil { AppleWeatherLink().frame(maxWidth: .infinity) }
            }
            // Wider at the largest text, or seven days don't fit across it on an iPad.
            .frame(maxWidth: isTwo ? 1_100 : isLarge ? 900 : 640, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .fadesUnderHeader()
        .background(Brand.page.ignoresSafeArea())
        // Moves the countdown along, and what is on, while it is on screen.
        .task {
            now = Date()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                now = Date()
            }
        }
        .opensEvents($viewing)
        .stageProblem($problem)
        .undoesDeletedReminder()
        .undoesTick()
        .undoesRemovedPart()
        .refreshable { await model.refresh() }
    }

    /// What is worked out once for the whole screen, for each part to draw from.
    private struct HomeNow {
        let layout: HomeLayout
        let drawn: Set<HomePart>
        let today: Date
        let events: [FamilyEvent]
        let ahead: HomeAhead?
        /// Every to-do for today, and the ones with a row.
        let toDo: [FamilyReminder]
        let rows: [FamilyReminder]
        let waiting: StageWaiting
        let house: AroundTheHouse

        /// What is coming goes straight under a day with nothing more on, where it is the next thing on home.
        var comingFollowsToday: Bool {
            let shown = layout.shown
            guard let place = shown.firstIndex(of: .today), shown.indices.contains(place + 1) else { return false }
            return shown[place + 1] == .coming
        }
    }

    // MARK: The parts, in the order chosen

    private func blocks(_ blocks: [HomeBlock], _ home: HomeNow) -> some View {
        ForEach(blocks) { block in
            switch block {
            case .part(let part): self.part(part, home)
            case .asides:
                asides(shown: home.events + (home.layout.isShown(.coming) ? home.ahead?.events ?? [] : []))
            case .tiles(_, let tiles, headed: let headed): self.tiles(tiles, headed: headed, home)
            }
        }
    }

    @ViewBuilder private func part(_ part: HomePart, _ home: HomeNow) -> some View {
        switch part {
        case .week: if calendarOn { week }
        case .checkIns: HomeCards(part: .checkIns) { CheckInSection(open: checkIn) }
        case .today: day(home)
        case .coming:
            if !(home.comingFollowsToday && HomeDay(home.events, now: now).rest.isEmpty) { coming(home.ahead) }
        case .toDos: toDos(home)
        case .visitors: HomeCards(part: .visitors) { VisitCardSection() }
        case .house: if !model.houseNow(now: now).isEmpty { HouseCard(now: now).homeMenu(.house) }
        case .aims: if !model.aimsShowing(now: now).isEmpty || model.hasStepsFromOthers(now: now) { HomeAimsCard().homeMenu(.aims) }
        case .movement: if model.stepsOn || model.standingOn { HomeMovementCard().homeMenu(.movement) }
        case .support: hardDay
        // Each is drawn with the tiles beside it.
        case .meals, .shopping, .bills, .money, .chores, .daysOut, .collections, .gifts: EmptyView()
        }
    }

    /// What shows whatever is taken off home, straight under the date (`HomeLayout.alwaysShown`).
    @ViewBuilder private func always(_ layout: HomeLayout, _ waiting: StageWaiting) -> some View {
        HomeCards {
            SaveProblemSection()
            HiddenCalendarsNote()
            SetupSection()
            TaskTimerSection(onError: { problem = $0 })
        }
        HomeWaitingCard(items: waiting.onTop)
        HomeCards {
            if !layout.isShown(.checkIns) { CheckInSection(open: checkIn, only: model.checkInsAskingNow) }
            if !layout.isShown(.visitors) { VisitCardSection(warningsOnly: true) }
            SkillResultsSection()
            MailFoundSection()
            DaysThatMatterSection()
        }
    }

    /// `CheckInSection` opens a check-in through a binding, as Today's own sheet does.
    private var checkIn: Binding<CheckIn?> {
        Binding(get: { nil }, set: { checkIn in checkIn.map { door.sheet = .checkIn($0) } })
    }

    // MARK: The top

    private func header(_ today: Date, _ arranged: HomeLayout) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            let layout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
            layout {
                VStack(alignment: .leading, spacing: 0) {
                    Text(today.formatted(.dateTime.weekday(.wide)))
                        .font(BrandLook.shared.display(.largeTitle, weight: .bold))
                        .foregroundStyle(Color.primary)
                    Text(today.formatted(.dateTime.day().month(.wide)))
                        .font(.title3)
                        .foregroundStyle(Brand.inkMuted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                WeatherLine(day: today).font(.title3.weight(.semibold))
            }
            summary(arranged)
        }
        .contentShape(Rectangle())
        .homeMenu(nil)
    }

    /// Today's line, as at the top of Today, each part showing what it names on the stage. It leaves out
    /// what is off home.
    @ViewBuilder private func summary(_ arranged: HomeLayout) -> some View {
        let saysEvents = calendarOn && arranged.isShown(.today)
        let parts = TodaySummary.parts(day: now, now: now,
                                       events: saysEvents ? model.events : [], clashes: saysEvents ? model.clashes : [],
                                       reminders: arranged.isShown(.toDos) ? model.reminders : [],
                                       needs: saysEvents ? EventNeeds.needs(on: now, events: model.events, facts: model.vault.memory,
                                                                            people: model.vault.people, calendar: .current) : [],
                                       dinner: arranged.isShown(.meals)
                                           ? model.meals.plan.meal(on: MealDay.stamp(now, calendar: .current), at: .dinner)?.dishes.first?.title : nil,
                                       bills: arranged.isShown(.bills) ? model.billsComingUp : [], calendar: .current,
                                       time: { $0.formatted(.dateTime.hour().minute()) })
        if !parts.isEmpty {
            TodaySummaryLine(parts: parts) { target in
                switch target {
                case .events, .due: show(.day(MealDay.stamp(now, calendar: .current)))
                case .event(let id): viewing = model.events.first { $0.id == id }
                case .overdue: show(.toDos)
                case .meals: show(.meals)
                case .bills: show(.bills)
                }
            }
        }
    }

    private var week: some View {
        WeekStripView(days: WeekStrip.days(from: now, calendar: .current), selected: Calendar.current.startOfDay(for: now), now: now,
                      count: { WeekStrip.events(model.events, on: $0, calendar: .current).count },
                      onSelect: { show(.day(MealDay.stamp($0, calendar: .current))) },
                      onMove: { weeks in show(.day(MealDay.stamp(WeekStrip.moved(now, weeks: weeks, calendar: .current), calendar: .current))) })
            .padding(.vertical, 4)
            .homeCard(padding: 4)
            .homeMenu(.week)
    }

    // MARK: The day

    @ViewBuilder private func day(_ home: HomeNow) -> some View {
        let day = HomeDay(home.events, now: now)
        if !calendarOn {
            VStack(alignment: .leading, spacing: 12) { SourceOffRows(id: .calendar, brief: true) }.homeCard().homeMenu(.today)
        } else if model.systemRefusesCalendars {
            VStack(alignment: .leading, spacing: 12) { SystemRefusedRows(id: .calendar, chooseAgain: false) }.homeCard().homeMenu(.today)
        } else {
            if let main = day.main {
                HomeMainEvent(event: main, isOn: day.mainIsOn, now: now) { viewing = main }.homeMenu(.today)
            } else {
                HStack(spacing: 14) {
                    Image(systemName: "leaf").font(.title2).foregroundStyle(Brand.tileInk).accessibilityHidden(true)
                    Text(home.events.isEmpty ? "Nothing on today" : "Nothing else on today")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Color.primary)
                }
                .homeCard(padding: 18, fill: Brand.tileWash)
                .accessibilityElement(children: .combine)
                .homeMenu(.today)
            }
            // Straight under a day that is over. With something all day still on, after that.
            if day.rest.isEmpty, home.comingFollowsToday { coming(home.ahead) }
            if !day.rest.isEmpty || day.earlier > 0 {
                HomeSection(day.main == nil ? "Today" : "Also today") {
                    ForEach(day.rest) { event in
                        if event.id != day.rest.first?.id { Divider() }
                        StageEventLine(event: event, day: home.today, now: now, countsDown: false) { viewing = event }.padding(.vertical, 6)
                    }
                    if day.earlier > 0 {
                        if !day.rest.isEmpty { Divider() }
                        Button { show(.day(MealDay.stamp(now, calendar: .current))) } label: {
                            Text("\(day.earlier) earlier")
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                            .font(.subheadline)
                            .accessibilityHint("Shows the whole day")
                    }
                }
                .homeMenu(.today)
            }
        }
    }

    /// Tomorrow, or the next thing this week, once today has nothing more to look at.
    @ViewBuilder private func coming(_ ahead: HomeAhead?) -> some View {
        if let ahead {
            HomeSection(ahead.kind == .tomorrow ? "Tomorrow" : "Coming up",
                        more: ahead.kind == .tomorrow && ahead.total > ahead.events.count ? "All \(ahead.total)" : nil) {
                show(.day(MealDay.stamp(ahead.day, calendar: .current)))
            } content: {
                if ahead.kind == .comingUp {
                    // The rows give a time and no day, which could be any this week.
                    Text(ahead.day.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Brand.tileInk)
                }
                ForEach(ahead.events) { event in
                    if event.id != ahead.events.first?.id { Divider() }
                    StageEventLine(event: event, day: ahead.day, now: now, countsDown: false) { viewing = event }.padding(.vertical, 6)
                }
            }
            .homeMenu(.coming)
        }
    }

    // MARK: To do

    @ViewBuilder private func toDos(_ home: HomeNow) -> some View {
        if !home.rows.isEmpty {
            HomeSection("To do", more: home.toDo.count > home.rows.count ? "All \(home.toDo.count)" : "All") {
                show(.toDos)
            } content: {
                ForEach(home.rows) { reminder in
                    if reminder.id != home.rows.first?.id { Divider() }
                    ReminderRow(reminder: reminder, onEdit: { door.sheet = .reminder(ReminderSeed(existing: reminder)) },
                                onError: { problem = $0 }).padding(.vertical, 6)
                    StageRowWaiting(items: home.waiting.under(.reminder(reminder.id)))
                }
            }
            .homeMenu(.toDos)
        }
    }

    // MARK: Asked now and then

    /// What Today asks or offers once in a while.
    /// - Parameter shown: the events with rows above, which say their own clashes.
    @ViewBuilder private func asides(shown: [FamilyEvent]) -> some View {
        let elsewhere = calendarOn ? WeekStrip.clashesElsewhere(model.clashes, shown: shown) : []
        HomeCards {
            if !elsewhere.isEmpty {
                Section {
                    ForEach(elsewhere) { clash in
                        Label {
                            Text("\(clash.person): \(clash.first.title) overlaps \(clash.second.title), \(clash.second.start, format: .dateTime.weekday(.wide).hour().minute())")
                        } icon: {
                            Image(systemName: "exclamationmark.triangle").foregroundStyle(Brand.ember)
                        }
                    }
                } header: {
                    SectionHeader("Clashes on other days")
                }
                .lookRows()
            }
            AfterDinnerSection()
            HowWasItSection()
            GiftPromptSection()
            FirstsHomeSection(now: now)
            NextWeekHomeSection(now: now)
            StatementReminderSection()
            if !model.extraSupport.asked { ExtraSupportQuestion() }
        }
    }

    /// The two buttons for a hard day, at the end: they are there when wanted, and the day comes first.
    @ViewBuilder private var hardDay: some View {
        let sits = model.extraSupport.has(.sitWithMe)
        let rough = model.extraSupport.has(.roughDay) && !model.roughDayProposal(now: now).isEmpty
        if sits || rough {
            let layout = isLarge ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                if sits {
                    Button { door.sheet = .sitWithMe } label: {
                        Text("Sit with me").foregroundStyle(Color.primary).frame(maxWidth: .infinity)
                    }
                    .accessibilityHint("A timed session for one task, with Inglenook counting down beside you")
                }
                if rough {
                    Button { door.sheet = .roughDay(model.roughDayProposal()) } label: {
                        Text("Rough day?").foregroundStyle(Color.primary).frame(maxWidth: .infinity)
                    }
                    .accessibilityHint("Moves what can wait to tomorrow")
                }
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .homeMenu(.support)
        }
    }

    // MARK: Around the house

    /// The tiles with nothing between them. One group has the heading, and has it still with no tile left.
    private func tiles(_ tiles: [HomePart], headed: Bool, _ home: HomeNow) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // All beside the heading, as To do has: as a card among the rest, "More" looked like one of
            // them (Michael, 29 Dec 2026).
            if headed {
                HStack(spacing: 12) {
                    Text("Around the house").homeHeading()
                    NavigationLink {
                        AroundTheHouseMoreView(features: HouseFeature.allCases, openDaysOut: { door.sheet = .daysOut })
                    } label: {
                        Text("All").homeHeadingButton()
                    }
                    .accessibilityLabel("All, Around the house")
                    .accessibilityHint("Lists each part, with what it is for")
                }
            }
            if tiles.contains(.meals), model.offersDinnerTonight { WhatToEatButton { door.sheet = .whatToEat }.padding(.bottom, 12) }
            HomeTileLayout(oneToARow: isLarge) {
                ForEach(tiles) { part in
                    if let feature = part.feature {
                        let row = home.house.rows.first { $0.feature == feature }
                        // One kept on home with nothing in it says what a tap does.
                        tile(feature, value: row?.value, hint: row == nil && home.layout.isPinned(part) ? feature.firstTap : nil)
                            .homeMenu(part)
                    }
                }
            }
        }
    }

    /// Meals, the shopping list and bills take the stage, as asking about them does. The rest open their own screen.
    @ViewBuilder private func tile(_ feature: HouseFeature, value: String?, hint: String?) -> some View {
        // One collection is shown as itself, and opens itself. "Collections, 1" was a count of one.
        let all = model.vault.collections.collections
        let only = feature == .collections && all.count == 1 ? all.first : nil
        let label = HomeTile(title: only?.name ?? (feature == .meals && value != nil ? "Tonight" : feature.title),
                             systemImage: feature.systemImage, value: only?.shortCount ?? value, hint: hint,
                             collection: feature == .collections ? shelf : nil)
        Group {
            switch feature {
            case .meals: Button { show(.meals) } label: { label }
            case .shopping: Button { show(.shoppingList) } label: { label }
            case .bills: Button { show(.bills) } label: { label }
            case .daysOut: Button { door.sheet = .daysOut } label: { label }
            case .money, .chores, .collections, .gifts:
                NavigationLink {
                    if let only { CollectionView(collectionID: only.id) } else { feature.destination }
                } label: { label }
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("home-tile-\(feature.rawValue)")
    }

    /// The collection whose pictures stand for them all: the first with a picture. With none, the tile
    /// has its symbol, as the others do.
    private var shelf: ItemCollection? {
        model.vault.collections.collections.first { $0.items.contains { $0.picture != nil } }
    }
}

// MARK: Parts

extension View {
    /// The raised card the home screen's parts sit on.
    func homeCard(padding: CGFloat = 16, fill: Color = Surface.card) -> some View {
        self
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(fill, in: .rect(cornerRadius: 20))
    }
}

/// A headed card of rows, with a way to all of them beside the heading.
private struct HomeSection<Content: View>: View {
    let title: String
    let more: String?
    let open: () -> Void
    let content: Content

    init(_ title: String, more: String? = nil, open: @escaping () -> Void = {}, @ViewBuilder content: () -> Content) {
        self.title = title
        self.more = more
        self.open = open
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Text(title).homeHeading()
                if let more {
                    Button(action: open) { Text(more).homeHeadingButton() }
                        .accessibilityLabel("\(more), \(title)")
                }
            }
            VStack(alignment: .leading, spacing: 4) { content }
                .homeCard(padding: 14)
        }
    }
}

/// What is on now, or next, as the largest thing on the screen.
private struct HomeMainEvent: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let event: FamilyEvent
    let isOn: Bool
    let now: Date
    let open: () -> Void

    private var when: String {
        let start = event.start.formatted(.dateTime.hour().minute()), end = event.end.formatted(.dateTime.hour().minute())
        return isOn ? "Until \(end)" : "\(start) to \(end)"
    }

    private var countdown: String? {
        isOn ? DayTimeline.remaining(event, now: now) : DayTimeline.countdown(event, now: now, calendar: .current)
    }

    private var place: String? {
        let text = event.location?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? nil : text
    }

    var body: some View {
        Button(action: open) {
            HStack(alignment: .top, spacing: 14) {
                if !typeSize.isAccessibilitySize, !model.vault.people.isEmpty {
                    PersonAvatar(person: event.person, slot: EventRowStyle.colourSlot(for: event.person, among: model.vault.people))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text([isOn ? "On now" : "Next", countdown].compactMap { $0 }.joined(separator: ", "))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Brand.tileInk)
                    Text(event.title).font(.title2.bold()).foregroundStyle(Color.primary)
                    Text(model.vault.people.isEmpty ? when : "\(when), \(EventRowStyle.names(for: event))")
                        .foregroundStyle(Color.primary)
                    if let place { Text(place).font(.subheadline).foregroundStyle(Color.primary) }
                    if let clash = EventRowStyle.clashLine(for: event, in: model.clashes) {
                        Label(clash, systemImage: "exclamationmark.triangle").font(.subheadline.weight(.semibold)).foregroundStyle(Brand.emberInk)
                    }
                    // As the other rows say it (`DayEventLine`).
                    if let leave = model.leaveBy(for: event).map({ LeaveByPlanner.label($0, calendar: .current) }) {
                        Label(leave, systemImage: "figure.walk.departure").font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary)
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .homeCard(padding: 18, fill: Brand.tileWash)
            .contentShape(.rect(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens it")
        .accessibilityIdentifier("home-main-event")
    }
}

/// The changes waiting for a tap with no row of their own on show. It stays for the outcome of the last.
private struct HomeWaitingCard: View {
    let items: [AppModel.PendingAction]
    @State private var feedback: ConfirmFeedback?
    @State private var outcome: String?

    var body: some View {
        Group {
            if !items.isEmpty || outcome != nil {
                VStack(alignment: .leading, spacing: 10) {
                    WaitingForYouLabel().font(.headline).foregroundStyle(Color.primary).accessibilityAddTraits(.isHeader)
                    if let outcome { Label(outcome, systemImage: "checkmark.circle") }
                    ForEach(items) { item in
                        if item.id != items.first?.id { Divider() }
                        StagePendingRow(item: item, onResult: { message, refused in
                            feedback = ConfirmFeedback(refused: refused)
                            outcome = message
                        })
                    }
                }
                .homeCard()
                .homeMenu(nil)
            }
        }
        .sensoryFeedback(trigger: feedback) { _, feedback in feedback.map { $0.refused ? .warning : .success } }
    }
}

/// The tiles in Around the house: as many to a row as fit, and one alone, or a last one left over, the
/// full width (`HomeTiles`). A layout and not rows of views, so a tile keeps its identity as others come
/// and go, and a screen opened from it stays open.
private struct HomeTileLayout: Layout {
    /// At the largest text sizes.
    let oneToARow: Bool
    private let spacing: CGFloat = 12
    /// A width to try when none is offered, about an iPhone's.
    private let usual: CGFloat = 360

    /// Each tile's place, and how tall they are together.
    private func places(_ total: CGFloat, _ subviews: Subviews) -> (frames: [CGRect], height: CGFloat) {
        let columns = oneToARow ? 1 : HomeTiles.columns(width: total, minimum: 150, spacing: spacing)
        var frames: [CGRect] = [], y: CGFloat = 0
        for tiles in HomeTiles.rows(subviews.count, columns: columns) {
            let width = CGFloat(HomeTiles.width(inRowOf: tiles, columns: columns, total: total, spacing: spacing))
            let first = frames.count
            let height = subviews[first..<(first + tiles)]
                .map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }.max() ?? 0
            for place in 0..<tiles {
                frames.append(CGRect(x: CGFloat(place) * (width + spacing), y: y, width: width, height: height))
            }
            y += height + spacing
        }
        return (frames, max(0, y - spacing))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let offered = proposal.width ?? usual
        let width = offered.isFinite ? offered : usual
        return CGSize(width: width, height: places(width, subviews).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, places(bounds.width, subviews).frames) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), anchor: .topLeading,
                          proposal: ProposedViewSize(width: frame.width, height: nil))
        }
    }
}

/// One part of the house: what it is, and the one thing worth knowing about it now.
private struct HomeTile: View {
    let title: String
    let systemImage: String
    let value: String?
    /// What a tap does, on one kept on home with nothing in it.
    var hint: String?
    /// Collections show their own pictures in place of a symbol.
    var collection: ItemCollection?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let collection {
                // No wider than a tile beside another: across the whole screen it was half of it.
                CollectionCover(collection: collection, corner: 12, longestSide: 400).frame(maxWidth: 260)
            } else {
                Image(systemName: systemImage)
                    .font(.title3)
                    .foregroundStyle(Brand.tileInk)
                    .frame(width: 40, height: 40)
                    .background(Brand.tileWash, in: .rect(cornerRadius: 12))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(value == nil ? .headline : .subheadline).foregroundStyle(value == nil ? Color.primary : Brand.inkMuted)
                if let value { Text(value).font(.headline).foregroundStyle(Color.primary) }
                if let hint { Text(hint).font(.subheadline).foregroundStyle(Brand.inkMuted) }
            }
            .multilineTextAlignment(.leading)
        }
        .homeCard(padding: 14)
        .contentShape(.rect(cornerRadius: 20))
        .accessibilityElement(children: .combine)
    }
}
