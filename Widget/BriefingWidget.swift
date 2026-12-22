import AppIntents
import InglenookCore
import SwiftUI
import WidgetKit

// The widget can't open Inglenook's encrypted vault. It reads the calendar live, and shows only
// what the user allowed outside the lock in Settings, Briefing: nothing, counts, or details.
//
// The layout follows Apple's Calendar widget: the date and all-day events on the left, and on
// the right the rest of today, or tomorrow once today is over. `WidgetBoardBuilder` in
// InglenookCore decides what goes where, so that part is tested without a device.

struct BriefingEntry: TimelineEntry {
    let date: Date
    let board: WidgetBoard?
    /// Calendar identifier to that calendar's colour.
    var colours: [String: CGColor] = [:]
    /// Shown when there is no board to show.
    var message: String = ""
    /// Check-ins waiting now, each with a tick. The question only at Titles, times and names.
    var checkIns: [LockScreenCheckIn] = []
    /// This person's meals still to come, with the shared mark. Only at Titles, times and names.
    var meals: [WidgetMeal] = []
    /// At Counts only: "3 meals planned, 2 shared".
    var mealCount: String?
}

struct BriefingProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> BriefingEntry {
        BriefingEntry.sample
    }

    func snapshot(for configuration: WhoseDayIntent, in context: Context) async -> BriefingEntry {
        if context.isPreview { return BriefingEntry.sample }
        return Self.entries(from: Date(), until: Date(), personKey: configuration.person?.id).first ?? BriefingEntry.sample
    }

    func timeline(for configuration: WhoseDayIntent, in context: Context) async -> Timeline<BriefingEntry> {
        let now = Date()
        let calendar = Calendar.current
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now.addingTimeInterval(3600)
        // Reload every half hour to pick up calendar changes, and at midnight so the day rolls over.
        let next = min(now.addingTimeInterval(30 * 60), midnight)
        return Timeline(entries: Self.entries(from: now, until: next, personKey: configuration.person?.id), policy: .after(next))
    }

    /// One entry for `now`, and one for each moment before `until` when an event finishes,
    /// so a finished event drops off the list without waiting for the next reload.
    /// `personKey` is the widget's Whose day choice; nil, or a person no longer there, is everyone.
    static func entries(from now: Date, until: Date, personKey: String? = nil) -> [BriefingEntry] {
        let settings = LockScreenStore.load()
        let person = WidgetPeople.person(forKey: personKey, in: settings)
        if settings.level == .off {
            return [BriefingEntry(date: now, board: nil, message: "Choose what to show in Inglenook: Settings, Briefing.")]
        }
        guard let snapshot = BriefingReader.widgetSnapshot(settings: settings, now: now) else {
            return [BriefingEntry(date: now, board: nil, message: "Open Inglenook to allow calendar access.")]
        }
        let calendar = Calendar.current
        let ticked = CheckInLedgerStore.peek()
        let items = settings.checkIns ?? []
        // Also an entry at each check-in's first ask, so its tick appears on time.
        let starts = items.map(\.from).filter { $0 > now && $0 < until }
        let events = WidgetPeople.events(snapshot.events, for: person)
        // And at each hour a meal is over, so the next one moves up.
        let mealTimes = settings.meals == nil ? [] : WidgetMeals.changeDates(now: now, until: until, calendar: calendar)
        let dates = Set([now] + WidgetBoardBuilder.changeDates(now: now, until: until, events: events, calendar: calendar) + starts + mealTimes)
        return dates.sorted().map { date in
            BriefingEntry(
                date: date,
                board: WidgetBoardBuilder.build(now: date, events: snapshot.events, level: settings.level, calendar: calendar,
                                                weekCycle: settings.weekCycle, person: person),
                colours: snapshot.colours,
                checkIns: CheckInPlanner.waiting(items, ledger: ticked, now: date, started: true, calendar: calendar),
                // Today's and tomorrow's; each size shows as many as it has room for.
                meals: settings.level == .details
                    ? WidgetMeals.upcoming(settings.meals, person: person, now: date, calendar: calendar, limit: 6, andTomorrow: true) : [],
                mealCount: settings.level == .summary ? WidgetMeals.countLine(settings.meals, now: date, calendar: calendar) : nil)
        }
    }
}

