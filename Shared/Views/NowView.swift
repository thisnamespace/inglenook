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
/// Plain code, no brain (rule 12). A focus screen, not a list: the time, then three blocks in
/// order of what matters, in one centred column.
struct NowView: View {
    @Environment(AppModel.self) private var model
    @State private var now = Date()
    @State private var checkIn: CheckIn?
    @State private var message: String?

    /// Every timed event on now, the one that ends first at the top. `NowFocus` picks only that
    /// first one; these are the same events Today already holds.
    private var onNow: [FamilyEvent] {
        model.events
            .filter { !$0.isAllDay && $0.start <= now && $0.end > now }
            .sorted { ($0.end, $0.id) < ($1.end, $1.id) }
    }

    var body: some View {
        let focus = model.nowFocus(now: now)
        let current = onNow
        NavigationStack {
            ScrollView {
                VStack(spacing: 36) {
                    // A display title, as the Board's date is (docs/design/brand.md).
                    Text(now.formatted(.dateTime.hour().minute()))
                        .font(BrandLook.shared.display(.largeTitle, weight: .semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .accessibilityLabel("Now, \(now.formatted(.dateTime.hour().minute()))")
                        .accessibilityAddTraits(.isHeader)

                    if focus.isEmpty && current.isEmpty {
                        EmptyState(title: "Nothing right now", systemImage: "leaf",
                                   message: "Nothing is on, and nothing is waiting to be done.")
                    }

                    if !current.isEmpty {
                        block("On now") {
                            VStack(spacing: 20) {
                                ForEach(current) { event in
                                    VStack(spacing: 4) {
                                        Text(event.title).font(.title2.bold())
                                        if let person = event.person {
                                            Text(person).font(.subheadline).foregroundStyle(Brand.inkMuted)
                                        }
                                        Text("Until \(event.end.formatted(.dateTime.hour().minute()))")
                                            .foregroundStyle(Brand.inkMuted)
                                        if let left = DayTimeline.remaining(event, now: now) {
                                            Text(left).font(.subheadline.weight(.semibold)).monospacedDigit()
                                        }
                                    }
                                    .multilineTextAlignment(.center)
                                    .frame(maxWidth: .infinity)
                                    .accessibilityElement(children: .combine)
                                }
                            }
                        }
                    }

                    if let task = focus.task {
                        block("The one thing") {
                            Group {
                                switch task {
                                case .checkIn(let item):
                                    CheckInRow(checkIn: item) { checkIn = item }
                                case .reminder(let reminder):
                                    ReminderRow(reminder: reminder, onError: { message = $0 })
                                }
                            }
                            .card()
                        }
                    }

                    if let event = focus.next {
                        block("Next") {
                            EventRow(event: event, countdown: DayTimeline.countdown(event, now: now, calendar: .current))
                                .card()
                        }
                    }

                    Text("Everything else is on Home.")
                        .font(.footnote)
                        .foregroundStyle(Brand.inkMuted)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 20)
                .padding(.vertical, 24)
            }
            .undoesDeletedReminder()
            .navigationTitle("Now")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { CloseToolbarItem() }
            // Moves the time, the countdown and the one thing along while Now is on screen.
            .task {
                now = Date()
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(30))
                    now = Date()
                }
            }
            .sheet(item: $checkIn) { item in CheckInSheet(checkIn: item).talksInFront() }
            .alert("To do", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK") { message = nil }
            } message: {
                Text(message ?? "")
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 480)
        #endif
    }

    /// One of the three blocks: what it is, in the muted ink, then the thing itself.
    private func block(_ name: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(spacing: 10) {
            Text(name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Brand.inkMuted)
                .accessibilityAddTraits(.isHeader)
            content()
        }
        .frame(maxWidth: .infinity)
    }
}

private extension View {
    /// The raised surface the Board's cards use, for a row that keeps its own leading layout.
    func card() -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
    }
}
