import InglenookCore
import SwiftUI

/// The timer running on a to-do, at the top of Today and To do. Absent when none is set.
/// Plain code, no brain.
struct TaskTimerSection: View {
    @Environment(AppModel.self) private var model
    let onError: (String) -> Void

    var body: some View {
        if let timer = model.taskTimer {
            Section {
                // Redrawn each minute from the start, so the words count down and give way to
                // "Time's up" on the minute. Words, not a ticking clock: they wrap at large text
                // sizes and VoiceOver reads them.
                TimelineView(.periodic(from: timer.started, by: 60)) { timeline in
                    TaskTimerRow(timer: timer, title: model.taskTimerReminder?.title,
                                 now: max(timeline.date, timer.started), onError: onError)
                }
            } header: {
                SectionHeader("Timer")
            }
        }
    }
}

private struct TaskTimerRow: View {
    @Environment(AppModel.self) private var model
    let timer: TaskTimer
    let title: String?
    let now: Date
    let onError: (String) -> Void

    private var isOver: Bool { !timer.isRunning(at: now) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title ?? "A to-do").font(.headline)
                Text(timer.leftLabel(at: now)).font(.title2.weight(.semibold))
                if !isOver {
                    ProgressView(timerInterval: timer.started...timer.ends, countsDown: true) {
                        EmptyView()
                    } currentValueLabel: {
                        EmptyView()
                    }
                    .accessibilityHidden(true)
                }
            }
            .accessibilityElement(children: .combine)

            HStack {
                if model.canWriteReminders, title != nil {
                    Button("Done") {
                        Task {
                            do { try await model.finishTimedTask() } catch { onError(error.localizedDescription) }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .foregroundStyle(Brand.onTile)
                    .accessibilityLabel("Done: \(title ?? "the to-do")")
                }
                Button(isOver ? "Clear" : "Stop") { Task { await model.stopTimer() } }
                    .buttonStyle(.bordered)
                    .accessibilityLabel(isOver ? "Clear the timer" : "Stop the timer")
            }
        }
        .padding(.vertical, 4)
    }
}
