import InglenookCore
import SwiftUI

/// One event, opened from its row to read: what it is, when, whose, which calendar, where, and
/// its notes. Nothing here changes it. Edit, where Inglenook may change the event, opens the form.
/// It shows the event as it was read from the calendar, and keeps no copy (rule 6).
struct EventDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    let event: FamilyEvent
    /// Opens the form once this sheet has closed. Nil for an event Inglenook may not change.
    var onEdit: (() -> Void)?

    private var clash: String? { EventRowStyle.clashLine(for: event, in: model.clashes) }
    private var leaveBy: String? { model.leaveBy(for: event).map { LeaveByPlanner.label($0, calendar: .current) } }
    private var place: String? { trimmed(event.location) }
    private var notes: String? { trimmed(event.notes) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(event.title).font(.title2.bold())
                        ForEach(whenLines, id: \.self) { line in
                            Text(line).monospacedDigit()
                        }
                    }
                    .padding(.vertical, 4)
                    .accessibilityElement(children: .combine)
                    if let clash { NoticeRow(clash, kind: .warning) }
                    if let leaveBy { NoticeRow(leaveBy) }
                }

                Section {
                    // Whose it is only says something once the family has people, as on the row.
                    if !model.vault.people.isEmpty {
                        ValueRow("Who", value: EventRowStyle.name(for: event.person))
                    }
                    if !event.calendarTitle.isEmpty {
                        ValueRow("Calendar", value: event.calendarTitle)
                    }
                } footer: {
                    if onEdit == nil {
                        TipText("This event can't be changed here. Its calendar is read only, or Calendars is set to Read in Settings, Connections.")
                    }
                }

                if let place {
                    Section {
                        Text(place).textSelection(.enabled)
                        DirectionsMenu(event: event)
                    } header: {
                        SectionHeader("Place")
                    }
                }

                if let notes {
                    Section {
                        Text(notes).textSelection(.enabled)
                    } header: {
                        SectionHeader("Notes")
                    }
                }

                // A row, not a button in the bar: the bar's glass fails the audit's contrast check.
                if let onEdit {
                    Section {
                        Button("Edit") {
                            onEdit()
                            dismiss()
                        }
                        .accessibilityHint("Opens it to change")
                    }
                }
            }
            .navigationTitle("Event")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                CloseToolbarItem()
            }
        }
        // Full height: at half height the day behind shows cut off above the sheet, and the
        // audit reports those rows as clipped.
        .presentationDetents([.large])
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 380)
        #endif
    }

    /// The day, then the time: "Thursday 24 December", "16:00 to 16:45". One that runs over
    /// several days says where it starts and where it ends.
    private var whenLines: [String] {
        let day = Date.FormatStyle.dateTime.weekday(.wide).day().month(.wide)
        // The device's 12 or 24 hour setting decides the form.
        let time = Date.FormatStyle.dateTime.hour().minute()
        let sameDay = Calendar.current.isDate(event.end, inSameDayAs: event.start)
        if event.isAllDay {
            let days = sameDay ? event.start.formatted(day) : "\(event.start.formatted(day)) to \(event.end.formatted(day))"
            return [days, "All day"]
        }
        if event.end <= event.start {
            return [event.start.formatted(day), event.start.formatted(time)]
        }
        if sameDay {
            return [event.start.formatted(day), "\(event.start.formatted(time)) to \(event.end.formatted(time))"]
        }
        return ["\(event.start.formatted(day)), \(event.start.formatted(time))",
                "to \(event.end.formatted(day)), \(event.end.formatted(time))"]
    }

    private func trimmed(_ text: String?) -> String? {
        let text = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? nil : text
    }
}
