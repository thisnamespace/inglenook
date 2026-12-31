import InglenookCore
import SwiftUI

/// Calendar's week: seven equal columns where each has room for a whole word, on a large iPad or a Mac, with
/// the day chosen in full under them, and a day under a day where they don't fit and at the largest text sizes.
/// Everyone has their colour, and every event says whose it is in words too.
///
/// This week starts with today (design pass, 26 Dec 2026, `WeekFromToday`). As a list, the days
/// gone wait in one closed row at the end, and with fewer than three days left next week's start
/// follows. As columns, all seven stay, each a card, with the days gone quieter.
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
    /// The day shown in full under the columns. Nil until one is tapped.
    @State private var chosen: Date?
    /// The least a column may be: its margins, the person's bar and "Appointment" on one line.
    @ScaledMetric(relativeTo: .footnote) private var leastColumn: CGFloat = 124
    /// The widest the list goes, as `ReadingList`'s rows do.
    @ScaledMetric(relativeTo: .body) private var readingWidth: CGFloat = 672
    private static let columnGap: CGFloat = 8

    private var calendarOn: Bool { model.vault.policy.allows(.read, on: .calendar) }
    /// Not read is not free, so no day says that nothing is on.
    private var isRead: Bool { calendarOn && !model.systemRefusesCalendars }
    private var columns: Bool {
        !typeSize.isAccessibilitySize && WeekBoard.hasColumns(width: width, least: leastColumn, gap: Self.columnGap)
    }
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
                let shown = week.day(chosen: chosen)
                // Equal, and as tall as the fullest, so the week reads as one band.
                HStack(alignment: .top, spacing: Self.columnGap) {
                    ForEach(week.days) { day in
                        WeekColumn(day: day, past: order.earlier.contains(day.date), isChosen: day.id == shown?.id, clashes: clashes, open: open) {
                            chosen = day.date
                        }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                if let shown, isRead || !shown.isEmpty {
                    WeekDaySection(day: shown, now: now, clashes: clashes, open: open, isWhole: true)
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("week-day-chosen")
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
        .frame(maxWidth: columns ? .infinity : readingWidth)
        .frame(maxWidth: .infinity)
        .onChange(of: offset) { chosen = nil }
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
            } else if isRead {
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

/// One day as a column, a card whatever is on it. A tap on its date shows it in full under the week. A day gone by
/// is quieter.
private struct WeekColumn: View {
    let day: WeekBoard.Day
    let past: Bool
    let isChosen: Bool
    let clashes: [Clash]
    let open: ((FamilyEvent) -> Void)?
    let choose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: choose) { heading }
                .buttonStyle(.plain)
                .accessibilityLabel((day.isToday ? "Today, " : "") + day.date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                .accessibilityHint("Shows the day under the week")
                .accessibilityAddTraits(isChosen ? [.isHeader, .isSelected] : .isHeader)
                .accessibilityIdentifier("week-column")
            WeatherLine(day: day.date).font(.caption)
            ForEach(day.events) { event in
                OpensFromWeek(event: event, open: open) { WeekEventCard(event: event, day: day.date, clashes: clashes) }
            }
            WeekExtras(day: day, font: .caption)
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Surface.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            if isChosen { RoundedRectangle(cornerRadius: 12).strokeBorder(Brand.tileInk, lineWidth: 2) }
        }
        .accessibilityElement(children: .contain)
    }

    private var heading: some View {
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
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
        .contentShape(Rectangle())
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

/// One day under another, or the one chosen in full under the columns.
private struct WeekDaySection: View {
    let day: WeekBoard.Day
    let now: Date
    let clashes: [Clash]
    let open: ((FamilyEvent) -> Void)?
    /// With when each thing ends and where it is, and saying so when nothing is on.
    var isWhole = false

    var body: some View {
        BoardSection((day.isToday ? "Today, " : "") + day.date.formatted(.dateTime.weekday(.wide).day().month(.wide))) {
            VStack(alignment: .leading, spacing: 12) {
                WeatherLine(day: day.date).font(.subheadline)
                if isWhole, day.isEmpty { Text("Nothing on").foregroundStyle(Brand.inkMuted) }
                ForEach(day.events) { event in
                    if event.id != day.events.first?.id { Divider() }
                    OpensFromWeek(event: event, open: open) {
                        DayEventLine(event: event, now: now, scale: .list, clashes: clashes, showsEnd: isWhole, showsPlace: isWhole, day: day.date)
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
