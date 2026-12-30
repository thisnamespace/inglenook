import RelevanceKit
import SwiftUI
import WidgetKit

// Inglenook's complications, and its two places in the Smart Stack. They show the page the phone sent, which
// `WatchRules` made with the iPhone widget's own builder, and keep to that widget's rules: the rectangle may name the
// next event at Titles, times and names, and the circle, the corner and the line only ever count.
//
// watchOS gives neither of them a moment to run while the watch is locked, as it is off the wrist with a passcode:
// their data protection entitlement (project.yml) has it draw a placeholder instead.

@main
struct InglenookWatchWidgets: WidgetBundle {
    var body: some Widget {
        NextEventWidget()
        CheckInDueWidget()
    }
}

struct ShelfEntry: TimelineEntry {
    let date: Date
    var glance: WatchPage.Glance?
    var checkIns: [WatchPage.CheckIn] = []

    /// Invented, for the gallery and while loading.
    static let sample = ShelfEntry(
        date: Date(),
        glance: WatchPage.Glance(from: Date(), weekday: "Tuesday", day: "8", line: "2 events", events: 2, note: "Next at 17:00",
                                 rows: [WatchPage.Row(time: "17:00 – 18:00", title: "Swimming", who: "Ella", leave: "Leave by 16:40")]),
        checkIns: [WatchPage.CheckIn(checkIn: "sample", day: "2026-12-08", from: Date(), title: "Have you fed the fish?")])
}

struct ShelfProvider: TimelineProvider {
    enum About { case next, checkIns }
    let about: About

    func placeholder(in context: Context) -> ShelfEntry { .sample }

    func getSnapshot(in context: Context, completion: @escaping (ShelfEntry) -> Void) {
        completion(context.isPreview ? .sample : Self.entry(at: Date(), from: ShelfStore.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ShelfEntry>) -> Void) {
        let shelf = ShelfStore.load()
        // One for each moment the page itself says something changes. The app asks for them again when a page comes.
        completion(Timeline(entries: shelf.changes(from: Date()).map { Self.entry(at: $0, from: shelf) }, policy: .never))
    }

    /// The hour before each event, or while a check-in is asking.
    func relevance() async -> WidgetRelevance<Void> {
        let shelf = ShelfStore.load(), now = Date()
        let times = about == .next ? shelf.eventTimes(from: now) : shelf.checkInTimes(from: now)
        return WidgetRelevance(times.map { WidgetRelevanceAttribute(context: .date(from: $0.start, to: $0.end)) })
    }

    private static func entry(at date: Date, from shelf: WatchShelf) -> ShelfEntry {
        ShelfEntry(date: date, glance: shelf.glance(now: date), checkIns: shelf.checkIns(now: date, calendar: .current))
    }
}

struct NextEventWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "InglenookWatchNext", provider: ShelfProvider(about: .next)) { entry in
            NextEventView(entry: entry)
                .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("What's next")
        .description("The next event and when to leave.")
        .supportedFamilies([.accessoryRectangular, .accessoryCircular, .accessoryCorner, .accessoryInline])
    }
}

struct CheckInDueWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "InglenookWatchCheckIn", provider: ShelfProvider(about: .checkIns)) { entry in
            CheckInDueView(entry: entry)
                .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Check-in due")
        .description("Whether a check-in is waiting.")
        .supportedFamilies([.accessoryRectangular, .accessoryCircular, .accessoryCorner, .accessoryInline])
    }
}

private struct NextEventView: View {
    let entry: ShelfEntry
    @Environment(\.widgetFamily) private var family

    /// Below the rectangle: a count and a time, never a title.
    private var short: String { entry.glance?.note ?? entry.glance?.line ?? "Open Inglenook" }

    var body: some View {
        switch family {
        case .accessoryRectangular:
            rectangle
        case .accessoryCorner:
            Image(systemName: "calendar")
                .font(.title2)
                .widgetAccentable()
                .widgetLabel { Text(short).privacySensitive() }
                .accessibilityLabel(short)
        case .accessoryInline:
            Label(short, systemImage: "calendar").privacySensitive()
        default:
            CountCircle(count: entry.glance?.events, systemImage: entry.glance?.tomorrow == true ? "sunrise" : "calendar",
                        label: entry.glance?.tomorrow == true ? "Events tomorrow" : "Events today")
        }
    }

    @ViewBuilder private var rectangle: some View {
        if let glance = entry.glance {
            VStack(alignment: .leading, spacing: 0) {
                if let row = glance.rows.first {
                    Text(row.title).font(.headline).lineLimit(1).widgetAccentable()
                    Text([glance.tomorrow ? "Tomorrow" : nil, row.time, row.who].compactMap { $0 }.joined(separator: " · "))
                        .lineLimit(1)
                    if let leave = row.leave { Text(leave).lineLimit(1) }
                } else {
                    Text(glance.line).font(.headline).lineLimit(1).widgetAccentable()
                    if let note = glance.note { Text(glance.tomorrow ? "Tomorrow · \(note)" : note).lineLimit(1) }
                    if let leave = glance.leave { Text(leave).lineLimit(1) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .privacySensitive()
        } else {
            Text("Open Inglenook on your iPhone.")
        }
    }
}

private struct CheckInDueView: View {
    let entry: ShelfEntry
    @Environment(\.widgetFamily) private var family

    private var line: String {
        switch entry.checkIns.count {
        case 0: "No check-ins waiting"
        case 1: "A check-in is waiting"
        default: "\(entry.checkIns.count) check-ins waiting"
        }
    }

    var body: some View {
        switch family {
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 0) {
                Text(line).font(.headline).lineLimit(1).widgetAccentable()
                // The question, only at Titles, times and names.
                if let title = entry.checkIns.first?.title { Text(title).lineLimit(2) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .privacySensitive()
        case .accessoryCorner:
            Image(systemName: "checkmark.bubble")
                .font(.title2)
                .widgetAccentable()
                .widgetLabel { Text(line).privacySensitive() }
                .accessibilityLabel(line)
        case .accessoryInline:
            Label(line, systemImage: "checkmark.bubble").privacySensitive()
        default:
            CountCircle(count: entry.checkIns.count, systemImage: "checkmark.bubble", label: "Check-ins waiting")
        }
    }
}

/// One number under its symbol, as on the iPhone's Lock Screen.
private struct CountCircle: View {
    let count: Int?
    let systemImage: String
    let label: String

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Image(systemName: systemImage).font(.caption2.weight(.semibold))
                if let count {
                    Text("\(count)").font(.title3.weight(.semibold).monospacedDigit()).widgetAccentable().privacySensitive()
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(count.map { "\(label): \($0)" } ?? label)
    }
}
