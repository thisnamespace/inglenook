import InglenookCore
import SwiftUI

/// One event, opened from its row to read: what it is and when, whose and where, then a clash,
/// then what can be done with it, then which calendar and its notes. Nothing
/// here changes it. Edit and Move, where Inglenook may change the event, open the form over it, so Cancel comes
/// back here. Saving there, or deleting it, closes both. It shows the
/// event as it was read from the calendar, and keeps no copy (rule 6).
struct EventDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    let event: FamilyEvent
    /// Whether Inglenook may change it.
    let mayChange: Bool
    /// The clashes of the week the event is in. Nil for those of the week Inglenook holds.
    var clashes: [Clash]?
    /// Told when it now starts, once it is saved.
    var onSaved: ((Date) -> Void)?
    /// Deletes it, once the question has been answered here. Nil where the screen behind has no room to offer Undo.
    var onDelete: ((EventDelete) -> Void)?
    /// The form, over this: Edit, or a new time for a clash.
    @State private var form: EditorSeed?
    /// It was saved or deleted on the form, so this goes with it: what it shows is out of date.
    @State private var isOver = false
    /// Asked about, before it is deleted.
    @State private var deleting: FamilyEvent?
    /// A person picked under "Who is it for?" for a repeating event, while the card asks whether
    /// it is every day of it or only this one.
    @State private var pickedOwner: FamilyProfile.ID?
    @State private var askingOwnerDays = false

    private var clash: String? { EventRowStyle.clashLine(for: event, in: clashes ?? model.clashes) }
    private var leaveBy: String? { model.leaveBy(for: event).map { LeaveByPlanner.label($0, time: CheckInText.time) } }
    private var place: String? { trimmed(event.location) }
    private var notes: String? { trimmed(event.notes) }
    /// For an event in several calendars, or twice in one: shown once here, and what a change or delete reaches.
    private var copiesLine: String? { event.copiesLine }

    var body: some View {
        NavigationStack {
            List {
                // What it is, when, whose and where, in one card.
                let choosesOwner = model.mayChooseOwner(of: event)
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(event.title).font(.title2.bold())
                        ForEach(whenLines, id: \.self) { line in
                            Text(line).monospacedDigit()
                        }
                    }
                    .padding(.vertical, 4)
                    .accessibilityElement(children: .combine)
                    // Whose it is only says something once the family has people, as on the row.
                    // Who it is for, chosen here when its calendar is no one's. Kept in the vault as
                    // the event's id and the profile, listed in What Inglenook knows (rule 6).
                    if choosesOwner {
                        ownerPicker
                    } else if !model.vault.people.isEmpty {
                        ValueRow("Who", value: EventRowStyle.names(for: event))
                    }
                    if let place {
                        Label(place, systemImage: "mappin.and.ellipse")
                            .textSelection(.enabled)
                            .accessibilityLabel("Where: \(place)")
                    }
                }
                .lookRows()

                EventDayRows(event: event)

                // The clash, whole: the rows on Today and the Board shorten the other title, and
                // here it is said in full.
                if clash != nil || leaveBy != nil {
                    Section {
                        if let clash { NoticeRow(clash, kind: .warning) }
                        if let leaveBy { NoticeRow(leaveBy) }
                    }
                    .lookRows()
                }

                WayRows(event: event)

                // What can be done, together in one card: Edit, Directions, and Find a time and Move
                // on a clash. Rows, not buttons in the bar: the bar's glass fails the audit's
                // contrast check. A maps app opens only on the tap of a way of travelling (rule 1).
                // Find a time and Move are plain code (rule 12); both open the form, and the change
                // is the user's own Save. Move shows once the event can be changed.
                let fixesClash = clash != nil && (mayChange || !model.canWriteCalendar)
                if mayChange || place != nil || fixesClash || model.offersAskAbout(.event) {
                    Section {
                        if mayChange {
                            Button("Edit") { form = EditorSeed(editing: event) }
                                .accessibilityHint("Opens it to change")
                        }
                        if place != nil {
                            DirectionsMenu(event: event, fillsRow: true)
                        }
                        if fixesClash {
                            NavigationLink("Find a time") {
                                ClashTimesView(event: event) { start in form = EditorSeed(moving: event, to: start) }
                            }
                            .accessibilityHint("Lists free times of the same length")
                            if mayChange {
                                Button("Move") { form = EditorSeed(moving: event) }
                                    .accessibilityHint("Opens it with its time ready to change")
                            }
                        }
                        AskAboutRow(subject: model.thisOne(event), goesBack: true)
                    }
                    .lookRows()
                }

                ShowFamilyAsSection(event: event)

                // Which calendar, then the notes. The same event in several calendars is shown
                // once, and says which (`SameEvent`). An event in a calendar nothing in Inglenook
                // changes, a subscribed or birthday one, says so last, as the footer.
                let readOnlyHere = !mayChange && model.canWriteCalendar
                if !event.calendarTitles.isEmpty || copiesLine != nil || notes != nil || readOnlyHere {
                    Section {
                        if event.calendarTitles.count > 1 {
                            ValueRow("In", value: EventRowStyle.list(event.calendarTitles))
                        } else if !event.calendarTitle.isEmpty {
                            ValueRow("Calendar", value: event.calendarTitle)
                        }
                        if let copiesLine {
                            NoticeRow(copiesLine)
                        }
                        if let notes {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Notes").font(.footnote).foregroundStyle(Brand.inkMuted)
                                Text(notes).textSelection(.enabled)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    } footer: {
                        if readOnlyHere {
                            FooterText("Read only: its calendar can't be changed from this device.")
                        }
                    }
                    .lookRows()
                }

                // Calendars are read only in Inglenook: says so, with the change in place or one
                // tap away. A clash offers the change itself, as the form does, so Move can follow.
                if !mayChange && !model.canWriteCalendar {
                    Section {
                        AllowWritingRows(id: .calendar, always: clash != nil)
                    }
                    .lookRows()
                }

                if mayChange, onDelete != nil {
                    Section { DangerButton("Delete event") { deleting = event } }
                        .lookRows()
                }
            }
            .lookPage()
            .asksToDelete($deleting) { asked in
                onDelete?(asked)
                dismiss()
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
            .wayOut(.close)
        }
        .sheet(item: $form, onDismiss: { if isOver { dismiss() } }) { seed in
            EventEditorView(seed: seed, onDelete: onDelete.map { delete -> (EventDelete) -> Void in
                { asked in
                    isOver = true
                    delete(asked)
                }
            }, onSaved: { start in
                isOver = true
                onSaved?(start)
            })
            .talksInFront()
        }
        // Full height: at half height the day behind shows cut off above the sheet, and the
        // audit reports those rows as clipped.
        .presentationDetents([.large])
        // Page-sized on an iPad, as its form is: as a form sheet its last rows were cut.
        .presentationSizing(.page)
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
