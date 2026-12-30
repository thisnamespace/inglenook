import InglenookCore
import SwiftUI

/// Calendar's week: seven columns where they fit, an iPad, a Mac or a turned iPhone, and a day
/// under a day where they don't, on an upright iPhone and at the largest text sizes. Everyone has
/// their colour, and every event says whose it is in words too.
///
/// This week starts with today (design pass, 26 Dec 2026, `WeekFromToday`). As a list, the days
/// gone wait in one closed row at the end, and with fewer than three days left next week's start
/// follows. As columns, all seven stay, with the days gone quieter and today wider.
struct WeekBoardView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The page's width, which decides columns or a list.
    let width: CGFloat
    let now: Date
    /// Opens an event to read. With it the week is yours, and holds what you marked Only me. Without it, it is a
    /// week anyone in the room may see.
    var open: ((FamilyEvent) -> Void)?
    @State private var offset = 0
    /// The week's events, read live as it is shown and held only while it is.
    @State private var events: [FamilyEvent] = []
    /// "Earlier this week", closed until it is opened.
    @State private var showsEarlier = false

    private var calendarOn: Bool { model.vault.policy.allows(.read, on: .calendar) }
    private var columns: Bool { width >= 740 && !typeSize.isAccessibilitySize }
    private var days: [Date] { WeekBoard.week(of: now, offset: offset, calendar: .current) }
    private var order: WeekFromToday { WeekFromToday.of(now, offset: offset, calendar: .current) }
    /// Every day read from the calendar: the week, and next week's start where it shows.
    private var shownDays: [Date] { columns ? days : order.allDays }

    var body: some View {
        let clashes = ClashDetector.clashes(in: events)
        let week = board(days, clashes: clashes)
        let order = self.order
        VStack(alignment: .leading, spacing: 16) {
            WeekStepper(title: title, offset: $offset)
            if !calendarOn {
                SourceOffCard(id: .calendar)
            } else if model.systemRefusesCalendars {
                // Not read is not free: say so, and never "Nothing on".
                VStack(alignment: .leading, spacing: 16) { SystemRefusedRows(id: .calendar, chooseAgain: false) }.boardCard()
            } else if !week.summary.isEmpty {
                Text(week.summary.joined(separator: " "))
                    .font(.title3)
                    .accessibilityIdentifier("board.weekSummary")
            }
            if columns {
                // Seven columns, today's about 1.6 times as wide, so its titles don't break a word a line.
                // A day gone by takes about half a column, so the days left get the room (design
                // pass, round 2).
                WeightedColumns(spacing: 8, weights: week.days.map { day -> CGFloat in
                    if day.isToday { return 1.6 }
                    return order.earlier.contains(day.date) ? 0.5 : 1
                }) {
                    ForEach(week.days) { day in
                        WeekColumn(day: day, past: order.earlier.contains(day.date), clashes: clashes, open: open)
                    }
                }
            } else {
                dayCards(week.days.filter { order.ahead.contains($0.date) }, clashes: clashes)
                if !order.earlier.isEmpty {
                    DisclosureGroup(isExpanded: $showsEarlier) {
                        VStack(alignment: .leading, spacing: 16) {
                            dayCards(week.days.filter { order.earlier.contains($0.date) }, clashes: clashes)
                        }
                        .padding(.top, 8)
                    } label: {
                        Text("Earlier this week")
                            .font(.headline)
                            .foregroundStyle(Color.primary)
                    }
                    .accessibilityIdentifier("board.earlierThisWeek")
                }
                if !order.nextWeek.isEmpty {
                    Text("Next week")
                        .font(.title2.bold())
                        .foregroundStyle(Color.primary)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.top, 8)
                    let next = board(order.nextWeek, clashes: clashes)
                    dayCards(next.days, clashes: clashes)
                }
            }
            if shownDays.contains(where: { model.weather(on: $0) != nil }) { AppleWeatherLink() }
        }
        .onChange(of: shownDays, initial: true) { _, days in read(days) }
        // Again when the calendar changes, and when it is switched on.
        .onChange(of: model.events) { _, _ in read(shownDays) }
        .onChange(of: calendarOn) { _, _ in read(shownDays) }
    }

    private func board(_ days: [Date], clashes: [Clash]) -> WeekBoard {
        WeekBoard.build(days: days, now: now, events: events, clashes: clashes, meals: model.meals.plan,
                        due: model.dueItemsForOthers, facts: model.vault.memory, people: model.vault.people, calendar: .current)
    }

    /// A card for each day with something on, and one shared by empty days side by side.
    @ViewBuilder private func dayCards(_ days: [WeekBoard.Day], clashes: [Clash]) -> some View {
        ForEach(WeekBoard.cards(days), id: \.[0].id) { card in
            if card.count == 1, let day = card.first, !day.isEmpty {
                WeekDaySection(day: day, now: now, clashes: clashes, open: open)
            } else {
                EmptyDaysCard(days: card)
            }
        }
    }

    private func read(_ days: [Date]) {
        guard calendarOn, let first = days.first, let last = days.last,
              let end = Calendar.current.date(byAdding: .day, value: 1, to: last) else { return events = [] }
        events = open == nil ? model.eventsForOthers(from: first, to: end) : model.events(from: first, to: end)
    }

    private var title: String {
        if offset == 0 { return "This week" }
        guard let first = days.first, let last = days.last else { return "Week" }
        let sameMonth = Calendar.current.isDate(first, equalTo: last, toGranularity: .month)
        let from = sameMonth ? first.formatted(.dateTime.day()) : first.formatted(.dateTime.day().month(.wide))
        return "\(from) to \(last.formatted(.dateTime.day().month(.wide)))"
    }
}

