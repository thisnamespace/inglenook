import InglenookCore
import SwiftUI
import WidgetKit

// What is due next, as a bank's "coming up" card shows it (Michael, 26 Dec 2026). It reads only
// what `LockScreenSettings.bills` holds: days, and titles at Titles, times and names. Never an
// amount: the file it reads has none.

struct BillsEntry: TimelineEntry {
    let date: Date
    let board: BillsBoard?
    /// Shown when there is no board to show.
    var message = ""
}

struct BillsProvider: TimelineProvider {
    func placeholder(in context: Context) -> BillsEntry { .sample }

    func getSnapshot(in context: Context, completion: @escaping (BillsEntry) -> Void) {
        completion(context.isPreview ? .sample : Self.entry(at: Date()))
    }

    /// One entry a day for a week, so "Tomorrow" becomes "Today" without Inglenook being opened.
    func getTimeline(in context: Context, completion: @escaping (Timeline<BillsEntry>) -> Void) {
        let calendar = Calendar.current
        let now = Date()
        let today = calendar.startOfDay(for: now)
        let days = (1...7).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
        completion(Timeline(entries: ([now] + days).map(Self.entry(at:)), policy: .atEnd))
    }

    static func entry(at date: Date) -> BillsEntry {
        let settings = LockScreenStore.load()
        guard settings.level != .off else {
            return BillsEntry(date: date, board: nil, message: "Choose what to show: open Inglenook, tap your face, then Notifications.")
        }
        return BillsEntry(date: date, board: BillsBoard.build(settings.bills ?? [], level: settings.level, now: date, calendar: .current))
    }
}

extension BillsEntry {
    /// Invented, for the widget gallery and previews.
    static let sample = BillsEntry(date: Date(), board: BillsBoard(
        lines: [.init(id: 0, title: "Council tax", when: "Tomorrow"), .init(id: 1, title: "Film service", when: "Friday"),
                .init(id: 2, title: "MOT", when: "20 March")], count: "2 bills due this week"))
    static let sampleCounts = BillsEntry(date: Date(), board: BillsBoard(lines: [], count: "1 bill due this week"))
    static let sampleOff = BillsEntry(date: Date(), board: nil, message: "Choose what to show: open Inglenook, tap your face, then Notifications.")
}

struct BillsWidgetView: View {
    let entry: BillsEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode

    /// The brand's muted ink, or the system's quieter style where every colour becomes one.
    private var muted: AnyShapeStyle {
        renderingMode == .fullColor ? AnyShapeStyle(Brand.inkMuted) : AnyShapeStyle(.secondary)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Coming up")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Brand.tileInk)
                .widgetAccentable()
            Group {
                if let board = entry.board, let next = board.lines.first {
                    content(next, rest: Array(board.lines.dropFirst()))
                } else {
                    Text(entry.board?.count ?? entry.message)
                        .font(entry.board == nil ? .footnote : .headline)
                }
            }
            // As on the briefing widget: hidden on a locked Lock Screen or in StandBy when iOS is set
            // to hide widgets' private parts (`BriefingWidget.swift` says exactly when).
            .privacySensitive()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder private func content(_ next: BillsBoard.Line, rest: [BillsBoard.Line]) -> some View {
        switch family {
        case .accessoryRectangular:
            Text(next.title).font(.headline).lineLimit(1)
            Text(next.when).font(.caption)
        case .systemMedium:
            HStack(alignment: .top, spacing: 16) {
                largest(next).frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 8) { ForEach(rest.prefix(2)) { line($0) } }
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        default:
            // As many of the next two as the text size leaves room for.
            ViewThatFits(in: .vertical) {
                ForEach([2, 1, 0], id: \.self) { count in
                    VStack(alignment: .leading, spacing: 6) {
                        largest(next)
                        ForEach(rest.prefix(count)) { line($0) }
                    }
                }
            }
        }
    }

    private func largest(_ bill: BillsBoard.Line) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(bill.title).font(.headline).lineLimit(2)
            Text(bill.when).font(.subheadline).foregroundStyle(muted)
        }
        .accessibilityElement(children: .combine)
    }

    private func line(_ bill: BillsBoard.Line) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(bill.title).font(.footnote.weight(.semibold)).lineLimit(1)
            Text(bill.when).font(.footnote).foregroundStyle(muted)
        }
        .accessibilityElement(children: .combine)
    }
}

struct BillsWidget: Widget {
    var body: some WidgetConfiguration {
        // The kind never changes, or widgets already on people's home screens would go blank.
        StaticConfiguration(kind: "InglenookBills", provider: BillsProvider()) { entry in
            BillsWidgetView(entry: entry)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Bills and renewals")
        .description("What is due next, and when. Never how much.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

#Preview("Small", as: .systemSmall) {
    BillsWidget()
} timeline: {
    BillsEntry.sample
    BillsEntry.sampleCounts
    BillsEntry.sampleOff
}

#Preview("Medium", as: .systemMedium) {
    BillsWidget()
} timeline: {
    BillsEntry.sample
    BillsEntry.sampleCounts
}

#Preview("Lock Screen", as: .accessoryRectangular) {
    BillsWidget()
} timeline: {
    BillsEntry.sample
    BillsEntry.sampleCounts
}
