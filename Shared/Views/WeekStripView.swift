import InglenookCore
import SwiftUI

/// The week at the top of Today: seven days, starting with today and the six after it, as in
/// Calendar. A tap shows that day. The row above goes a week back or on, keeping the weekday, and
/// opens Go to date; they are buttons with words VoiceOver reads, and work at any text size, where
/// a swipe would fight the strip's own sideways scroll. Today has a ring, the day on show is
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
    let onGoToDate: () -> Void
    /// Opens Now, part of Extra support. Nil when it is off, and no Now shows.
    var onNow: (() -> Void)? = nil

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var widthClass
    @ScaledMetric(relativeTo: .title3) private var disc: CGFloat = 36

    /// How many days fit across. All seven, except on an iPhone at the largest text sizes, where
    /// the strip keeps its one row and scrolls sideways instead of squeezing the numbers.
    private var across: Int {
        guard widthClass == .compact, typeSize.isAccessibilitySize else { return days.count }
        return typeSize >= .accessibility3 ? 3 : 4
    }

    var body: some View {
        VStack(spacing: 2) {
            paging
            strip
        }
    }

    /// Previous week, Go to date, Next week.
    private var paging: some View {
        HStack(spacing: 8) {
            arrow("chevron.backward", "Previous week", weeks: -1)
            Button(action: onGoToDate) {
                // Full-contrast words: the accent colour alone falls under the audit's threshold.
                Label("Go to date", systemImage: "calendar")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.primary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // Grows with the text up to a point, like the arrows beside it: at the very largest
            // sizes the words were cut ("Go t…") or took two lines above a strip that has three.
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .accessibilityHint("Opens a calendar to pick any day")
            if let onNow {
                // The word, here in the list where it grows with the text: a word in the toolbar
                // sits on glass, fails the contrast audit and doesn't grow. A crosshair there
                // read as "find me".
                Button(action: onNow) {
                    Label("Now", systemImage: "clock")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.primary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                .accessibilityLabel("Now")
                .accessibilityHint("Shows only what is on, the one thing to do, and what is next")
            }
            arrow("chevron.forward", "Next week", weeks: 1)
        }
    }

    private func arrow(_ symbol: String, _ label: String, weeks: Int) -> some View {
        Button {
            onMove(weeks)
        } label: {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.primary)
                // At least 44 points each way, the smallest area the audit accepts for a tap.
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // The arrow stops growing, so Go to date keeps the room at the largest text sizes.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityLabel(label)
        .accessibilityHint("Shows the same day of that week")
    }

    private var strip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(Array(days.enumerated()), id: \.element) { index, day in
                        cell(day)
                            // For the UI tests, which can't know the weekday's name in every language.
                            .accessibilityIdentifier("day-\(index)")
                            .containerRelativeFrame(.horizontal, count: across, spacing: 0)
                            .id(day)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .onAppear { proxy.scrollTo(selected, anchor: .center) }
            .onChange(of: selected) { _, day in
                withAnimation { proxy.scrollTo(day, anchor: .center) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Week")
    }

    private func cell(_ day: Date) -> some View {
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
