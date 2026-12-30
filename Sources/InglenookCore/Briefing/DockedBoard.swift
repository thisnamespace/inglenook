import Foundation

/// What the Board shows as a screen of its own, at the level the family allows outside the lock. Worked
/// out by plain code from what the widget may read: events and reminders live, and `LockScreenSettings`.
///
/// Below `.details` the lists are always empty, so a view can't show a title or a name by mistake: the
/// counts are all there is. At `.off` there is nothing but the clock and `hint`.
public struct DockedBoard: Sendable, Equatable {
    /// One chore. It is only shown: ticking it off is in Inglenook, after Face ID.
    public struct Chore: Sendable, Equatable, Identifiable {
        public var id: String
        public var title: String
        public var person: String?
        public var isDone: Bool
    }

    /// One line at Counts only, such as "3 events today".
    public struct Count: Sendable, Equatable, Identifiable {
        public enum Kind: String, Sendable, CaseIterable {
            case today, clashes, next, tomorrow, meals, chores, bills
        }
        public var kind: Kind
        public var text: String
        public var id: Kind { kind }
    }

    public static let mostToday = 8
    public static let mostTomorrow = 5
    public static let mostChores = 8
    public static let mostMeals = 4
    public static let mostBills = 3

    public var level: BriefingLevel
    /// Set when iOS won't let the calendars be read: not read is not free.
    public var unreadable: String?

    // At `.details` only.
    /// Today's events still to come or going on, then tomorrow's, each with nothing but its title, times and people.
    public var today: [FamilyEvent] = []
    public var tomorrow: [FamilyEvent] = []
    /// How many more there are than are listed.
    public var moreToday = 0
    public var moreTomorrow = 0
    /// What starts next today, and "Next, in 25 minutes" over it.
    public var next: [FamilyEvent] = []
    public var nextHeading = "Next"
    public var clashes: [Clash] = []
    /// Leave-by times still ahead, by event id.
    public var leaveBy: [String: Date] = [:]
    /// The family's meals still to come today, or tomorrow's once today's are over.
    public var meals: [WidgetMeal] = []
    /// Chores due by tonight, then those ticked off today.
    public var chores: [Chore] = []
    public var moreChores = 0
    public var bills: [BillsBoard.Line] = []
    public var weekName: String?
    /// Everyone with a calendar, in the order that gives each their colour.
    public var people: [String] = []

    /// Said where today's or tomorrow's list would be, when it is empty.
    public var todayNote: String?
    public var tomorrowNote: String?

    /// At `.summary` only.
    public var counts: [Count] = []

    /// The weather, at either level, while there is a forecast young enough to show (`DockedForecast`).
    public var weatherToday: WeatherDay?
    public var weatherTomorrow: WeatherDay?
    /// The forecast itself, for its age in the screen's own way of writing a time. Nil when neither day shows.
    public var forecast: DockedForecast?

    /// Check-ins waiting now, each with a tick, as on the widget. The question only at `.details`.
    public var checkIns: [LockScreenCheckIn] = []
    /// Reminders that can't be read, and meals not brought up to date for a while.
    public var notes: [String] = []
    /// Below Titles, times and names: how to show more.
    public var hint: String?

    /// - Parameters:
    ///   - settings: the small file outside the vault, which decides the level and everything kept there.
    ///   - events: today's and tomorrow's as the widget reads them, or nil when iOS won't let them be read.
    ///   - reminders: open ones and those ticked off today, or nil when Reminders are off in Inglenook.
    ///   - remindersReadable: false when they are on in Inglenook and iOS won't let them be read.
    ///   - ledger: check-ins ticked since Inglenook was last unlocked.
    public static func build(now: Date, settings: LockScreenSettings, events: [FamilyEvent]?, reminders: [FamilyReminder]? = nil,
                             remindersReadable: Bool = true, ledger: [CheckInLedger.Line] = [], calendar: Calendar) -> DockedBoard {
        var board = DockedBoard(level: settings.level)
        if settings.level != .details { board.hint = OutsideHint.line }
        guard settings.level != .off else { return board }

        board.checkIns = CheckInPlanner.waiting(settings.checkIns ?? [], ledger: ledger, now: now, started: true, calendar: calendar)
        if let note = oldNote(settings, now: now, calendar: calendar) { board.notes.append(note) }
        let start = calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        let dayAfter = calendar.date(byAdding: .day, value: 2, to: start) ?? end
        if let forecast = settings.docked?.forecast {
            board.weatherToday = forecast.weather(on: start, now: now, calendar: calendar)
            board.weatherTomorrow = forecast.weather(on: end, now: now, calendar: calendar)
            if board.weatherToday != nil || board.weatherTomorrow != nil { board.forecast = forecast }
        }
        // Left out as they were read, and again here, so nothing private rests on one filter.
        let readable = events.map { list in list.filter { !settings.onlyMe.contains($0.calendarID) } }
        let shared = reminders.map { list in list.filter { !settings.onlyMe.contains($0.listID) } }
        if readable == nil { board.unreadable = BriefingBuilder.unreadableLine }

        switch settings.level {
        case .off:
            break
        case .summary:
            if let readable { board.counts += eventCounts(readable.map { cleaned($0, onlyMe: settings.onlyMe) }, now: now, start: start, end: end, dayAfter: dayAfter, calendar: calendar) }
            if let meals = WidgetMeals.countLine(settings.meals, now: now, calendar: calendar) { board.counts.append(Count(kind: .meals, text: meals)) }
            if remindersReadable {
                board.counts += BriefingBuilder.choreLines(shared, readable: true, day: start, end: end, level: .summary, calendar: calendar)
                    .map { Count(kind: .chores, text: $0) }
            }
            if let bills = settings.bills {
                board.counts.append(Count(kind: .bills, text: BillsBoard.build(bills, level: .summary, now: now, calendar: calendar).count))
            }
        case .details:
            board.people = Array(Set(settings.personTags.values)).sorted()
            board.weekName = settings.weekCycle?.nameIfOn(on: now, calendar: calendar)
            if let readable { board.list(readable, settings: settings, now: now, start: start, end: end, dayAfter: dayAfter, calendar: calendar) }
            // The Board is everyone's, so the whole family's plan and not only this device's person's.
            if let meals = settings.meals {
                let everyones = LockScreenMeals(items: meals.items.filter { $0.person == nil })
                board.meals = WidgetMeals.upcoming(everyones, person: nil, now: now, calendar: calendar, limit: mostMeals)
            }
            if let shared, remindersReadable { board.list(chores: shared, start: start, end: end) }
            board.bills = Array(BillsBoard.build(settings.bills ?? [], level: .details, now: now, calendar: calendar).lines.prefix(mostBills))
        }
        if reminders != nil, !remindersReadable { board.notes.append(BriefingBuilder.remindersUnreadableLine) }
        return board
    }

