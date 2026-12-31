import InglenookCore
import SwiftUI

/// The timer running on a to-do, at the top of Today and To do. Absent when none is set.
/// Plain code, no brain.
struct TaskTimerSection: View {
    @Environment(AppModel.self) private var model
    /// Home has one button on it, and Stop in the card's menu.
    var isOnHome = false
    let onError: (String) -> Void

    var body: some View {
        if let timer = model.taskTimer {
            Section {
                // Redrawn each minute from the start, so the words count down and give way to
                // "Time's up" on the minute. Words, not a ticking clock: they wrap at large text
                // sizes and VoiceOver reads them.
                TimelineView(.periodic(from: timer.started, by: 60)) { timeline in
                    TaskTimerRow(timer: timer, title: model.taskTimerReminder?.title,
                                 now: max(timeline.date, timer.started), isOnHome: isOnHome, onError: onError)
                }
            } header: {
                SectionHeader("Timer")
            }
            .lookRows()
        }
    }
}

private struct TaskTimerRow: View {
    @Environment(AppModel.self) private var model
    let timer: TaskTimer
    let title: String?
    let now: Date
    let isOnHome: Bool
    let onError: (String) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isOver: Bool { !timer.isRunning(at: now) }
    private var hasDone: Bool { model.canWriteReminders && title != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title ?? "A to-do").font(.headline)
                Text(timer.leftLabel(at: now))
                    .font(.title2.weight(.semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(reduceMotion ? nil : .default, value: timer.minutesLeft(at: now))
            }
            .accessibilityElement(children: .combine)

            if !isOver {
                // Slim, and moved by the system's own clock. The words above say the same thing.
                ProgressView(timerInterval: timer.started...timer.ends, countsDown: true) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .progressViewStyle(.linear)
                .accessibilityHidden(true)
            }

            // Side by side, or one under the other at the largest text sizes, each the full width.
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                if hasDone {
                    Button {
                        Task {
                            do { try await model.finishTimedTask() } catch { onError(error.localizedDescription) }
                        }
                    } label: {
                        Text("Done").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .foregroundStyle(Brand.onTile)
                    .accessibilityLabel("Done: \(title ?? "the to-do")")
                }
                if !isOnHome || !hasDone {
                    Button {
                        Task { await model.stopTimer() }
                    } label: {
                        // Words only: a list button with a symbol fails the audit at large sizes.
                        Text(isOver ? "Clear" : "Stop").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel(isOver ? "Clear the timer" : "Stop the timer")
                }
            }
        }
        .padding(.vertical, 4)
    }
}
