import InglenookCore
import SwiftUI

/// The Board's week: seven columns where they fit, an iPad, a Mac or a turned iPhone, and a day
/// under a day where they don't, on an upright iPhone and at the largest text sizes. Everyone has
/// their colour, and every event says whose it is in words too.
struct WeekBoardView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The page's width, which decides columns or a list.
    let width: CGFloat
    let now: Date
    @State private var offset = 0
    /// The week's events, read live as it is shown and held only while it is.
    @State private var events: [FamilyEvent] = []

    private var calendarOn: Bool { model.vault.policy.allows(.read, on: .calendar) }
    private var columns: Bool { width >= 740 && !typeSize.isAccessibilitySize }
    private var days: [Date] { WeekBoard.week(of: now, offset: offset, calendar: .current) }

    var body: some View {
        let clashes = ClashDetector.clashes(in: events)
        let week = WeekBoard.build(days: days, now: now, events: events, clashes: clashes, meals: model.meals.plan,
                                   due: model.dueItemsForOthers, facts: model.vault.memory, people: model.vault.people, calendar: .current)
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
                HStack(alignment: .top, spacing: 8) {
                    ForEach(week.days) { WeekColumn(day: $0, clashes: clashes) }
                }
            } else {
                ForEach(week.days) { WeekDaySection(day: $0, now: now, clashes: clashes) }
            }
            if week.days.contains(where: { model.weather(on: $0.date) != nil }) { AppleWeatherLink() }
        }
        .onChange(of: days, initial: true) { _, days in read(days) }
        // Again when the calendar changes, and when it is switched on.
        .onChange(of: model.events) { _, _ in read(days) }
        .onChange(of: calendarOn) { _, _ in read(days) }
    }

    private func read(_ days: [Date]) {
        guard calendarOn, let first = days.first, let last = days.last,
              let end = Calendar.current.date(byAdding: .day, value: 1, to: last) else { return events = [] }
        events = model.vault.onlyMe.forOthers(model.events(from: first, to: end))
    }

    private var title: String {
        if offset == 0 { return "This week" }
        guard let first = days.first, let last = days.last else { return "Week" }
        let sameMonth = Calendar.current.isDate(first, equalTo: last, toGranularity: .month)
        let from = sameMonth ? first.formatted(.dateTime.day()) : first.formatted(.dateTime.day().month(.wide))
        return "\(from) to \(last.formatted(.dateTime.day().month(.wide)))"
    }
}

/// One day as a column.
private struct WeekColumn: View {
    let day: WeekBoard.Day
    let clashes: [Clash]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Text(day.date, format: .dateTime.weekday(.abbreviated))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(day.isToday ? Brand.tileInk : Brand.inkMuted)
                Text(day.date, format: .dateTime.day())
                    .font(.system(.title2, design: .serif, weight: day.isToday ? .bold : .semibold))
                // In words as well as weight, so today doesn't rest on how bold a number is.
                if day.isToday { Text("Today").font(.caption.weight(.semibold)).foregroundStyle(Brand.tileInk) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isHeader)
            .accessibilityLabel((day.isToday ? "Today, " : "") + day.date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
            WeatherLine(day: day.date).font(.caption)
            ForEach(day.events) { WeekEventCard(event: $0, day: day.date, clashes: clashes) }
            WeekExtras(day: day, font: .caption)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(8)
        .background(Surface.card, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .contain)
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
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel("\(time), \(event.title), \(name)" + (clash ? ", clashes" : ""))
    }
}

/// One day under another.
private struct WeekDaySection: View {
    let day: WeekBoard.Day
    let now: Date
    let clashes: [Clash]

    var body: some View {
        BoardSection((day.isToday ? "Today, " : "") + day.date.formatted(.dateTime.weekday(.wide).day().month(.wide))) {
            VStack(alignment: .leading, spacing: 12) {
                WeatherLine(day: day.date).font(.subheadline)
                if day.isEmpty { Text("Nothing on").foregroundStyle(Brand.inkMuted) }
                ForEach(day.events) { event in
                    if event.id != day.events.first?.id { Divider() }
                    DayEventLine(event: event, now: now, scale: .list, clashes: clashes, day: day.date)
                        .accessibilityAddTraits(.isStaticText)
                }
                WeekExtras(day: day, font: .subheadline)
            }
            .boardCard()
        }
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
