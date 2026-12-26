import InglenookCore
import SwiftUI

/// Find a time, from an event that clashes: a few free times of the same length for its person,
/// worked out in plain code on this device (rule 12). The days are read live and nothing is kept
/// (rule 6). Tapping a time opens the form with it filled in; nothing changes until Save.
struct ClashTimesView: View {
    @Environment(AppModel.self) private var model
    let event: FamilyEvent
    /// Told the start of the time tapped.
    let onPick: (Date) -> Void
    @State private var found: [FreeTime]?

    var body: some View {
        List {
            Section {
                if let found, found.isEmpty {
                    Text("No free time that long in the next week.")
                }
                ForEach(found ?? []) { slot in
                    Button {
                        onPick(slot.start)
                    } label: {
                        Text(Self.describe(slot))
                            .monospacedDigit()
                            .foregroundStyle(Color.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens the event at this time, to save")
                }
            } footer: {
                FooterText(footer)
            }
            .lookRows()
        }
        .lookPage()
        .navigationTitle("Find a time")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task { found = model.clashMoves(for: event) }
    }

    private var footer: String {
        let who = event.person.map { "\($0) is free" } ?? "the calendars are free"
        return "Times of the same length when \(who), from your calendars on this device. Nothing is sent or kept. Tap a time to open the event there. Nothing changes until you tap Save."
    }

    /// "Today, 17:00 to 17:45", "Tomorrow, 08:00 to 08:45" or "Monday 28 December, 08:00 to 08:45".
    /// The device's 12 or 24 hour setting decides the form of the time.
    static func describe(_ slot: FreeTime, calendar: Calendar = .current) -> String {
        let time = Date.FormatStyle.dateTime.hour().minute()
        let day: String
        if calendar.isDateInToday(slot.start) {
            day = "Today"
        } else if calendar.isDateInTomorrow(slot.start) {
            day = "Tomorrow"
        } else {
            day = slot.start.formatted(.dateTime.weekday(.wide).day().month(.wide))
        }
        return "\(day), \(slot.start.formatted(time)) to \(slot.end.formatted(time))"
    }
}
