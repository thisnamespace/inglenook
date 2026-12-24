import ActivityKit
import SwiftUI
import WidgetKit

/// The timer on a task, on the Lock Screen and in the Dynamic Island. It counts down by itself;
/// once the time has passed iOS marks it stale and it says "Time's up". No buttons (rule 10).
///
/// The label is already worded for outside the lock by `TaskTimer.label`: the to-do's title at
/// Titles, times and names, and "Timer" below that. Nothing here adds to it.
struct TaskTimerLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TaskTimerAttributes.self) { context in
            TaskTimerBanner(context: context)
                // The system's own background and button colours, in light and dark.
                .activityBackgroundTint(nil)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "timer").foregroundStyle(.tint).accessibilityHidden(true)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.attributes.label).font(.headline).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if context.isOver { Text("Time's up") } else { TimerCountdown(interval: context.interval) }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if !context.isOver { TimerBar(interval: context.interval) }
                }
            } compactLeading: {
                Image(systemName: "timer").foregroundStyle(.tint).accessibilityLabel("Timer")
            } compactTrailing: {
                if context.isOver {
                    Image(systemName: "checkmark").accessibilityLabel("Time's up")
                } else {
                    TimerCountdown(interval: context.interval)
                }
            } minimal: {
                Image(systemName: "timer").foregroundStyle(.tint).accessibilityLabel("Timer")
            }
            .keylineTint(Color.accentColor)
        }
        // The same banner, drawn smaller, in the Smart Stack on Apple Watch and in CarPlay.
        .supplementalActivityFamilies([.small])
    }
}

private extension ActivityViewContext<TaskTimerAttributes> {
    var isOver: Bool {
        isStale || state.ends <= Date()
    }

    var interval: ClosedRange<Date> {
        // A range can't end before it starts, whatever the dates say.
        min(attributes.started, state.ends)...state.ends
    }
}

/// The Lock Screen banner: the task as the headline with the time left beside it, and the bar
/// underneath. `.small` is the Smart Stack on Apple Watch and CarPlay, which have less room.
private struct TaskTimerBanner: View {
    let context: ActivityViewContext<TaskTimerAttributes>
    @Environment(\.activityFamily) private var family

    private var isSmall: Bool { family == .small }

    var body: some View {
        VStack(alignment: .leading, spacing: isSmall ? 4 : 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "timer")
                    .font(.headline)
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
                Text(context.attributes.label)
                    .font(.headline)
                    .lineLimit(isSmall ? 1 : 2)
                Spacer(minLength: 8)
                if !context.isOver {
                    TimerCountdown(interval: context.interval)
                        .font(isSmall ? .headline : .title2)
                }
            }
            if context.isOver {
                Text("Time's up")
                    .font(.subheadline)
            } else {
                TimerBar(interval: context.interval)
            }
        }
        .padding(isSmall ? 8 : 16)
    }
}

/// The time left, in tabular figures, exactly as wide as the longest time it will show. A
/// counting `Text` takes all the width it is offered, so hidden figures of that length give it
/// its size, at any text size, where a fixed width would clip or leave a gap.
private struct TimerCountdown: View {
    let interval: ClosedRange<Date>

    private var widest: String {
        let seconds = interval.upperBound.timeIntervalSince(interval.lowerBound)
        if seconds >= 36000 { return "00:00:00" }
        return seconds >= 3600 ? "0:00:00" : "00:00"
    }

    var body: some View {
        Text(widest)
            .hidden()
            .overlay(alignment: .trailing) {
                Text(timerInterval: interval, countsDown: true)
                    .multilineTextAlignment(.trailing)
            }
            .monospacedDigit()
    }
}

/// How much of the time has gone, as a bar in the tint.
private struct TimerBar: View {
    let interval: ClosedRange<Date>

    var body: some View {
        ProgressView(timerInterval: interval, countsDown: true) {
            EmptyView()
        } currentValueLabel: {
            EmptyView()
        }
        .tint(Color.accentColor)
    }
}
