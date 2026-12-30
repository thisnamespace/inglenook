import InglenookCore
import SwiftUI

// The home screen's own day (Michael, 29 Dec 2026: "I thought we were getting revamped home page"). It was
// the same grouped list as Settings. Now it is the date and the weather, the week, one event large, then
// what is left of the day, the to-dos, and a tile for each part of the house that has something in it.
// Drawn from what is on the device, with no brain (rule 12); nothing here is new to read, send or keep.
// Which parts are on it, and in what order, is `HomeLayout`, changed in `EditHomeView`.
// It shows the day and two other things at most, with the rest under one line that opens them in place, and
// less in the evening (30 Dec 2026). `HomeDeck` chooses, and `HomeCard.swift` says how a new card joins.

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
    /// Whether what waits under "more" is open.
    @State private var isOpen = HomeShot.startsOpen
    /// How Home stood when it was last drawn, so that what was just dealt with keeps its place.
    @State private var last: HomeDeck?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var calendarOn: Bool { model.vault.policy.allows(.read, on: .calendar) }
    private var isLarge: Bool { typeSize.isAccessibilitySize }
    /// Two columns, each still wider than a phone's.
    private var isWide: Bool { !isLarge && width >= 760 }

    var body: some View {
        let _ = model.tickMoments
        let home = arranged(after: last)
        // A column for the day and one for the things beside it. The rest, once open, has two of its own.
        let isTwo = isWide && !home.deck.day.isEmpty && !home.deck.below.isEmpty
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header(home)
                HomeCards { SaveProblemSection() }
                HomeWaitingCard(items: home.waiting.onTop)
                if home.deck.moment == .quiet {
                    HomeNightCard(night: HomeNight(events: canReadCalendar ? model.events : nil, now: now, calendar: .current)) { day in
                        show(.day(MealDay.stamp(day, calendar: .current)))
                    }
                }
                cards(home.deck.above, home)
                if isTwo {
                    HStack(alignment: .top, spacing: 20) {
                        VStack(spacing: 20) { day(home) }
                            .frame(maxWidth: .infinity)
                        VStack(spacing: 20) { cards(home.deck.below, home) }
                            .frame(maxWidth: .infinity)
                    }
                } else {
                    day(home)
                    cards(home.deck.below, home)
                }
                if isOpen || home.deck.moreCount > 0 { moreLine(home) }
                if isOpen { rest(home) }
                if home.deck.moment != .quiet, model.weather(on: home.today) != nil { AppleWeatherLink().frame(maxWidth: .infinity) }
            }
            // Wider at the largest text, or seven days don't fit across it on an iPad.
            .frame(maxWidth: isTwo || (isOpen && isWide) ? 1_100 : isLarge ? 900 : 640, alignment: .leading)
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
        // Come back to, it is worked out afresh. From then on what is dealt with keeps its place.
        .onAppear { last = arranged(after: nil).deck }
        .onChange(of: home.deck) { _, deck in last = deck }
        .opensEvents($viewing)
        .stageProblem($problem)
        .undoesDeletedReminder()
        .undoesTick()
        .undoesRemovedPart()
        .refreshable { await model.refresh() }
    }

    /// Not read is not free, so nothing is said of a day the calendar couldn't be read for.
    private var canReadCalendar: Bool { calendarOn && !model.systemRefusesCalendars }

    /// What is worked out once for the whole screen, for each part to draw from.
    private struct HomeNow {
        let layout: HomeLayout
        let held: AppModel.HomeToday
        let deck: HomeDeck
        /// The parts of Home drawn just now, over the line or under it.
        let drawn: Set<HomePart>
        let today: Date
        /// The to-dos with a row.
        let rows: [FamilyReminder]
        let waiting: StageWaiting

        var events: [FamilyEvent] { held.events }
        var ahead: HomeAhead? { held.ahead }
        /// Every to-do for today.
        var toDo: [FamilyReminder] { held.toDo }
        var house: AroundTheHouse { held.house }

        /// What is coming goes straight under a day with nothing more on, where it is the next thing on home.
        var comingFollowsToday: Bool {
            guard let place = deck.day.firstIndex(of: .today), deck.day.indices.contains(place + 1) else { return false }
            return deck.day[place + 1] == .coming
        }
    }

    private func arranged(after last: HomeDeck?) -> HomeNow {
        let held = model.homeToday(now: now), drawn = model.homeDrawn(held), layout = model.vault.homeLayout
        let rows = layout.toDoRows(held.toDo)
        // A change waiting under a to-do is said there, if its row is on show. Any other is over the day, and takes a place.
        func waiting(_ deck: HomeDeck) -> StageWaiting {
            let id = HomeCardID.part(.toDos)
            let isShown = deck.shown.contains(id) || (isOpen && deck.rest.contains(id))
            return StageWaiting(pending: model.pending, rows: isShown ? Set(rows.map { StagePlacement.Anchor.reminder($0.id) }) : [])
        }
        var deck = model.homeDeck(held, drawn: drawn, after: last)
        if !waiting(deck).onTop.isEmpty { deck = model.homeDeck(held, drawn: drawn, taken: 1, after: last) }
        let onShow = deck.day + (deck.shown + (isOpen ? deck.rest : [])).compactMap(\.homePart)
        return HomeNow(layout: layout, held: held, deck: deck, drawn: Set(onShow), today: Calendar.current.startOfDay(for: now), rows: rows,
                       waiting: waiting(deck))
    }

    // MARK: The day, the things beside it, and the rest

    /// The calendar's parts, in the order chosen, and a warm line where there is nothing beside them.
    @ViewBuilder private func day(_ home: HomeNow) -> some View {
        ForEach(home.deck.day) { part($0, home) }
        if home.deck.moment != .quiet, home.deck.shown.isEmpty, home.waiting.onTop.isEmpty {
            // On a day with a card for "Nothing on today", the line is in it.
            if !home.deck.day.contains(.today) {
                HomeRestCard(title: warmLine(home), line: nil).homeMenu(nil)
            } else if canReadCalendar, HomeDay(home.events, now: now).main != nil {
                Text(warmLine(home))
                    .foregroundStyle(Brand.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .accessibilityIdentifier("home-warm-line")
            }
        }
    }

    private func warmLine(_ home: HomeNow) -> String {
        HomeQuiet.line(hasEvents: !home.events.isEmpty, isOver: HomeDay(home.events, now: now).main == nil,
                       somethingWaits: home.deck.somethingWaits, moment: home.deck.moment)
    }

    private func cards(_ ids: [HomeCardID], _ home: HomeNow) -> some View {
        ForEach(ids) { id in
            switch id {
            case .part(let part): if part.isTile { tiles([part], headed: false, home) } else { self.part(part, home) }
            case .aside(let aside): self.aside(aside, home)
            }
        }
    }

    /// One quiet line for everything else, which opens it in place.
    private func moreLine(_ home: HomeNow) -> some View {
        Button {
            withAnimation(reduceMotion ? nil : .snappy) { isOpen.toggle() }
        } label: {
            HStack(spacing: 6) {
                Text(isOpen ? "Show less" : HomeDeck.moreLine(home.deck.moreCount, moment: home.deck.moment))
                Image(systemName: isOpen ? "chevron.up" : "chevron.down").font(.footnote.weight(.semibold)).accessibilityHidden(true)
            }
            .font(.subheadline)
            .foregroundStyle(Brand.inkMuted)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(isOpen ? "Puts the rest of Home away" : "Shows the rest of Home here")
        .accessibilityIdentifier("home-more-line")
    }

    /// Everything else, in Home's own order.
    @ViewBuilder private func rest(_ home: HomeNow) -> some View {
        let parts = Set(home.deck.rest.compactMap(\.homePart))
        let columns = home.layout.columns(drawn: parts)
        // The layout names every part on home. One that is over the line isn't drawn here as well.
        let here = home.layout.blocks(drawn: parts).filter { block in
            switch block {
            case .part(let part): parts.contains(part)
            case .asides: true
            case .tiles(_, let tiles, headed: _): home.deck.hasTiles || !tiles.isEmpty
            }
        }
        if isWide, home.deck.day.isEmpty, !columns.right.isEmpty {
            // Once it is quiet the day is in here too, with a column of its own.
            blocks(columns.across, home)
            twoColumns(columns.left, columns.right, home)
        } else if isWide {
            twoColumns(here.indices.filter { $0.isMultiple(of: 2) }.map { here[$0] }, here.indices.filter { !$0.isMultiple(of: 2) }.map { here[$0] }, home)
        } else {
            blocks(here, home)
        }
        undeclared
    }

    private func twoColumns(_ left: [HomeBlock], _ right: [HomeBlock], _ home: HomeNow) -> some View {
        HStack(alignment: .top, spacing: 20) {
            VStack(spacing: 20) { blocks(left, home) }
                .frame(maxWidth: .infinity)
            VStack(spacing: 20) { blocks(right, home) }
                .frame(maxWidth: .infinity)
        }
    }

    private func blocks(_ blocks: [HomeBlock], _ home: HomeNow) -> some View {
        ForEach(blocks) { block in
            switch block {
            case .part(let part): if home.deck.rest.contains(.part(part)) { self.part(part, home) }
            case .asides: cards(home.deck.rest.filter { $0.homePart == nil }, home)
            case .tiles(_, let tiles, headed: let headed): self.tiles(tiles, headed: headed, home)
            }
        }
    }

    /// Sections that don't say what they are worth yet, each drawing nothing when it has nothing. They wait at the end of
    /// the rest until they are a `HomeAside` (see `HomeCard.swift`).
    @ViewBuilder private var undeclared: some View {
        EmptyView()
    }

    @ViewBuilder private func part(_ part: HomePart, _ home: HomeNow) -> some View {
        switch part {
        case .week: if calendarOn { week }
        // Off home, only the ones asking now.
        case .checkIns:
            let isWhole = model.vault.homeLayout.isShown(.checkIns) && model.vault.whatIUse.uses(anyOf: part.areas)
            HomeCards(part: .checkIns) { CheckInSection(open: checkIn, only: isWhole ? nil : model.checkInsAskingNow) }
        case .today: today(home)
        case .coming:
            if !(home.comingFollowsToday && HomeDay(home.events, now: now).rest.isEmpty) { coming(home.ahead) }
        case .toDos: toDos(home)
        // An allergy is said before anything else about anyone who is coming.
        case .visitors: HomeCards(part: .visitors) { VisitCardSection(warningsOnly: model.visitWarning != nil || !model.vault.homeLayout.isShown(.visitors)) }
        case .house: if !model.houseNow(now: now).isEmpty { HouseCard(now: now).homeMenu(.house) }
        case .aims: if !model.aimsShowing(now: now).isEmpty || model.hasStepsFromOthers(now: now) { HomeAimsCard().homeMenu(.aims) }
        case .movement: if model.stepsOn || model.standingOn { HomeMovementCard().homeMenu(.movement) }
        case .support: hardDay
        // Each is drawn with the tiles beside it.
        case .meals, .shopping, .bills, .money, .chores, .daysOut, .collections, .gifts: EmptyView()
        }
    }

    /// What has no place of its own in Edit home. Each draws nothing once there is nothing in it.
    @ViewBuilder private func aside(_ aside: HomeAside, _ home: HomeNow) -> some View {
        switch aside {
        case .timer: HomeCards { TaskTimerSection(onError: { problem = $0 }) }
        case .sitter, .goodMorning, .covers, .visitTomorrow, .occasions: HomeCards { DaysThatMatterSection(only: aside) }
        case .packing: HomeCards { PackForTheDaySection() }
        case .whatIUse: HomeCards { WhatIUseHomeSection() }
        case .clashes: HomeCards { clashes(home) }
        case .skills: HomeCards { SkillResultsSection() }
        case .mailDates: HomeCards { MailFoundSection() }
        case .dinnerTonight: if model.offersDinnerTonight { WhatToEatButton { door.sheet = .whatToEat }.homeMenu(nil) }
        case .afterDinner: HomeCards { AfterDinnerSection() }
        case .outing: HomeCards { HowWasItSection(alone: true) }
        case .craft: HomeCards { HowWasTheCraftSection() }
        case .gifts: HomeCards { GiftPromptSection() }
        case .questions, .lookBack: HomeCards { FirstsHomeSection(now: now, only: aside) }
        case .nextWeek: HomeCards { NextWeekHomeSection(now: now) }
        case .statement: HomeCards { StatementReminderSection() }
        case .hiddenCalendars: HomeCards { HiddenCalendarsNote() }
        case .startHere: HomeCards { SetupSection() }
        case .extraSupport: HomeCards { if !model.extraSupport.asked { ExtraSupportQuestion() } }
        }
    }

    /// `CheckInSection` opens a check-in through a binding, as Today's own sheet does.
    private var checkIn: Binding<CheckIn?> {
        Binding(get: { nil }, set: { checkIn in checkIn.map { door.sheet = .checkIn($0) } })
    }

    // MARK: The top

    private func header(_ home: HomeNow) -> some View {
        let today = home.today
        return VStack(alignment: .leading, spacing: 6) {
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
                if home.deck.moment != .quiet { WeatherLine(day: today).font(.title3.weight(.semibold)) }
            }
            // By the evening most of what it counts is over.
            if home.deck.moment == .day { summary(home) }
        }
        .contentShape(Rectangle())
        .homeMenu(nil)
    }

    /// Today's line, as at the top of Today, each part showing what it names on the stage. It leaves out what is off
    /// home, what isn't in use, and what a card on show says already.
    @ViewBuilder private func summary(_ home: HomeNow) -> some View {
        let use = model.vault.whatIUse
        let has = { (part: HomePart) in home.layout.isShown(part) && use.uses(anyOf: part.areas) }
        let saysEvents = calendarOn && has(.today)
        let said = TodaySummary.parts(day: now, now: now,
                                      events: saysEvents ? model.events : [], clashes: saysEvents ? model.clashes : [],
                                      reminders: has(.toDos) ? model.reminders : [],
                                      needs: saysEvents ? EventNeeds.needs(on: now, events: model.events, facts: model.vault.memory,
                                                                           people: model.vault.people, calendar: .current) : [],
                                      dinner: has(.meals)
                                          ? model.meals.plan.meal(on: MealDay.stamp(now, calendar: .current), at: .dinner)?.dishes.first?.title : nil,
                                      bills: has(.bills) ? model.billsComingUp : [], calendar: .current,
                                      time: { $0.formatted(.dateTime.hour().minute()) })
        let parts = TodaySummary.unsaid(said, beside: Set(home.drawn.subtracting(home.deck.repeated.compactMap(\.homePart)).map { HomeCardID.part($0) }))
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

    @ViewBuilder private func today(_ home: HomeNow) -> some View {
        let day = HomeDay(home.events, now: now)
        if !calendarOn {
            VStack(alignment: .leading, spacing: 12) { SourceOffRows(id: .calendar, brief: true) }.homeCard().homeMenu(.today)
        } else if model.systemRefusesCalendars {
            VStack(alignment: .leading, spacing: 12) { SystemRefusedRows(id: .calendar, chooseAgain: false) }.homeCard().homeMenu(.today)
        } else {
            if let main = day.main {
                HomeMainEvent(event: main, isOn: day.mainIsOn, now: now) { viewing = main }.homeMenu(.today)
            } else {
                HomeRestCard(title: home.events.isEmpty ? "Nothing on today" : "Nothing else on today",
                             line: home.deck.shown.isEmpty && home.waiting.onTop.isEmpty ? warmLine(home) : nil)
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

    // MARK: Clashes on other days

    /// Less any that rows on show say for themselves.
    @ViewBuilder private func clashes(_ home: HomeNow) -> some View {
        let elsewhere = model.homeClashes(home.held)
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
                        AroundTheHouseMoreView(features: HouseFeature.allCases.filter { model.vault.whatIUse.uses(anyOf: $0.areas) },
                                               openDaysOut: { door.sheet = .daysOut })
                    } label: {
                        Text("All").homeHeadingButton()
                    }
                    .accessibilityLabel("All, Around the house")
                    .accessibilityHint("Lists each part, with what it is for")
                }
            }
            HomeTileLayout(oneToARow: isLarge) {
                ForEach(tiles) { part in
                    if let feature = part.feature {
                        let row = home.house.rows.first { $0.feature == feature }
                        // One kept on home with nothing in it says what a tap does.
                        // What a card on show says already isn't said again here: it is still the way in.
                        let isSaid = home.deck.repeated.contains(.part(part))
                        tile(feature, value: isSaid ? nil : row?.value, hint: row == nil && home.layout.isPinned(part) ? feature.firstTap : nil)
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

/// A day with nothing more on: a leaf, what is so, and one warm line. A quiet home looks looked after, not empty.
private struct HomeRestCard: View {
    let title: String
    let line: String?

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "leaf").font(.title2).foregroundStyle(Brand.tileInk).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.title3.weight(.semibold))
                if let line { Text(line) }
            }
            .foregroundStyle(Color.primary)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
        }
        .homeCard(padding: 18, fill: Brand.tileWash)
        .accessibilityElement(children: .combine)
    }
}

/// All there is once it is quiet: the one line about the next day, which opens it.
private struct HomeNightCard: View {
    let night: HomeNight
    let open: (Date) -> Void

    var body: some View {
        Button { open(night.day) } label: {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: "moon.stars").font(.title2).foregroundStyle(Brand.tileInk).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(night.title).font(.subheadline.weight(.semibold)).foregroundStyle(Brand.tileInk)
                    Text(night.line).font(.title3).foregroundStyle(Color.primary)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .homeCard(padding: 18, fill: Brand.tileWash)
            .contentShape(.rect(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the day")
        .accessibilityIdentifier("home-night")
        .homeMenu(nil)
    }
}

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
