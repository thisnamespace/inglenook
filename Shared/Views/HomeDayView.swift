import InglenookCore
import SwiftUI

// Home (Michael, 30 Dec 2026): the moment at the top, the day, and a few cards, with everything else under one line.
// What matters most just now is judged by plain code (`HomeJudge`), and gets better with time (`HomeHabits`). There is
// no menu here: the lists are in Everyday, the rest of the calendar in Calendar, and holding a card changes what shows.
// Drawn from what is on the device, with no brain (rule 12), and nothing new is read or sent.

/// Today on the stage, before anything is said and whenever you go back to it.
struct HomeDayView: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeDoor.self) private var door
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let show: (StageView) -> Void
    @State private var viewing: FamilyEvent?
    @State private var problem: String?
    /// Its own width, not the window's: beside the conversation it has about three fifths of it.
    @State private var width: CGFloat = 0
    @State private var now = HomeClock.now
    /// How Home stood when it was last drawn, so that what was just dealt with keeps its place.
    @State private var last: HomeDeck?

    /// Whether what waits under "more" is open. The door has it, so it is as it was on the way back.
    private var isOpen: Bool { door.isOpen }
    private var isLarge: Bool { typeSize.isAccessibilitySize }
    /// Two columns, each still wider than a phone's.
    private var isWide: Bool { !isLarge && width >= 760 }

    /// What is worked out once for the whole screen, for each part to draw from.
    private struct HomeNow {
        let today: AppModel.HomeToday
        let cards: [HomeCardID: HomeCard]
        let deck: HomeDeck
        let context: HomeCardContext
        /// The changes waiting for a tap with no row of their own on show. They are the first thing under the day.
        let onTop: [AppModel.PendingAction]
    }

    var body: some View {
        @Bindable var door = door
        let home = arranged(after: last)
        let scene = model.homeScene(now: now)
        // Tomorrow's line has the place of the weather, and at night there is none.
        let weather = home.today.headline.line == nil && home.deck.moment != .quiet ? model.homeWeather(now: now) : nil
        // The day beside its cards, where there is room for both.
        let isTwo = isWide && home.deck.moment != .quiet && hasDay(home) && (!home.deck.cards.isEmpty || !home.onTop.isEmpty)
        let most: CGFloat = isTwo ? 1_100 : isLarge ? 900 : 640
        ScrollView {
            VStack(spacing: 0) {
                HomeBand(scene: scene, headline: home.today.headline, line: home.today.headline.line ?? weather,
                         date: isLarge ? dateWords(home.deck.moment) : nil, width: most, open: opens(home.today.headline))
                VStack(alignment: .leading, spacing: 12) {
                    HomeCards { SaveProblemSection() }
                    // The day comes first. Only what must be seen before the day is over goes above it.
                    cards(home.deck.first, home)
                    if isTwo {
                        HStack(alignment: .top, spacing: 16) {
                            VStack(spacing: 12) { day(home) }.frame(maxWidth: .infinity)
                            VStack(spacing: 12) { underTheDay(home) }.frame(maxWidth: .infinity)
                        }
                    } else {
                        if home.deck.moment == .quiet { night(home) } else { day(home) }
                        underTheDay(home)
                    }
                    quietLine(home)
                    if home.deck.moment == .quiet || isOpen || home.deck.moreCount > 0 { moreLine(home) }
                    if isOpen {
                        if home.deck.moment == .quiet { day(home) }
                        cards(home.deck.rest, home)
                    }
                    if weather != nil { AppleWeatherLink().frame(maxWidth: .infinity) }
                }
                .frame(maxWidth: most, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity)
            }
            .id(StaysOnWhatThereIs.page)
        }
        .staysOnWhatThereIs()
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background(Brand.page.ignoresSafeArea())
        .modifier(HomeHeader(sky: HomeSky(scene, darkMode: colorScheme == .dark, look: model.vault.app.look), date: isLarge ? nil : dateWords(home.deck.moment)))
        // Moves what is on now along, and the sentence at the top, while it is on screen.
        .task {
            now = HomeClock.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                now = HomeClock.now
            }
        }
        // Come back to, it is worked out afresh, with whatever was learned since. From then on what is dealt with keeps
        // its place and nothing is learned under anyone's finger.
        .onAppear {
            model.homeOpened(now: now)
            let deck = arranged(after: nil).deck
            model.homeSaw(deck, now: now)
            last = deck
        }
        .onChange(of: home.deck) { _, deck in last = deck }
        .opensEvents($viewing)
        .navigationDestination(item: $door.page) { $0.destination }
        .setupGuide($door.guide)
        .stageProblem($problem)
        .saysWhatHappened()
        .saysWhatHomeDid()
        .refreshable { await model.refresh() }
    }

    private func arranged(after last: HomeDeck?) -> HomeNow {
        let today = model.homeToday(now: now), cards = model.homeCards(today)
        let rows = model.vault.homeLayout.toDoRows(today.toDo)
        // A change waiting under a to-do is said there, if its row is on show. Any other has a card of its own, and takes a place.
        func waiting(_ deck: HomeDeck) -> StageWaiting {
            let id = HomeCardID.part(.toDos)
            let isShown = deck.shown.contains(id) || picks(deck).contains(.toDo) || (isOpen && deck.rest.contains(id))
            return StageWaiting(pending: model.pending, rows: isShown ? Set(rows.map { StagePlacement.Anchor.reminder($0.id) }) : [])
        }
        var deck = model.homeDeck(today, cards: cards, after: last)
        if !waiting(deck).onTop.isEmpty { deck = model.homeDeck(today, cards: cards, taken: 1, after: last) }
        let placed = waiting(deck)
        return HomeNow(today: today, cards: Dictionary(cards.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }), deck: deck,
                       context: HomeCardContext(now: now, isQuiet: deck.moment == .quiet, rows: rows, toDoCount: today.toDo.count, waiting: placed, show: show, open: { viewing = $0 }),
                       onTop: placed.onTop)
    }

    // MARK: The top

    /// "Tuesday 5 January", with the week's name where the family has them, and "Tuesday evening" later on.
    private func dateWords(_ moment: HomeMoment) -> String {
        let weekday = now.formatted(.dateTime.weekday(.wide))
        switch moment {
        case .evening: return "\(weekday) evening"
        case .quiet: return "\(weekday) night"
        case .day:
            let date = now.formatted(.dateTime.weekday(.wide).day().month(.wide))
            return model.weekName(on: now).map { "\(date), \($0)" } ?? date
        }
    }

    /// The event the sentence is about, or the day it is about.
    private func opens(_ headline: HomeHeadline) -> (() -> Void)? {
        if let id = headline.eventID, let event = model.events.first(where: { $0.id == id }) { return { viewing = event } }
        if let day = headline.day { return { show(.day(MealDay.stamp(day, calendar: .current))) } }
        return nil
    }

    // MARK: The day

    /// Whether the day has anything to draw. With nothing it takes no room, so the gaps stay even.
    private func hasDay(_ home: HomeNow) -> Bool {
        !model.homeReadsCalendar || !home.today.rows.isEmpty || home.today.ahead != nil
    }

    @ViewBuilder private func day(_ home: HomeNow) -> some View {
        if model.vault.whyOff(.calendar) == .notAsked {
            SourceOffCard(id: .calendar)
        } else if !model.vault.policy.allows(.read, on: .calendar) {
            VStack(alignment: .leading, spacing: 12) { SourceOffRows(id: .calendar, brief: true) }.homeCard()
        } else if model.systemRefusesCalendars {
            VStack(alignment: .leading, spacing: 12) { SystemRefusedRows(id: .calendar, chooseAgain: false) }.homeCard()
        }
        // In the small hours it is the night's own card already.
        if !home.today.rows.isEmpty, home.today.night?.kind != .today {
            // No identifier here: on the whole card it takes the place of its rows' own.
            HomeDayCard(rows: home.today.rows, day: now, now: now, open: { viewing = $0 }, openDinner: { show(.meals) })
        }
        // With nothing more at a set time, what comes next.
        if let ahead = home.today.ahead {
            HomeDayCard(rows: ahead.events.map { .event($0, needs: [], taking: nil) }, day: ahead.day, now: now,
                        heading: ahead.kind == .tomorrow ? "Tomorrow" : ahead.day.formatted(.dateTime.weekday(.wide).day().month(.wide)),
                        open: { viewing = $0 }, openDinner: {})
        }
    }

    private func heading(_ night: HomeNight) -> String {
        switch night.kind {
        case .today: "Today"
        case .tomorrow: "Tomorrow"
        case .comingUp: night.day.formatted(.dateTime.weekday(.wide).day().month(.wide))
        }
    }

    /// The day that is coming, under the night's sentence.
    @ViewBuilder private func night(_ home: HomeNow) -> some View {
        if let night = home.today.night {
            HomeDayCard(rows: night.rows, day: night.day, now: now,
                        heading: heading(night),
                        open: { viewing = $0 }, openDinner: {})
        }
    }

    /// What this person said matters most, but for a to-do card already at the top because it must be seen.
    private func picks(_ deck: HomeDeck) -> [FeaturePlace] {
        model.vault.homeLayout.picks.filter { $0.isOffered(by: model) && !($0 == .toDo && deck.first.contains(.part(.toDos))) }
    }

    /// What waits for a tap, what matters most, then the few cards, and what Home learned after them.
    @ViewBuilder private func underTheDay(_ home: HomeNow) -> some View {
        HomeWaitingCard(items: home.onTop)
        HomePicks(picks: picks(home.deck), context: home.context, problem: $problem)
        cards(home.deck.cards, home)
        learned(home.deck.moment)
    }

    /// One warm line, on a day with little on it.
    @ViewBuilder private func quietLine(_ home: HomeNow) -> some View {
        let isOver = HomeDay(home.today.events, now: now).main == nil
        if model.homeReadsCalendar, home.onTop.isEmpty,
           let line = HomeQuiet.line(hasEvents: !home.today.events.isEmpty, isOver: isOver, hasCards: !home.deck.shown.isEmpty,
                                     somethingWaits: home.deck.somethingWaits, moment: home.deck.moment) {
            Text(line)
                .font(.subheadline)
                .foregroundStyle(Brand.inkMuted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .padding(.top, 6)
                .accessibilityIdentifier("home-warm-line")
        }
    }

    // MARK: The cards

    private func cards(_ ids: [HomeCardID], _ home: HomeNow) -> some View {
        ForEach(ids) { id in HomeCardView(id: id, card: home.cards[id], context: home.context, problem: $problem) }
    }

    /// What Home learned, once, or asks about, with the switch at Ask me. Neither is for the night.
    @ViewBuilder private func learned(_ moment: HomeMoment) -> some View {
        if moment == .quiet {
            EmptyView()
        } else if model.homeLearning != .off, let news = model.vault.homeHabits.news(now: now, calendar: .current) {
            HomeLearnedLine(learned: news, asks: false)
        } else if let offer = model.homeOffer(now: now) {
            HomeLearnedLine(learned: offer, asks: true)
        }
    }

    /// One quiet line for everything else, which opens it in place.
    private func moreLine(_ home: HomeNow) -> some View {
        Button {
            withAnimation(reduceMotion ? nil : .snappy) { door.isOpen.toggle() }
        } label: {
            Text(isOpen ? "Show less" : home.deck.moment == .quiet ? "The rest of Home" : HomeDeck.moreLine(home.deck.moreCount))
                .font(.subheadline)
                .foregroundStyle(Brand.tileInk)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Its 44 points begin just under the last card, so the words sit as far from it as the cards do from each other.
        .padding(.vertical, -10)
        .accessibilityHint(isOpen ? "Puts the rest of Home away" : "Shows the rest of Home here")
        .accessibilityIdentifier("home-more-line")
    }
}

// MARK: Parts

/// On something that scrolls and can get shorter under you, such as when "Show less" is tapped at its foot: it goes back
/// to its end, where it stayed past it with nothing on screen (Michael's iPhone, 31 Dec 2026). When it does is
/// `PageStanding`. What is on it is named `page`, to scroll to. It is asked of the reader, once: a `ScrollPosition` at the
/// end is a place to keep, and Home growing again could be held there. The reader also puts Home back where it was left, and
/// at its top when its own tab is tapped (`HomeDoor`).
private struct StaysOnWhatThereIs: ViewModifier {
    static let page = "home-page"
    @Environment(HomeDoor.self) private var door
    /// Nothing is remembered until Home is back where it was, or its first moment at the top would be.
    @State private var isBack = false
    @State private var isStill = true
    @State private var standing = PageStanding.onIt
    @State private var back = PageReturn()

    /// Nil while a finger is on it or it is springing back.
    private var resting: PageStanding? { isStill ? standing : nil }

    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            content
                .onScrollPhaseChange { _, phase in
                    if phase == .tracking || phase == .interacting { back.touched() }
                    isStill = phase == .idle
                }
                .onScrollGeometryChange(for: PageStanding.self) { shape in
                    PageStanding.of(offset: Double(shape.contentOffset.y), page: Double(shape.contentSize.height),
                                    top: Double(shape.contentInsets.top), bottom: Double(shape.contentInsets.bottom),
                                    screen: Double(shape.containerSize.height))
                } action: { _, now in
                    standing = now
                }
                .onScrollGeometryChange(for: Double.self) { shape in
                    PagePlace.through(offset: Double(shape.contentOffset.y), page: Double(shape.contentSize.height),
                                      top: Double(shape.contentInsets.top), bottom: Double(shape.contentInsets.bottom),
                                      screen: Double(shape.containerSize.height))
                } action: { _, now in
                    if isBack { door.through = now }
                }
                .task {
                    // Drawn first, since the reader can only go to what is there.
                    let through = door.through
                    if through > 0 { proxy.scrollTo(Self.page, anchor: UnitPoint(x: 0.5, y: through)) }
                    try? await Task.sleep(for: .milliseconds(200))
                    isBack = true
                }
                .onChange(of: door.starts) { proxy.scrollTo(Self.page, anchor: .top) }
                .onChange(of: resting) { _, resting in
                    guard back.goesBack(from: resting) else { return }
                    proxy.scrollTo(Self.page, anchor: resting == .pastItsEnd ? .bottom : .top)
                }
        }
    }
}

