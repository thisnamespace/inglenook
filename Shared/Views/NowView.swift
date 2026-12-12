import InglenookCore
import SwiftUI

extension AppModel {
    /// What the Now view shows. Read from what Today already holds: nothing new is fetched or kept.
    func nowFocus(now: Date = Date()) -> NowFocus {
        NowFocus.pick(events: events, checkIns: checkIns, log: vault.checkInLog,
                      reminders: remindersOn ? reminders : [], now: now, calendar: .current)
    }
}

/// Now: what is on, the one thing to do, and what comes next. The rest of the day stays on Today.
/// Plain code, no brain (rule 12).
struct NowView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var now = Date()
    @State private var checkIn: CheckIn?
    @State private var message: String?

    var body: some View {
        let focus = model.nowFocus(now: now)
        NavigationStack {
            List {
                if focus.isEmpty {
                    Section {
                        EmptyState(title: "Nothing right now", systemImage: "leaf",
                                   message: "Nothing is on, and nothing is waiting to be done.")
                    }
                }

                if let event = focus.current {
                    Section {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(event.title).font(.title3.weight(.semibold))
                            if let person = event.person { Text(person).font(.footnote) }
                            Text("Until \(event.end.formatted(date: .omitted, time: .shortened))")
                            if let left = DayTimeline.remaining(event, now: now) {
                                Text(left).font(.footnote.weight(.semibold))
                            }
                        }
                        .accessibilityElement(children: .combine)
                    } header: {
                        SectionHeader("On now")
                    }
                }

                if let task = focus.task {
                    Section {
                        switch task {
                        case .checkIn(let item):
                            CheckInRow(checkIn: item) { checkIn = item }
                        case .reminder(let reminder):
                            ReminderRow(reminder: reminder, onError: { message = $0 })
                        }
                    } header: {
                        SectionHeader("One thing to do")
                    }
                }

                if let event = focus.next {
                    Section {
                        EventRow(event: event, countdown: DayTimeline.countdown(event, now: now, calendar: .current))
                    } header: {
                        SectionHeader("Next")
                    }
                }

                Section {
                    EmptyView()
                } footer: {
                    FooterText("Everything else is on Today.")
                }
            }
            .navigationTitle("Now, \(now.formatted(date: .omitted, time: .shortened))")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
            // Moves the time, the countdown and the one thing along while Now is on screen.
            .task {
                now = Date()
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(30))
                    now = Date()
                }
            }
            .sheet(item: $checkIn) { item in CheckInSheet(checkIn: item) }
            .alert("To do", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK") { message = nil }
            } message: {
                Text(message ?? "")
            }
        }
    }
}