extension BriefingEntry {
    /// Invented events, never real data: shown in the widget gallery, while loading and in previews.
    static let sample = BriefingEntry(
        date: Date(),
        board: WidgetBoard(
            level: .details,
            weekday: "Tuesday",
            dayNumber: "8",
            eventCount: 4,
            clashCount: 1,
            nextNote: "Next at 09:05",
            allDay: [WidgetBoard.Item(id: "s0", title: "Bin day", time: "All day", calendarID: "home", isAllDay: true)],
            listed: [
                WidgetBoard.Item(id: "s1", title: "Dentist", time: "09:05 – 09:35", person: "Sam", calendarID: "sam"),
                WidgetBoard.Item(id: "s2", title: "Swimming", time: "17:00 – 18:00", person: "Ella", calendarID: "ella", clashes: true),
                WidgetBoard.Item(id: "s3", title: "Piano", time: "17:30 – 18:30", person: "Ella", calendarID: "ella", clashes: true)
            ]),
        colours: [
            "home": CGColor(red: 0.35, green: 0.55, blue: 0.95, alpha: 1),
            "sam": CGColor(red: 0.55, green: 0.45, blue: 0.9, alpha: 1),
            "ella": CGColor(red: 0.35, green: 0.75, blue: 0.45, alpha: 1)
        ],
        checkIns: [LockScreenCheckIn(checkIn: "s-check", day: "2026-12-08", from: Date(), title: "Put the bins out")],
        meals: [WidgetMeal(id: "m1", label: "Dinner", title: "Cottage pie", shared: true, with: "For everyone")])

    static let sampleOnePerson = BriefingEntry(
        date: Date(),
        board: WidgetBoard(
            level: .details,
            weekday: "Tuesday",
            dayNumber: "8",
            eventCount: 2,
            clashCount: 1,
            nextNote: "Next at 17:00",
            listed: [
                WidgetBoard.Item(id: "s2", title: "Swimming", time: "17:00 – 18:00", calendarID: "ella", clashes: true),
                WidgetBoard.Item(id: "s3", title: "Piano", time: "17:30 – 18:30", calendarID: "ella", clashes: true)
            ],
            weekName: "Week B",
            person: "Ella"),
        colours: sample.colours,
        meals: [WidgetMeal(id: "m1", label: "Lunch", title: "Cheese toastie"),
                WidgetMeal(id: "m2", label: "Dinner", title: "Veggie sausages and mash", shared: true, with: "With Sam")])

    static let sampleCounts = BriefingEntry(
        date: Date(),
        board: WidgetBoard(level: .summary, weekday: "Tuesday", dayNumber: "8", eventCount: 4, clashCount: 1, nextNote: "Next at 09:05"),
        mealCount: "3 meals planned, 2 shared")

    static let sampleTomorrow = BriefingEntry(
        date: Date(),
        board: WidgetBoard(
            level: .details,
            weekday: "Tuesday",
            dayNumber: "8",
            showsTomorrow: true,
            eventCount: 2,
            nextNote: "First at 10:00",
            allDay: [WidgetBoard.Item(id: "s0", title: "Bin day", time: "All day", calendarID: "home", isAllDay: true)],
            listed: [
                WidgetBoard.Item(id: "s4", title: "Grandad's birthday", time: "All day", calendarID: "home", isAllDay: true),
                WidgetBoard.Item(id: "s5", title: "Football", time: "10:00 – 11:00", person: "Sam", calendarID: "sam")
            ]),
        colours: sample.colours)
}

// MARK: - Pieces