    /// Titles go through `BriefingBuilder.short`, which takes out security codes and amounts of money.
    /// The place, the notes and the calendars' names never reach the screen.
    private static func cleaned(_ event: FamilyEvent, onlyMe: Set<String>) -> FamilyEvent {
        var shown = event
        shown.title = BriefingBuilder.short(event.title)
        shown.calendarTitle = ""
        shown.location = nil
        shown.notes = nil
        shown.place = nil
        shown.copies = event.copies.filter { !onlyMe.contains($0.calendarID) }.map { copy in
            var copy = copy
            copy.calendarTitle = ""
            return copy
        }
        return shown
    }

    private mutating func list(_ events: [FamilyEvent], settings: LockScreenSettings, now: Date, start: Date, end: Date, dayAfter: Date,
                               calendar: Calendar) {
        leaveBy = LeaveByPlanner.times(fromLockScreen: settings.leaveBy, events: events).filter { $0.value >= now }
        let shown = events.map { Self.cleaned($0, onlyMe: settings.onlyMe) }
        let day = BoardDay.build(now: now, events: shown, reminders: [], people: [], calendar: calendar)
        today = Array(day.today.prefix(Self.mostToday))
        moreToday = day.today.count - today.count
        tomorrow = Array(day.tomorrow.prefix(Self.mostTomorrow))
        moreTomorrow = day.tomorrow.count - tomorrow.count
        next = day.next
        nextHeading = BoardDay.nextHeading(day.next, now: now, calendar: calendar)
        clashes = ClashDetector.clashes(in: shown)
        if today.isEmpty {
            todayNote = events.contains { $0.start < end && $0.end > start } ? "Nothing else today" : "Nothing on today"
        }
        if tomorrow.isEmpty { tomorrowNote = "Nothing on tomorrow" }
    }

    private mutating func list(chores reminders: [FamilyReminder], start: Date, end: Date) {
        let due = reminders.filter { $0.isChore && !$0.isDone && ($0.due.map { $0 < end } ?? false) }
            .sorted { ($0.due ?? end, $0.title.lowercased(), $0.id) < ($1.due ?? end, $1.title.lowercased(), $1.id) }
        let done = reminders.filter { $0.isChore && $0.isDone && ($0.completed.map { $0 >= start } ?? false) }
            .sorted { ($0.title.lowercased(), $0.id) < ($1.title.lowercased(), $1.id) }
        let all = (due + done).map {
            Chore(id: $0.id, title: BriefingBuilder.short($0.title), person: $0.person.map(BriefingBuilder.short), isDone: $0.isDone)
        }
        chores = Array(all.prefix(Self.mostChores))
        // Only those still to do are worth saying there are more of.
        moreChores = max(0, due.count - Self.mostChores)
    }

    private static func eventCounts(_ events: [FamilyEvent], now: Date, start: Date, end: Date, dayAfter: Date, calendar: Calendar) -> [Count] {
        let todays = events.filter { $0.start < end && $0.end > start }
        let tomorrows = events.filter { $0.start < dayAfter && $0.end > end }
        func words(_ count: Int, _ day: String) -> String {
            count == 0 ? "Nothing on \(day)" : count == 1 ? "1 event \(day)" : "\(count) events \(day)"
        }
        var counts = [Count(kind: .today, text: words(todays.count, "today"))]
        let clashes = ClashDetector.clashes(in: todays.filter { $0.end > now }).count
        if clashes > 0 { counts.append(Count(kind: .clashes, text: clashes == 1 ? "1 clash" : "\(clashes) clashes")) }
        // The widget's own words for the time, and only while it is about today.
        if let widget = WidgetBoardBuilder.build(now: now, events: events, level: .summary, calendar: calendar),
           !widget.showsTomorrow, let next = widget.nextNote {
            counts.append(Count(kind: .next, text: next))
        }
        counts.append(Count(kind: .tomorrow, text: words(tomorrows.count, "tomorrow")))
        return counts
    }

    /// The meals outside the vault are for a few days, and only unlocking writes the next ones. Left up for
    /// longer, the screen says so rather than going quiet about them.
    private static func oldNote(_ settings: LockScreenSettings, now: Date, calendar: Calendar) -> String? {
        guard settings.meals != nil, let since = settings.docked?.since,
              let last = calendar.date(byAdding: .day, value: MealBook.lockScreenDays, to: calendar.startOfDay(for: since)),
              now >= last else { return nil }
        return "Open Inglenook to bring the meals up to date."
    }
}