/// Columns side by side, each as wide as its weight allows of the width offered. Each column is as
/// tall as its own content, top aligned.
private struct WeightedColumns: Layout {
    let spacing: CGFloat
    let weights: [CGFloat]

    private func widths(_ total: CGFloat, count: Int) -> [CGFloat] {
        let weights = (0..<count).map { $0 < self.weights.count ? self.weights[$0] : 1 }
        let room = max(0, total - spacing * CGFloat(max(0, count - 1)))
        let sum = weights.reduce(0, +)
        return weights.map { sum > 0 ? room * $0 / sum : 0 }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let total = proposal.width ?? 700
        let widths = widths(total, count: subviews.count)
        let height = zip(subviews, widths).map { $0.sizeThatFits(ProposedViewSize(width: $1, height: nil)).height }.max() ?? 0
        return CGSize(width: total, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        for (subview, width) in zip(subviews, widths(bounds.width, count: subviews.count)) {
            subview.place(at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading, proposal: ProposedViewSize(width: width, height: nil))
            x += width + spacing
        }
    }
}

/// One day as a column. A day gone by is quieter: a muted header and no card.
private struct WeekColumn: View {
    let day: WeekBoard.Day
    let past: Bool
    let clashes: [Clash]
    let open: ((FamilyEvent) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Text(day.date, format: .dateTime.weekday(.abbreviated))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(day.isToday ? Brand.tileInk : Brand.inkMuted)
                Text(day.date, format: .dateTime.day())
                    .font(BrandLook.shared.display(.title2, weight: day.isToday ? .bold : .semibold))
                    .foregroundStyle(past ? Brand.inkMuted : Color.primary)
                // In words as well as weight, so today doesn't rest on how bold a number is.
                if day.isToday { Text("Today").font(.caption.weight(.semibold)).foregroundStyle(Brand.tileInk) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isHeader)
            .accessibilityLabel((day.isToday ? "Today, " : "") + day.date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
            WeatherLine(day: day.date).font(.caption)
            ForEach(day.events) { event in
                OpensFromWeek(event: event, open: open) { WeekEventCard(event: event, day: day.date, clashes: clashes) }
            }
            WeekExtras(day: day, font: .caption)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(8)
        .background(past ? Color.clear : Surface.card, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .contain)
    }
}

/// An event in the week: a button where a tap opens it, and only words where it doesn't.
private struct OpensFromWeek<Line: View>: View {
    let event: FamilyEvent
    let open: ((FamilyEvent) -> Void)?
    @ViewBuilder let line: Line

    var body: some View {
        if let open {
            Button { open(event) } label: { line.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityHint("Opens it")
        } else {
            line.accessibilityAddTraits(.isStaticText)
        }
    }
}

/// One event in a column: a bar in its person's colour, then the time, the title and whose it is.
private struct WeekEventCard: View {
    @Environment(AppModel.self) private var model
    let event: FamilyEvent
    let day: Date
    let clashes: [Clash]