extension WidgetBoard {
    /// Under the date: whose day it is and the week's name, such as "Ella · Week B".
    var subtitle: String? {
        let parts = [person, weekName].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// The weekday in small capitals over the day of the month, as in Apple's Calendar widget, with
/// the day in the brand's serif numeral.
private struct DateBlock: View {
    let board: WidgetBoard

    var body: some View {
        VStack(alignment: .leading, spacing: -2) {
            Text(board.weekday.uppercased())
                .font(.caption.weight(.semibold))
                .foregroundStyle(Brand.tileInk)
                // The coloured part in full colour is the part the system tints in the tinted and clear styles.
                .widgetAccentable()
            Text(board.dayNumber)
                .font(.system(.largeTitle, design: .serif, weight: .bold))
            // Present only at Titles, times and names.
            if let subtitle = board.subtitle {
                Text(subtitle)
                    .font(.caption)
                    .lineLimit(1)
                    .padding(.top, 2)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([board.weekday + " " + board.dayNumber, board.person, board.weekName].compactMap { $0 }.joined(separator: ", "))
    }
}

/// An all-day event as a rounded chip in its calendar's colour.
private struct AllDayChip: View {
    let item: WidgetBoard.Item
    let colour: Color

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "calendar")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(colour)
                .accessibilityHidden(true)
            Text(item.title)
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(colour.opacity(0.22), in: Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("All day: \(item.title)")
    }
}

/// One event: a bar in its calendar's colour, the title, then the time and whose it is.
private struct EventRow: View {
    let item: WidgetBoard.Item
    let colour: Color

    private var detail: String {
        guard let person = item.person else { return item.time }
        return "\(item.time) · \(person)"
    }

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            Capsule()
                .fill(colour)
                .frame(width: 3)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 4) {
                    Text(item.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    if item.clashes {
                        // A shape as well as a colour, so the clash doesn't rely on colour alone.
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption2)
                            .foregroundStyle(Brand.ember)
                            .accessibilityLabel("Clash")
                    }
                }
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        // Makes the bar as tall as the two lines of text beside it.
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

/// The first `count` listed events, and a line saying how many are left out.
private struct EventList: View {
    let board: WidgetBoard
    let colours: [String: CGColor]
    let count: Int

    var body: some View {
        let shown = Array(board.listed.prefix(count))
        let hidden = board.listed.count - shown.count + board.more
        VStack(alignment: .leading, spacing: 5) {
            ForEach(shown) { item in
                EventRow(item: item, colour: colours.colour(for: item.calendarID))
            }
            if hidden > 0 {
                Text("+\(hidden) more")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// The right-hand side: the rest of today or tomorrow, as events or as counts.
private struct Upcoming: View {
    let board: WidgetBoard
    let colours: [String: CGColor]
    /// The most rows to try. Fewer are shown when they don't fit, such as at large text sizes.
    let maxRows: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if board.showsTomorrow {
                Text("TOMORROW")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Tomorrow")
            }
            if let empty = board.emptyNote {
                Text(empty)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else if board.level == .details {
                ViewThatFits(in: .vertical) {
                    EventList(board: board, colours: colours, count: maxRows)
                    EventList(board: board, colours: colours, count: max(1, maxRows - 1))
                    EventList(board: board, colours: colours, count: max(1, maxRows - 2))
                    EventList(board: board, colours: colours, count: max(1, maxRows - 3))
                    EventList(board: board, colours: colours, count: max(1, maxRows - 5))
                    EventList(board: board, colours: colours, count: 1)
                }
            } else {
                Counts(board: board)
            }
        }
        // Hidden when the widget is shown on a locked device.
        .privacySensitive()
    }
}

/// Counts only: numbers and a time, never a title or a name.
private struct Counts: View {
    let board: WidgetBoard

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(board.eventCount == 1 ? "1 event" : "\(board.eventCount) events")
                .font(.headline)
                .contentTransition(.numericText())
            if let note = board.nextNote {
                Text(note)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if board.clashCount > 0 {
                Label(board.clashCount == 1 ? "1 clash" : "\(board.clashCount) clashes", systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline)
                    .labelStyle(.titleAndIcon)
            }
        }
    }
}

/// Today's all-day events as chips, with a count of any that don't fit.
private struct AllDayChips: View {
    let board: WidgetBoard
    let colours: [String: CGColor]
    let count: Int

    var body: some View {
        let shown = Array(board.allDay.prefix(count))
        let hidden = board.allDay.count - shown.count
        VStack(alignment: .leading, spacing: 4) {
            ForEach(shown) { item in
                AllDayChip(item: item, colour: colours.colour(for: item.calendarID))
            }
            if hidden > 0 {
                Text("+\(hidden) more")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .privacySensitive()
    }
}

/// Check-ins waiting now, each a button that marks it done without opening Inglenook. The tick
/// writes one line to the ledger: the check-in's random id, the day and the time (rule 10).
private struct CheckInTicks: View {
    let items: [LockScreenCheckIn]
    let count: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(items.prefix(count)) { item in
                Button(intent: TickCheckInIntent(checkIn: item.checkIn, day: item.day)) {
                    HStack(spacing: 4) {
                        Image(systemName: "circle")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Brand.tileInk)
                            .widgetAccentable()
                            .accessibilityHidden(true)
                        Text(item.title ?? "Check-in")
                            .font(.footnote.weight(.semibold))
                            .lineLimit(1)
                            // Hidden when the widget is shown on a locked device.
                            .privacySensitive()
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Mark done: \(item.title ?? "Check-in")")
            }
        }
    }
}

/// This person's next meals: the slot, what it is, and two people beside it when others are
/// having the same (Michael, 22 Dec 2026).
private struct MealRows: View {
    let meals: [WidgetMeal]
    let count: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(meals.prefix(count)) { meal in
                HStack(alignment: .top, spacing: 4) {
                    Image(systemName: "fork.knife")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Brand.tileInk)
                        .widgetAccentable()
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(meal.label)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        HStack(spacing: 3) {
                            Text(meal.title)
                                .font(.footnote.weight(.semibold))
                                .lineLimit(1)
                            if meal.shared {
                                Image(systemName: "person.2.fill")
                                    .font(.caption2)
                                    .accessibilityHidden(true)
                            }
                        }
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(meal.spoken)
            }
        }
        // Hidden when the widget is shown on a locked device.
        .privacySensitive()
    }
}

/// At Counts only: how many meals are planned today, and no titles.
private struct MealCountLine: View {
    let text: String?

    var body: some View {
        if let text {
            Label(text, systemImage: "fork.knife")
                .font(.caption)
                .labelStyle(.titleAndIcon)
                .privacySensitive()
        }
    }
}

private extension Dictionary where Key == String, Value == CGColor {
    func colour(for calendarID: String) -> Color {
        self[calendarID].map { Color(cgColor: $0) } ?? Color.accentColor
    }
}

// MARK: - Sizes

private struct SmallBoard: View {
    let board: WidgetBoard
    let colours: [String: CGColor]
    var meals: [WidgetMeal] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(board.weekday.uppercased())
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Brand.tileInk)
                    .widgetAccentable()
                Spacer(minLength: 4)
                Text(board.dayNumber)
                    .font(.system(.title2, design: .serif, weight: .bold))
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([board.weekday + " " + board.dayNumber, board.person, board.weekName].compactMap { $0 }.joined(separator: ", "))
            if let subtitle = board.subtitle {
                Text(subtitle)
                    .font(.caption)
                    .lineLimit(1)
            }
            ViewThatFits(in: .vertical) {
                if !meals.isEmpty {
                    // The next meal takes the all-day chip's place when both won't fit.
                    VStack(alignment: .leading, spacing: 6) {
                        AllDayChips(board: board, colours: colours, count: 1)
                        Upcoming(board: board, colours: colours, maxRows: 1)
                        MealRows(meals: meals, count: 1)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Upcoming(board: board, colours: colours, maxRows: 1)
                        MealRows(meals: meals, count: 1)
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    AllDayChips(board: board, colours: colours, count: 1)
                    Upcoming(board: board, colours: colours, maxRows: 2)
                }
                VStack(alignment: .leading, spacing: 6) {
                    AllDayChips(board: board, colours: colours, count: 1)
                    Upcoming(board: board, colours: colours, maxRows: 1)
                }
                Upcoming(board: board, colours: colours, maxRows: 1)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct MediumBoard: View {
    let board: WidgetBoard
    let colours: [String: CGColor]
    var checkIns: [LockScreenCheckIn] = []
    var meals: [WidgetMeal] = []
    var mealCount: String?

    /// Today's, or tomorrow's once today's are over: the medium size leaves the day after to the large.
    private var today: [WidgetMeal] {
        let left = meals.filter { !$0.label.hasPrefix("Tomorrow") }
        return left.isEmpty ? meals : left
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                DateBlock(board: board)
                // Under the date there is room for two things: a meal comes before a second chip.
                ViewThatFits(in: .vertical) {
                    VStack(alignment: .leading, spacing: 6) {
                        AllDayChips(board: board, colours: colours, count: checkIns.isEmpty && meals.isEmpty ? 2 : 1)
                        CheckInTicks(items: checkIns, count: 1)
                        MealRows(meals: today, count: 3)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        CheckInTicks(items: checkIns, count: 1)
                        MealRows(meals: today, count: 3)
                    }
                    MealRows(meals: today, count: 3)
                    MealRows(meals: today, count: 2)
                    MealRows(meals: today, count: 1)
                }
                MealCountLine(text: mealCount)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            Upcoming(board: board, colours: colours, maxRows: 3)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

private struct LargeBoard: View {
    let board: WidgetBoard
    let colours: [String: CGColor]
    var checkIns: [LockScreenCheckIn] = []
    var meals: [WidgetMeal] = []
    var mealCount: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            DateBlock(board: board)
            AllDayChips(board: board, colours: colours, count: 2)
            CheckInTicks(items: checkIns, count: 2)
            MealRows(meals: meals, count: 4)
            MealCountLine(text: mealCount)
            Upcoming(board: board, colours: colours, maxRows: (checkIns.isEmpty ? 7 : 5) - min(meals.count, 4))
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct BriefingWidgetView: View {
    let entry: BriefingEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let board = entry.board {
            switch family {
            case .systemSmall:
                SmallBoard(board: board, colours: entry.colours, meals: entry.meals)
            case .systemLarge:
                LargeBoard(board: board, colours: entry.colours, checkIns: entry.checkIns, meals: entry.meals, mealCount: entry.mealCount)
            default:
                MediumBoard(board: board, colours: entry.colours, checkIns: entry.checkIns, meals: entry.meals, mealCount: entry.mealCount)
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text("Inglenook")
                    .font(.headline)
                Text(entry.message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

struct BriefingWidget: Widget {
    var body: some WidgetConfiguration {
        // The kind never changes, or widgets already on people's home screens would go blank.
        AppIntentConfiguration(kind: "InglenookBriefing", intent: WhoseDayIntent.self, provider: BriefingProvider()) { entry in
            BriefingWidgetView(entry: entry)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Family briefing")
        .description("Today and what's next, for everyone or one person. Stack a few to swipe between people.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

@main
struct InglenookWidgetBundle: WidgetBundle {
    var body: some Widget {
        BriefingWidget()
        TaskTimerLiveActivity()
    }
}

// MARK: - Previews (invented events)

#Preview("Medium, details", as: .systemMedium) {
    BriefingWidget()
} timeline: {
    BriefingEntry.sampleOnePerson
    BriefingEntry.sample
    BriefingEntry.sampleTomorrow
    BriefingEntry.sampleCounts
}

#Preview("Small", as: .systemSmall) {
    BriefingWidget()
} timeline: {
    BriefingEntry.sample
    BriefingEntry.sampleCounts
}

#Preview("Large", as: .systemLarge) {
    BriefingWidget()
} timeline: {
    BriefingEntry.sample
    BriefingEntry.sampleTomorrow
}
