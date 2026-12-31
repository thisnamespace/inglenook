import InglenookCore
import SwiftUI

/// The week at the top of Today: seven days, starting with today and the six after it, as in
/// Calendar. A tap shows that day, and a swipe across goes a week back or on, keeping the weekday.
/// The swipe has ways round it: Previous week and Next week are actions on each day for VoiceOver
/// and arrows over it in Day for a keyboard or a pointer. Today has a ring, the day on show is
/// filled, and a dot says a day has something on. The shape says which is which, and VoiceOver
/// hears it in words.
struct WeekStripView: View {
    let days: [Date]
    let selected: Date
    let now: Date
    /// How many events each day has.
    let count: (Date) -> Int
    let onSelect: (Date) -> Void
    /// Moves a number of weeks: -1 for the week before, 1 for the week after.
    let onMove: (Int) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var widthClass
    @ScaledMetric(relativeTo: .title3) private var disc: CGFloat = 36
    /// Where the sideways scroll was as a swipe began, at the largest text sizes, so a swipe pages
    /// only from the end it is going past: until then it scrolls the days.
    @State private var edges = Edges(atStart: true, atEnd: true)
    @State private var edgesAtSwipe: Edges?

    struct Edges: Equatable {
        var atStart: Bool
        var atEnd: Bool
    }

    /// How many days fit across. All seven, except on an iPhone at the largest text sizes, where
    /// the strip keeps its one row and scrolls sideways instead of squeezing the numbers.
    private var across: Int {
        guard widthClass == .compact, typeSize.isAccessibilitySize else { return days.count }
        return typeSize >= .accessibility3 ? 3 : 4
    }

    var body: some View {
        Group {
            if across >= days.count {
                // All seven fit, so nothing scrolls, and a swipe is free to page.
                HStack(spacing: 0) {
                    ForEach(Array(days.enumerated()), id: \.element) { index, day in
                        cell(day, index: index)
                    }
                }
            } else {
                scrolling
            }
        }
        // Alongside the list's own scroll, so a drag up or down still scrolls Today.
        .simultaneousGesture(swipe)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Week")
    }

    /// A swipe mostly sideways: to the left for the week after, to the right for the week before.
    private var swipe: some Gesture {
        DragGesture(minimumDistance: 24)
            .onChanged { _ in
                if edgesAtSwipe == nil { edgesAtSwipe = edges }
            }
            .onEnded { value in
                let start = edgesAtSwipe ?? edges
                edgesAtSwipe = nil
                let across = value.translation.width
                guard abs(across) > 60, abs(across) > abs(value.translation.height) * 1.5 else { return }
                if across < 0, start.atEnd {
                    onMove(1)
                } else if across > 0, start.atStart {
                    onMove(-1)
                }
            }
    }

    private var scrolling: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(Array(days.enumerated()), id: \.element) { index, day in
                        cell(day, index: index)
                            .containerRelativeFrame(.horizontal, count: across, spacing: 0)
                            .id(day)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .onScrollGeometryChange(for: Edges.self) { geometry in
                Edges(atStart: geometry.contentOffset.x <= 1,
                      atEnd: geometry.contentOffset.x + geometry.containerSize.width >= geometry.contentSize.width - 1)
            } action: { _, now in
                edges = now
            }
            .onAppear { proxy.scrollTo(selected, anchor: .center) }
            .onChange(of: selected) { _, day in
                withAnimation { proxy.scrollTo(day, anchor: .center) }
            }
        }
    }

    private func cell(_ day: Date, index: Int) -> some View {
        let calendar = Calendar.current
        let isToday = calendar.isDate(day, inSameDayAs: now)
        let isSelected = calendar.isDate(day, inSameDayAs: selected)
        let events = count(day)
        let side = min(disc, 96)
        return Button {
            onSelect(day)
        } label: {
            VStack(spacing: 4) {
                Text(day, format: .dateTime.weekday(.abbreviated))
                    .font(.caption.weight(isToday ? .bold : .medium))
                    .foregroundStyle(isToday ? Color.primary : Brand.inkMuted)
                Text(day, format: .dateTime.day())
                    .font(.title3.weight(isToday || isSelected ? .semibold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? Brand.onTile : Color.primary)
                    .frame(minWidth: side, minHeight: side)
                    .background {
                        if isSelected {
                            Circle().fill(Color.accentColor)
                        } else if isToday {
                            Circle().strokeBorder(Color.accentColor, lineWidth: 2)
                        }
                    }
                Circle()
                    .fill(events > 0 ? Brand.inkMuted : Color.clear)
                    .frame(width: 6, height: 6)
            }
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spoken(day, events: events))
        .accessibilityHint(isSelected ? "" : "Shows this day")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        // For the UI tests, which can't know the weekday's name in every language.
        .accessibilityIdentifier("day-\(index)")
        // The swipe, for VoiceOver: on each day, since VoiceOver offers actions on what has focus.
        .accessibilityAction(named: "Previous week") { onMove(-1) }
        .accessibilityAction(named: "Next week") { onMove(1) }
    }

    /// "Today, Thursday 24 December, 2 events".
    private func spoken(_ day: Date, events: Int) -> String {
        let date = day.formatted(.dateTime.weekday(.wide).day().month(.wide))
        let count = WeekStrip.countLine(events)
        switch WeekStrip.relative(day, now: now, calendar: .current) {
        case .today: return "Today, \(date), \(count)"
        case .tomorrow: return "Tomorrow, \(date), \(count)"
        case .yesterday: return "Yesterday, \(date), \(count)"
        case .earlier, .later: return "\(date), \(count)"
        }
    }
}