    private var time: String {
        EventDayTime.on(day, for: event, calendar: .current).words(range: false) { $0.formatted(.dateTime.hour().minute()) }
    }
    private var clash: Bool { EventRowStyle.clashLine(for: event, in: clashes) != nil }
    private var name: String { EventRowStyle.names(for: event) }

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            RoundedRectangle(cornerRadius: 2)
                .fill(Brand.person(EventRowStyle.colourSlot(for: event.person, among: model.vault.people)))
                .frame(width: 4)
            VStack(alignment: .leading, spacing: 1) {
                Text(time).font(.caption.monospacedDigit()).foregroundStyle(Brand.inkMuted)
                Text(event.title).font(.footnote.weight(.semibold)).lineLimit(4)
                Text(name).font(.caption).foregroundStyle(Brand.inkMuted)
                if clash {
                    Label("Clash", systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(Brand.emberInk)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(time), \(event.title), \(name)" + (clash ? ", clashes" : ""))
    }
}

/// One day under another.
private struct WeekDaySection: View {
    let day: WeekBoard.Day
    let now: Date
    let clashes: [Clash]
    let open: ((FamilyEvent) -> Void)?

    var body: some View {
        BoardSection((day.isToday ? "Today, " : "") + day.date.formatted(.dateTime.weekday(.wide).day().month(.wide))) {
            VStack(alignment: .leading, spacing: 12) {
                WeatherLine(day: day.date).font(.subheadline)
                ForEach(day.events) { event in
                    if event.id != day.events.first?.id { Divider() }
                    OpensFromWeek(event: event, open: open) {
                        DayEventLine(event: event, now: now, scale: .list, clashes: clashes, day: day.date)
                    }
                }
                WeekExtras(day: day, font: .subheadline)
            }
            .boardCard()
        }
    }
}

/// Empty days as one card, a line each: the day, then "Nothing on" on the same line, with the
/// weather under it where there is some. Two empty days side by side share the card.
private struct EmptyDaysCard: View {
    let days: [WeekBoard.Day]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(days) { day in
                if day.id != days.first?.id { Divider() }
                VStack(alignment: .leading, spacing: 4) {
                    // One Text, so at the largest sizes it wraps as a sentence rather than in two columns.
                    Text("\(Text(title(day)).font(.headline).foregroundStyle(Color.primary))   \(Text("Nothing on").foregroundStyle(Brand.inkMuted))")
                        .accessibilityLabel("\(title(day)), nothing on")
                        .accessibilityAddTraits(.isHeader)
                    WeatherLine(day: day.date).font(.subheadline)
                }
            }
        }
        .boardCard()
    }

    private func title(_ day: WeekBoard.Day) -> String {
        (day.isToday ? "Today, " : "") + day.date.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }
}

/// A day's weather: the symbol, the high and rain where it is likely. Nothing where there is none.
struct WeatherLine: View {
    @Environment(AppModel.self) private var model
    let day: Date

    var body: some View {
        if let weather = model.weather(on: day) {
            Label {
                Text(weather.short)
            } icon: {
                Image(systemName: weather.symbol).foregroundStyle(Brand.inkMuted)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isStaticText)
            .accessibilityLabel(weather.spoken)
        }
    }
}

/// Apple's mark and its link to where the forecast comes from, which WeatherKit asks for wherever
/// the weather shows. A link the user taps (rule 1).
struct AppleWeatherLink: View {
    var body: some View {
        if let url = URL(string: "https://weatherkit.apple.com/legal-attribution.html") {
            Link("\u{F8FF} Weather", destination: url)
                .font(.footnote)
                .frame(minHeight: 44)
                .accessibilityLabel("Apple Weather, where the forecast comes from")
        }
    }
}

/// Under a day's events: dinner, what to pack and what is due. No amounts: the Board is on show.
private struct WeekExtras: View {
    let day: WeekBoard.Day
    let font: Font

    var body: some View {
        if let dinner = day.dinner { line("Dinner: \(dinner)", "fork.knife") }
        ForEach(day.needs) { need in line("Pack for \(need.title): \(need.items.formatted(.list(type: .and)))", "bag") }
        ForEach(day.due, id: \.self) { line("Due: \($0)", "calendar.badge.clock") }
    }

    private func line(_ words: String, _ symbol: String) -> some View {
        Label {
            Text(words)
        } icon: {
            Image(systemName: symbol).foregroundStyle(Brand.inkMuted).accessibilityHidden(true)
        }
        .font(font)
        .accessibilityElement(children: .combine)
    }
}
