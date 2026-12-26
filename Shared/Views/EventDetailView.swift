import InglenookCore
import SwiftUI

/// One event, opened from its row to read: what it is and when, then what can be done with it,
/// and Directions where it has a place, then whose, which calendar, where, and its notes. Nothing
/// here changes it. Edit, where Inglenook may change the event, opens the form. It shows the
/// event as it was read from the calendar, and keeps no copy (rule 6).
struct EventDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    let event: FamilyEvent
    /// Opens the form once this sheet has closed. Nil for an event Inglenook may not change.
    var onEdit: (() -> Void)?
    /// The clashes of the week the event is in. Nil for those of the week Inglenook holds.
    var clashes: [Clash]?
    /// Opens the form at a new time once this sheet has closed, for Find a time and Move on a clash.
    var onMove: ((EditorSeed) -> Void)?
    /// A person picked under "Who is it for?" for a repeating event, while the card asks whether
    /// it is every day of it or only this one.
    @State private var pickedOwner: FamilyProfile.ID?
    @State private var askingOwnerDays = false

    private var clash: String? { EventRowStyle.clashLine(for: event, in: clashes ?? model.clashes) }
    private var leaveBy: String? { model.leaveBy(for: event).map { LeaveByPlanner.label($0, calendar: .current) } }
    private var place: String? { trimmed(event.location) }
    private var notes: String? { trimmed(event.notes) }
    /// For an event in several calendars, or twice in one: shown once here, and what a change or delete reaches.
    private var copiesLine: String? { event.copiesLine }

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
                }

                // What can be done, straight under what it is, so at the largest text sizes Edit
                // is on the first screen and not below the clash and the notes. Rows, not buttons
                // in the bar: the bar's glass fails the audit's contrast check.
                Section {
                    if let onEdit {
                        Button("Edit") {
                            onEdit()
                            dismiss()
                        }
                        .accessibilityHint("Opens it to change")
                    }
                    if onEdit == nil {
                        if model.canWriteCalendar {
                            // Calendars may be written, so it is this event's own calendar: a
                            // subscribed or birthday one, which nothing in Inglenook changes.
                            NoticeRow("Read only: its calendar can't be changed from this device.")
                        } else {
                            // Says Calendars are read only, with the change in place or one tap away.
                            // A clash offers the change itself, as the form does, so Move can follow.
                            AllowWritingRows(id: .calendar, always: clash != nil && onMove != nil)
                        }
                    }
                }

                // Directions, in a section of their own: off Today's rows, so a row is one tap.
                // A maps app opens only on the tap of a way of travelling (rule 1).
                if place != nil {
                    Section {
                        DirectionsMenu(event: event, fillsRow: true)
                    }
                }

                if clash != nil || leaveBy != nil {
                    Section {
                        if let clash { NoticeRow(clash, kind: .warning) }
                        if let leaveBy { NoticeRow(leaveBy) }
                    }
                }

                // What to do about a clash, in plain code (rule 12). Both open the form, and the
                // change is the user's own Save. Read only is said once, under Edit above, with
                // the switch; Move shows once the event can be changed.
                if clash != nil, let onMove, onEdit != nil || !model.canWriteCalendar {
                    Section {
                        NavigationLink("Find a time") {
                            ClashTimesView(event: event) { start in
                                onMove(EditorSeed(moving: event, to: start))
                                dismiss()
                            }
                        }
                        .accessibilityHint("Lists free times of the same length")
                        if onEdit != nil {
                            Button("Move") {
                                onMove(EditorSeed(moving: event))
                                dismiss()
                            }
                            .accessibilityHint("Opens it with its time ready to change")
                        }
                    }
                }

                // Whose it is only says something once the family has people, as on the row. The
                // same event in several calendars is shown once, and says which (`SameEvent`).
                // Who it is for, chosen here when its calendar is no one's. Kept in the vault as the
                // event's id and the profile, listed in What Inglenook knows (rule 6).
                let choosesOwner = model.mayChooseOwner(of: event)
                if choosesOwner || !model.vault.people.isEmpty || !event.calendarTitles.isEmpty {
                    Section {
                        if choosesOwner {
                            ownerPicker
                        } else if !model.vault.people.isEmpty {
                            ValueRow("Who", value: EventRowStyle.names(for: event))
                        }
                        if event.calendarTitles.count > 1 {
                            ValueRow("In", value: EventRowStyle.list(event.calendarTitles))
                        } else if !event.calendarTitle.isEmpty {
                            ValueRow("Calendar", value: event.calendarTitle)
                        }
                        if let copiesLine {
                            NoticeRow(copiesLine)
                        }
                    }
                }

                if let place {
                    Section {
                        Text(place).textSelection(.enabled)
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
            }
            .confirmationDialog("Who is it for?", isPresented: $askingOwnerDays, titleVisibility: .visible) {
                Button("Every day it repeats") { setOwner(wholeSeries: true) }
                Button("Only this one") { setOwner(wholeSeries: false) }
            } message: {
                Text("This event repeats.")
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
    /// several days says where it starts and where it ends. At the largest text sizes the day is
    /// "Thu 24 Dec", so the two lines stay two and the actions stay on the first screen.
    private var whenLines: [String] {
        let day = typeSize.isAccessibilitySize
            ? Date.FormatStyle.dateTime.weekday(.abbreviated).day().month(.abbreviated)
            : Date.FormatStyle.dateTime.weekday(.wide).day().month(.wide)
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

    /// "Who is it for?": no one in particular, or one of the family's profiles. A repeating event
    /// asks whether it is every day of it or only this one.
    private var ownerPicker: some View {
        Picker("Who is it for?", selection: Binding<FamilyProfile.ID?>(
            get: { model.eventOwner(of: event)?.id },
            set: { picked in
                if picked != nil, model.eventRepeats(id: event.id) {
                    pickedOwner = picked
                    askingOwnerDays = true
                } else {
                    model.setEventOwner(picked, for: event, wholeSeries: true)
                }
            })) {
            Text(EventRowStyle.everyone).tag(FamilyProfile.ID?.none)
            ForEach(model.vault.profiles.people) { profile in
                Text(profile.name).tag(FamilyProfile.ID?.some(profile.id))
            }
        }
    }

    private func setOwner(wholeSeries: Bool) {
        guard let pickedOwner else { return }
        model.setEventOwner(pickedOwner, for: event, wholeSeries: wholeSeries)
        self.pickedOwner = nil
    }

    private func trimmed(_ text: String?) -> String? {
        let text = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? nil : text
    }
}