private extension View {
    func staysOnWhatThereIs() -> some View { modifier(StaysOnWhatThereIs()) }
}

/// The header in the colour of the sky, so the picture goes up to the top of the screen, with the date at one end and
/// your face at the other.
private struct HomeHeader: ViewModifier {
    let sky: HomeSky
    /// Nil at the largest text, where the picture has it.
    let date: String?
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// An iPad's bar goes on under the sidebar, which then takes its colour. There the bar is clear, and the sky over
    /// the day is drawn here, as wide as the day.
    private var drawsSky: Bool { sizeClass == .regular }
    private var scheme: ColorScheme { sky.isDark ? .dark : .light }
    #endif

    func body(content: Content) -> some View {
        content
            #if os(iOS)
            .overlay(alignment: .top) {
                if drawsSky {
                    Color.clear.frame(height: 0).background(sky.sky, ignoresSafeAreaEdges: .top).allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .toolbarBackground(drawsSky ? Color.clear : sky.sky, for: .navigationBar)
            .toolbarBackgroundVisibility(.visible, for: .navigationBar)
            // The clock over it too.
            .toolbarColorScheme(sky.isDark ? .dark : .light, for: .navigationBar)
            .scrollEdgeEffectHidden(true, for: .top)
            .toolbar {
                if let date {
                    ToolbarItem(placement: .topBarLeading) {
                        Text(date).font(.subheadline.weight(.semibold)).fixedSize().accessibilityAddTraits(.isHeader)
                            .foregroundStyle(Color.primary).environment(\.colorScheme, scheme)
                            // An iPad's bar begins nearer the edge than the words under it do.
                            .padding(.leading, drawsSky ? 6 : 0)
                    }
                    .sharedBackgroundVisibility(.hidden)
                }
                // "Home" is for Back on the next page. Here the date says enough.
                ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) }
                ToolbarItem(placement: .topBarTrailing) { HomeFace().environment(\.colorScheme, scheme) }.sharedBackgroundVisibility(.hidden)
            }
            #else
            .toolbar {
                if let date { ToolbarItem(placement: .navigation) { Text(date).font(.headline) } }
                ToolbarItem(placement: .primaryAction) { HomeFace() }.sharedBackgroundVisibility(.hidden)
            }
            #endif
    }
}

/// The changes waiting for a tap with no row of their own on show. It stays for the outcome of the last.
private struct HomeWaitingCard: View {
    let items: [AppModel.PendingAction]
    @State private var feedback: ConfirmFeedback?
    @State private var outcome: ChangeOutcome?

    var body: some View {
        Group {
            if !items.isEmpty || outcome != nil {
                VStack(alignment: .leading, spacing: 10) {
                    WaitingForYouLabel().font(.headline).foregroundStyle(Color.primary).accessibilityAddTraits(.isHeader)
                    if let outcome { NoticeRow(outcome) }
                    ForEach(items) { item in
                        if item.id != items.first?.id { Divider() }
                        StagePendingRow(item: item, onResult: { message, refused in
                            feedback = ConfirmFeedback(refused: refused)
                            outcome = ChangeOutcome(message, refused: refused)
                        })
                    }
                }
                .homeCard()
            }
        }
        .sensoryFeedback(trigger: feedback) { _, feedback in feedback.map { $0.refused ? .warning : .success } }
    }
}

extension View {
    /// The raised card the home screen's parts sit on.
    func homeCard(padding: CGFloat = 16, fill: Color = Surface.card) -> some View {
        self
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(fill, in: .rect(cornerRadius: 16))
    }
}
