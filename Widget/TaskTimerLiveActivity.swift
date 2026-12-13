import ActivityKit
import SwiftUI
import WidgetKit

/// The timer on a task, on the Lock Screen and in the Dynamic Island. It counts down by itself;
/// once the time has passed iOS marks it stale and it says "Time's up". No buttons (rule 10).
struct TaskTimerLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TaskTimerAttributes.self) { context in
            HStack(spacing: 12) {
                Image(systemName: "timer")
                    .font(.title2)
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.attributes.label)
                        .font(.headline)
                        .lineLimit(2)
                    if isOver(context) {
                        Text("Time's up")
                    } else {
                        ProgressView(timerInterval: context.attributes.started...context.state.ends, countsDown: true) {
                            EmptyView()
                        } currentValueLabel: {
                            EmptyView()
                        }
                    }
                }
                Spacer(minLength: 0)
                if !isOver(context) { countdown(context).font(.title2.monospacedDigit()) }
            }
            .padding()
            .activityBackgroundTint(nil)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "timer").foregroundStyle(.tint).accessibilityHidden(true)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.attributes.label).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if isOver(context) { Text("Time's up") } else { countdown(context).monospacedDigit() }
                }
            } compactLeading: {
                Image(systemName: "timer").foregroundStyle(.tint).accessibilityLabel("Timer")
            } compactTrailing: {
                if isOver(context) {
                    Image(systemName: "checkmark").accessibilityLabel("Time's up")
                } else {
                    countdown(context).monospacedDigit().frame(maxWidth: 52)
                }
            } minimal: {
                Image(systemName: "timer").foregroundStyle(.tint).accessibilityLabel("Timer")
            }
        }
    }

    private func isOver(_ context: ActivityViewContext<TaskTimerAttributes>) -> Bool {
        context.isStale || context.state.ends <= Date()
    }

    private func countdown(_ context: ActivityViewContext<TaskTimerAttributes>) -> some View {
        Text(timerInterval: context.attributes.started...context.state.ends, countsDown: true)
            .multilineTextAlignment(.trailing)
    }
}
