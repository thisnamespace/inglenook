import InglenookCore
import SwiftUI

// The home screen's own day (Michael, 29 Dec 2026: "I thought we were getting revamped home page"). It was
// the same grouped list as Settings. Now it is the date and the weather, the week, one event large, then
// what is left of the day, the to-dos, and a tile for each part of the house that has something in it.
// Drawn from what is on the device, with no brain (rule 12); nothing here is new to read, send or keep.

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
        let _ = model.tickMoments
        let board = model.toDoBoard()
        let toDo = model.ticks.listed(board.items(.overdue) + board.items(.today), now: now)
        let waiting = StageWaiting(pending: model.pending, rows: Set(toDo.map { .reminder($0.id) }))
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header(today)
                if calendarOn { week }
                HomeCards {
                    SaveProblemSection()
                    HiddenCalendarsNote()
                    SetupSection()
                    TaskTimerSection(onError: { problem = $0 })
                }
                HomeWaitingCard(items: waiting.onTop)
                HomeCards {
                    SkillResultsSection()
                    CheckInSection(open: checkIn)
                }
                if isWide {
                    HStack(alignment: .top, spacing: 20) {
                        VStack(spacing: 20) { day(events, today) }
                            .frame(maxWidth: .infinity)
                        VStack(spacing: 20) {
                            toDos(toDo, waiting)
                            asides
                            HomeMovementCard()
                            house
                        }
                        .frame(maxWidth: .infinity)
                    }
                } else {
                    day(events, today)
                    toDos(toDo, waiting)
                    asides
                    HomeMovementCard()
                    house
                }
                if model.weather(on: today) != nil { AppleWeatherLink().frame(maxWidth: .infinity) }
            }
            // Wider at the largest text, or seven days don't fit across it on an iPad.
            .frame(maxWidth: isWide ? 1_100 : isLarge ? 900 : 640, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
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
        .refreshable { await model.refresh() }
    }

    /// `CheckInSection` opens a check-in through a binding, as Today's own sheet does.
    private var checkIn: Binding<CheckIn?> {
        Binding(get: { nil }, set: { checkIn in checkIn.map { door.sheet = .checkIn($0) } })
    }

    // MARK: The top

    private func header(_ today: Date) -> some View {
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
            summary
        }
    }

    /// Today's line, as at the top of Today, each part showing what it names on the stage.
    @ViewBuilder private var summary: some View {
        let parts = TodaySummary.parts(day: now, now: now,
                                       events: calendarOn ? model.events : [], clashes: calendarOn ? model.clashes : [],
                                       reminders: model.reminders,
                                       needs: calendarOn ? EventNeeds.needs(on: now, events: model.events, facts: model.vault.memory,
                                                                            people: model.vault.people, calendar: .current) : [],
                                       dinner: model.meals.plan.meal(on: MealDay.stamp(now, calendar: .current), at: .dinner)?
                                           .dishes.first?.title,
                                       bills: model.billsComingUp, calendar: .current,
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
    }

    // MARK: The day

    @ViewBuilder private func day(_ events: [FamilyEvent], _ today: Date) -> some View {
        let day = HomeDay(events, now: now)
        if !calendarOn {
            VStack(alignment: .leading, spacing: 12) { SourceOffRows(id: .calendar, brief: true) }.homeCard()
        } else if model.systemRefusesCalendars {
            VStack(alignment: .leading, spacing: 12) { SystemRefusedRows(id: .calendar, chooseAgain: false) }.homeCard()
        } else {
            if let main = day.main {
                HomeMainEvent(event: main, isOn: day.mainIsOn, now: now) { viewing = main }
            } else {
                HStack(spacing: 14) {
                    Image(systemName: "leaf").font(.title2).foregroundStyle(Brand.tileInk).accessibilityHidden(true)
                    Text(events.isEmpty ? "Nothing on today" : "Nothing else on today")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Color.primary)
                }
                .homeCard(padding: 18, fill: Brand.tileWash)
                .accessibilityElement(children: .combine)
            }
            if !day.rest.isEmpty || day.earlier > 0 {
                HomeSection(day.main == nil ? "Today" : "Also today") {
                    ForEach(day.rest) { event in
                        if event.id != day.rest.first?.id { Divider() }
                        StageEventLine(event: event, day: today, now: now, countsDown: false) { viewing = event }.padding(.vertical, 6)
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
            }
        }
    }

    // MARK: To do

    @ViewBuilder private func toDos(_ toDo: [FamilyReminder], _ waiting: StageWaiting) -> some View {
        if !toDo.isEmpty {
            HomeSection("To do", more: toDo.count > 5 ? "All \(toDo.count)" : "All") {
                show(.toDos)
            } content: {
                ForEach(toDo.prefix(5)) { reminder in
                    if reminder.id != toDo.first?.id { Divider() }
                    ReminderRow(reminder: reminder, onEdit: { door.sheet = .reminder(ReminderSeed(existing: reminder)) },
                                onError: { problem = $0 }).padding(.vertical, 6)
                    StageRowWaiting(items: waiting.under(.reminder(reminder.id)))
                }
            }
        }
    }

    // MARK: Asked now and then

    /// What Today asks or offers once in a while, and the two buttons for a hard day.
    @ViewBuilder private var asides: some View {
        let elsewhere = calendarOn ? WeekStrip.clashesElsewhere(
            model.clashes, shown: WeekStrip.events(model.events, on: Calendar.current.startOfDay(for: now), calendar: .current)) : []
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
            HowWasItSection()
            VisitCardSection()
            GiftPromptSection()
            if !model.extraSupport.asked { ExtraSupportQuestion() }
        }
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
        }
    }

    // MARK: Around the house

    private var house: some View {
        let house = AroundTheHouse(model.aroundTheHouseState, now: now, calendar: .current)
        return VStack(alignment: .leading, spacing: 10) {
            // All beside the heading, as To do has: as a card among the rest, "More" looked like one of
            // them (Michael, 29 Dec 2026).
            HStack(alignment: .firstTextBaseline) {
                Text("Around the house").font(.headline).foregroundStyle(Color.primary).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 12)
                NavigationLink {
                    AroundTheHouseMoreView(features: HouseFeature.allCases, openDaysOut: { door.sheet = .daysOut })
                } label: {
                    Text("All")
                        .font(.subheadline.weight(.semibold))
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("All, Around the house")
                .accessibilityHint("Lists each part, with what it is for")
            }
            LazyVGrid(columns: isLarge ? [GridItem(.flexible())] : [GridItem(.adaptive(minimum: 150), spacing: 12, alignment: .top)], spacing: 12) {
                ForEach(house.rows) { row in tile(row.feature, value: row.value) }
                // Nothing in any of them yet: the first few, to start with.
                if house.rows.isEmpty { ForEach(house.more.prefix(4)) { feature in tile(feature, value: nil) } }
            }
        }
    }

    /// Meals, the shopping list and bills take the stage, as asking about them does. The rest open their own screen.
    @ViewBuilder private func tile(_ feature: HouseFeature, value: String?) -> some View {
        // One collection is shown as itself, and opens itself. "Collections, 1" was a count of one.
        let all = model.vault.collections.collections
        let only = feature == .collections && all.count == 1 ? all.first : nil
        let label = HomeTile(title: only?.name ?? (feature == .meals && value != nil ? "Tonight" : feature.title),
                             systemImage: feature.systemImage, value: only?.shortCount ?? value,
                             collection: feature == .collections ? shelf : nil)
        Group {
            switch feature {
            case .meals: Button { show(.meals) } label: { label }
            case .shopping: Button { show(.shoppingList) } label: { label }
            case .bills: Button { show(.bills) } label: { label }
            case .daysOut: Button { door.sheet = .daysOut } label: { label }
            case .chores, .collections, .gifts:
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
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.headline).foregroundStyle(Color.primary).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 12)
                if let more {
                    // The 44 points are inside the label, so they are the button's to tap: outside
                    // it the frame added no hit area, and the audit found it too small (29 Dec 2026).
                    Button(action: open) {
                        Text(more)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                        .font(.subheadline.weight(.semibold))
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
            }
        }
        .sensoryFeedback(trigger: feedback) { _, feedback in feedback.map { $0.refused ? .warning : .success } }
    }
}

/// One part of the house: what it is, and the one thing worth knowing about it now.
private struct HomeTile: View {
    let title: String
    let systemImage: String
    let value: String?
    /// Collections show their own pictures in place of a symbol.
    var collection: ItemCollection?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let collection {
                CollectionCover(collection: collection, corner: 12, longestSide: 400)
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
            }
            .multilineTextAlignment(.leading)
        }
        .homeCard(padding: 14)
        .contentShape(.rect(cornerRadius: 20))
        .accessibilityElement(children: .combine)
    }
}
