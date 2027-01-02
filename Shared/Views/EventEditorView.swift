import Foundation
import InglenookCore
import SwiftUI

/// Reads a date out of a typed or spoken line with the system's date detector. It runs on the
/// device on every iPhone, with no AI model and no network.
enum PlainParser {
    static func draft(from phrase: String, people: [String], now: Date = Date()) -> EventDraft {
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue)
        let whole = NSRange(phrase.startIndex..., in: phrase)
        let match = detector?.firstMatch(in: phrase, options: [], range: whole)
        let dateText = match.flatMap { Range($0.range, in: phrase) }.map { String(phrase[$0]) }
        return QuickEntry.draft(
            from: phrase, dateText: dateText, start: match?.date, duration: match?.duration,
            people: people, now: now, calendar: .current)
    }
}

/// Wraps a draft so a sheet can be presented for it.
struct EditorSeed: Identifiable {
    let id = UUID()
    private(set) var draft: EventDraft
    /// The event being changed. Nil for a new one.
    var existing: FamilyEvent?
    /// Opened to move the event: its time comes first in the form.
    private(set) var timeFirst = false
    /// The calendar a new event opens in, such as the one the family shares. Nil for the usual one.
    var calendarID: String?

    init(draft: EventDraft) {
        self.draft = draft
    }

    /// Opens the form on an event from the calendar, to change it.
    init(editing event: FamilyEvent) {
        draft = Self.draft(of: event)
        existing = event
    }

    /// Opens the form on an event that clashes, with its time first and ready to change. A time
    /// from Find a time is filled in, at the same length; nothing changes until Save.
    init(moving event: FamilyEvent, to start: Date? = nil) {
        self.init(editing: event)
        timeFirst = true
        if let start {
            draft.start = start
            draft.end = start.addingTimeInterval(max(event.end.timeIntervalSince(event.start), 0))
        }
    }

    /// Opens the form on an event with something found for it already filled in (`EventMatcher`). The change is
    /// the person's own Save.
    init(changing event: FamilyEvent, to found: EventDraft) {
        self.init(editing: event)
        timeFirst = found.start != event.start || found.isAllDay != event.isAllDay
        draft = found
    }

    /// The event as the form opens on it. Its repeat and alerts aren't on a `FamilyEvent`: the form
    /// reads them as it opens (`AppModel.eventExtras`), and until then leaves them as they are.
    static func draft(of event: FamilyEvent) -> EventDraft {
        EventDraft(title: event.title, start: event.start, end: event.end, isAllDay: event.isAllDay, person: event.person,
                   location: event.location ?? "", notes: event.notes ?? "")
    }
}

/// The form to add an event or change one. Everything here is the user's own entry: no brain,
/// nothing to confirm.
struct EventEditorView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let person: String?
    /// The calendar event being changed. Nil for a new one.
    let existingID: String?
    @State private var title: String
    @State private var isAllDay: Bool
    @State private var start: Date
    @State private var end: Date
    @State private var location: String
    /// How it repeats. Nil until an event's own is read as the form opens: Save then leaves it.
    @State private var repeatRule: EventRepeat?
    /// Its alerts, at most two. Nil, as for `repeatRule`, until they are read.
    @State private var alerts: [EventAlert]?
    @State private var notes: String
    /// False for a form kept before it had notes, until the event's own are read: Save leaves them.
    @State private var notesKnown: Bool
    @State private var calendarID = ""
    /// A person chosen under Who who has no calendar of their own here, so the calendar stayed as it
    /// was. Only on screen: otherwise Who is read from whose the calendar is, and nothing is kept.
    @State private var unmatchedWho: FormWho?
    @State private var error: String?
    /// Whether the event being changed is one of a series, asked of the calendar as the form opens.
    @State private var repeats = false
    @FocusState private var titleFocused: Bool
    /// Deletes the event being changed, once the question has been answered here. Nil where the screen
    /// behind has no delete to offer.
    private var onDelete: ((EventDelete) -> Void)?
    /// The event being changed, to ask about deleting. Nil for a new one, and for a form put back after a lock.
    private let existing: FamilyEvent?
    @State private var deleting: FamilyEvent?
    /// Told when the event starts, once it is saved, so Today can show that day.
    private var onSaved: ((Date) -> Void)?
    /// The form as it opened, so a lock keeps a change to an event only once there is one. Nil for
    /// a form put back after a lock, which was worth keeping then and still is. State, so the
    /// repeat and alerts read as it opens become part of it.
    @State private var started: KeptEvent?
    /// For a repeating event: Save asks whether the change is for this one or this and later ones.
    @State private var askingSeries = false
    /// Opened to move a clashing event: Starts and Ends come first.
    private let timeFirst: Bool
    /// The event being changed, when it is in several calendars Inglenook may change: Save then
    /// asks, on one card, whether to change every copy (`SameEvent`). Nil otherwise, and for a
    /// form put back after a lock.
    private let withCopies: FamilyEvent?
    /// The calendar the event was in, or nil for a new one.
    private let openedInCalendar: String?
    @State private var askingCopies = false
    /// The form once it has read the event's own repeat, alerts and calendar as it opens, so only
    /// the person's own changes make Cancel ask first.
    @State private var baseline: KeptEvent?

    init(seed: EditorSeed, onDelete: ((EventDelete) -> Void)? = nil, onSaved: ((Date) -> Void)? = nil) {
        func kept(_ draft: EventDraft) -> KeptEvent {
            // A new event starts as a one-off with no alerts. One being changed reads its own as the form opens.
            let new = seed.existing == nil
            return KeptEvent(existingID: seed.existing?.id, title: draft.title, location: draft.location ?? "",
                             isAllDay: draft.isAllDay, start: draft.start, end: draft.end, person: draft.person,
                             calendarID: seed.calendarID ?? seed.existing?.calendarID ?? "",
                             repeats: draft.repeats ?? (new ? .never : nil), alerts: draft.alerts ?? (new ? [] : nil),
                             notes: draft.notes ?? "")
        }
        let opened = kept(seed.draft)
        // A move from Find a time opens with a new time, so it starts from the event as the
        // calendar has it: Save is ready, and a lock keeps the change.
        let started = seed.existing.map { kept(EditorSeed.draft(of: $0)) } ?? opened
        self.init(kept: opened, started: started, timeFirst: seed.timeFirst, onDelete: onDelete, onSaved: onSaved,
                  existing: seed.existing)
    }

    /// The form as it was left when Inglenook locked.
    init(kept: KeptEvent, onSaved: ((Date) -> Void)? = nil) {
        self.init(kept: kept, started: nil, onSaved: onSaved)
    }

    private init(kept: KeptEvent, started: KeptEvent?, timeFirst: Bool = false, onDelete: ((EventDelete) -> Void)? = nil,
                 onSaved: ((Date) -> Void)? = nil, existing: FamilyEvent? = nil) {
        self.existing = existing
        withCopies = existing.flatMap { $0.changeableCopies.count > 1 ? $0 : nil }
        openedInCalendar = kept.existingID == nil || kept.calendarID.isEmpty ? nil : kept.calendarID
        self.onDelete = onDelete
        self.onSaved = onSaved
        self.timeFirst = timeFirst
        person = kept.person
        existingID = kept.existingID
        _started = State(initialValue: started)
        _repeatRule = State(initialValue: kept.repeats)
        _alerts = State(initialValue: kept.alerts)
        _notes = State(initialValue: kept.notes ?? "")
        _notesKnown = State(initialValue: kept.notes != nil)
        _calendarID = State(initialValue: kept.calendarID)
        _title = State(initialValue: kept.title)
        _isAllDay = State(initialValue: kept.isAllDay)
        _start = State(initialValue: kept.start)
        _end = State(initialValue: kept.end)
        _location = State(initialValue: kept.location)
    }

    /// Something typed or picked would be lost by Cancel or a swipe down. A form put back after a
    /// lock always has: it was kept because it held changes.
    private var hasChanges: Bool {
        guard started != nil else { return true }
        return baseline.map { kept != $0 } ?? false
    }

    /// An event opened to change, with nothing changed yet: there is nothing for Save to do.
    private var unchanged: Bool {
        guard existingID != nil, let started else { return false }
        return kept == started
    }

    private var draft: EventDraft {
        kept.draft
    }

    /// The event as the calendar had it when the form opened, so Save writes only what was changed.
    /// Nil for a new event, and for a form put back after a lock.
    private var original: EventDraft? {
        guard existingID != nil, let started else { return nil }
        return started.draft
    }

    /// The form as it stands, for keeping across a lock.
    private var kept: KeptEvent {
        KeptEvent(existingID: existingID, title: title, location: location, isAllDay: isAllDay, start: start, end: end,
                  person: person, calendarID: calendarID, repeats: repeatRule, alerts: alerts, notes: notesKnown ? notes : nil)
    }

    /// What Save may offer: only this one, this and later ones, or both (`EventSpan`).
    private var spans: [EventSpan] {
        guard existingID != nil else { return [.thisEvent] }
        // A form put back after a lock compares with the event as the calendar has it now.
        let changesRepeat = original.map { EventEdit(draft, from: $0).repeats != nil }
            ?? (repeatRule != nil && existingID.flatMap { model.eventExtras(id: $0)?.repeats } != repeatRule)
        return EventSpan.choices(repeats: repeats, changesRepeat: changesRepeat)
    }

    var body: some View {
        let calendars = model.eventFormCalendars
        NavigationStack {
            Form {
                if !model.canWriteCalendar {
                    // The change, here: a tap is the person's own switch, and iOS asks if it hasn't.
                    Section {
                        AllowWritingRows(id: .calendar, always: true)
                    }
                    .lookRows()
                }

                // Moving an event that clashes: the time first, where the change is.
                if timeFirst {
                    Section {
                        timeRows
                    } footer: {
                        FooterText("Nothing changes until you tap Save.")
                    }
                    .lookRows()
                }

                Section {
                    TextField("Title", text: $title)
                        .focused($titleFocused)
                    TextField("Location", text: $location)
                    if !timeFirst { timeRows }
                }
                .lookRows()

                EventRepeatAlertRows(start: start, isAllDay: isAllDay, repeatRule: $repeatRule, alerts: $alerts)

                if notesKnown {
                    Section {
                        TextField("Notes", text: $notes, axis: .vertical)
                            .lineLimit(3...10)
                    } header: {
                        SectionHeader("Notes")
                    }
                    .lookRows()
                }

                if !calendars.isEmpty {
                    let matcher = model.whoMatcher(for: calendars)
                    Section {
                        WhoPicker(matcher: matcher, calendarID: $calendarID, unmatched: $unmatchedWho,
                                  preferred: model.sources.eventCalendarID(forPerson: nil, personTags: [:]))
                        Picker("Calendar", selection: Binding(
                            get: { calendarID },
                            set: { calendarID = $0; unmatchedWho = nil })) {
                            ForEach(calendars) { calendar in
                                Text(label(for: calendar, among: calendars)).tag(calendar.id)
                            }
                        }
                    } footer: {
                        if let unmatchedWho, let current = calendars.first(where: { $0.id == calendarID }) {
                            FooterText(FormWhoMatcher.note(for: unmatchedWho, reminder: false, stayingIn: current.title))
                        }
                    }
                    .lookRows()
                }

                if !calendars.isEmpty {
                    OnlyMeEventRow(calendarID: $calendarID, openedIn: calendars.first { $0.id == openedInCalendar })
                }

                // What a change does to a series is said only on an event that is one of a series.
                if existingID != nil, onDelete != nil || repeats {
                    Section {
                        // The second tap a delete always takes is asked over the form, so Cancel stays on it (rule 4).
                        if onDelete != nil, let existing { DangerButton("Delete event") { deleting = existing } }
                    } footer: {
                        if repeats {
                            FooterText("This event repeats. Save and Delete ask whether it's only this one, or this and later ones.")
                        }
                    }
                    .lookRows()
                }

                if let error {
                    Section { Label(error, systemImage: "exclamationmark.octagon") }
                    .lookRows()
                }
            }
            .navigationTitle(existingID == nil ? "New event" : "Event")
            .wayOut(.cancel(hasChanges: hasChanges))
            .saveButton(existingID == nil ? "Add" : "Save", missing: WhatIsMissing.event(draft, mayAdd: model.canWriteCalendar)) {
                // Nothing changed, so there is nothing to write.
                if unchanged { dismiss() } else if spans.contains(.futureEvents) { askingSeries = true } else { saveThisOne() }
            }
            // A repeating event: this one, or this and later ones. Undo isn't offered for either: a
            // form's Save has none.
            .confirmationDialog("Change a repeating event?", isPresented: $askingSeries, titleVisibility: .visible) {
                if spans.contains(.thisEvent) {
                    Button(EventSpan.thisEvent.title(deleting: false)) { saveThisOne() }
                }
                Button(EventSpan.futureEvents.title(deleting: false)) { save(span: .futureEvents) }
            } message: {
                Text(EventSpan.question(deleting: false, changesRepeat: !spans.contains(.thisEvent)))
            }
            .asksToDelete($deleting) { asked in
                onDelete?(asked)
                dismiss()
            }
            // The same event in several calendars: one card, and the change waits for its tap.
            .confirmationDialog("Change every copy?", isPresented: $askingCopies, titleVisibility: .visible,
                                presenting: withCopies) { event in
                Button("Change all \(event.changeableCopies.count) copies") { save(allCopiesOf: event) }
                Button("Change only \(event.calendarTitle.isEmpty ? "this one" : "in " + event.calendarTitle)") { save() }
            } message: { event in
                Text(copiesMessage(event))
            }
            .onAppear {
                // A new event starts in its title, as in Calendar. One being changed doesn't raise the keyboard.
                if existingID == nil && title.isEmpty { titleFocused = true }
                if calendarID.isEmpty {
                    calendarID = model.sources.eventCalendarID(forPerson: person, personTags: model.vault.personTags) ?? ""
                }
                let matcher = model.whoMatcher(for: calendars)
                let wanted = matcher.who(named: person)
                // The row shows a calendar the form can save to, never an empty value: the
                // person's own if they have one here.
                if !calendars.isEmpty, !calendars.contains(where: { $0.id == calendarID }) {
                    calendarID = matcher.calendar(for: wanted, current: calendarID) ?? calendars[0].id
                }
                if let existingID {
                    repeats = model.eventRepeats(id: existingID)
                    // The event's own repeat and alerts, read now. The form as it opened takes them
                    // too, so they alone are no change to save or to keep across a lock.
                    if repeatRule == nil || alerts == nil || !notesKnown, let extras = model.eventExtras(id: existingID) {
                        if repeatRule == nil { repeatRule = extras.repeats; started?.repeats = extras.repeats }
                        if alerts == nil { alerts = extras.alerts; started?.alerts = extras.alerts }
                        if !notesKnown { notes = extras.notes; notesKnown = true; started?.notes = extras.notes }
                    }
                }
                // A new event for someone with no calendar of their own: Who still says whose it is.
                if existingID == nil, person != nil, !calendars.isEmpty, matcher.who(forCalendar: calendarID) != wanted {
                    unmatchedWho = wanted
                }
                // Once, as it first opens: coming back from a picker shows it again.
                if baseline == nil { baseline = kept }
            }
            // Moving the start keeps the event's length.
            .onChange(of: start) { old, new in
                end = new.addingTimeInterval(max(end.timeIntervalSince(old), 0))
            }
            // An alert for a timed event means something else on an all-day one: only those that
            // are choices for both stay.
            .onChange(of: isAllDay) { _, allDay in
                alerts = alerts?.filter { EventAlert.choices(isAllDay: allDay).contains($0) }
            }
            // A lock keeps the form as it is, to open again after Face ID (Michael's decision, 23 Dec 2026).
            .keepsPlaceOnLock { place in
                let now = kept
                if hasChanges || started.map({ now.isWorthKeeping(started: $0) }) ?? true { place.form = .event(now) }
            }
            .lookPage()
        }
        // Page-sized on an iPad: as a form sheet at the largest text size it had room for little
        // more than the Read only note (25 Dec 2026). Every size, as the audit steps the size.
        .presentationSizing(.page)
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 380)
        #endif
    }

    @ViewBuilder private var timeRows: some View {
        Toggle("All day", isOn: $isAllDay)
        DatePicker("Starts", selection: $start, displayedComponents: isAllDay ? [.date] : [.date, .hourAndMinute])
        DatePicker("Ends", selection: $end, in: start..., displayedComponents: isAllDay ? [.date] : [.date, .hourAndMinute])
    }

    /// The calendar's own name, with whose it is. One simply called "Calendar", as a new
    /// iPhone's is, or sharing its name with another, also says which account it is in, so the
    /// row never reads "Calendar: Calendar".
    private func label(for calendar: DeviceSources.CalendarInfo, among calendars: [DeviceSources.CalendarInfo]) -> String {
        var label = calendar.title
        let plain = calendar.title.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare("Calendar") == .orderedSame
        let shared = calendars.contains { $0.id != calendar.id && $0.title == calendar.title }
        if plain || shared, !calendar.account.isEmpty { label += ", \(calendar.account)" }
        if let name = model.vault.personTags[calendar.id] { label += " (\(name))" }
        return label
    }

    /// Where the event's copies are, and which are left as they are.
    private func copiesMessage(_ event: FamilyEvent) -> String {
        var text = "It's in \(EventRowStyle.list(event.changeableCopies.map(\.calendarTitle)))."
        let fixed = event.fixedCopies.map(\.calendarTitle).filter { !$0.isEmpty }
        if !fixed.isEmpty {
            text += " \(EventRowStyle.list(fixed)) can't be changed from here, so \(fixed.count == 1 ? "its copy stays" : "their copies stay") as \(fixed.count == 1 ? "it is" : "they are")."
        }
        return text
    }

    /// The event and each copy Inglenook may change, each in its own calendar. The calendar chosen
    /// on the form applies to the event opened.
    private func save(allCopiesOf event: FamilyEvent) {
        do {
            finish(try model.changeEventCopies(draft, from: original ?? EditorSeed.draft(of: event), calendarID: calendarID.isEmpty ? nil : calendarID, event: event))
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Only this one: asks about copies first when the event is in several calendars.
    private func saveThisOne() {
        if withCopies != nil { askingCopies = true } else { save() }
    }

    /// Says what was saved, at the foot of the screen behind, and closes.
    private func finish(_ said: String, undo: (() -> Void)? = nil) {
        // First, so that a screen with words of its own for it has the last word.
        ResultDesk.shared.say(said, undo: undo)
        onSaved?(draft.start)
        dismiss()
    }

    private func save(span: EventSpan = .thisEvent) {
        do {
            let calendar = calendarID.isEmpty ? nil : calendarID
            let said: String, undo: (() -> Void)?
            if let existingID {
                (said, undo) = try model.changeEvent(draft, from: original, calendarID: calendar, id: existingID, span: span)
            } else {
                (said, undo) = (try model.addEvent(draft, from: original, calendarID: calendar, span: span), nil)
            }
            // With its day, since that may not be the day on show.
            finish("\(said), \(draft.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))", undo: undo)
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Repeat and Alert on the event form. Repeat offers the chore form's choices; a rule set in
/// Calendar that Inglenook doesn't offer shows as "Repeats" and is kept. Alerts are at most two,
/// as Calendar has. Hidden until an event's own are read as the form opens.
struct EventRepeatAlertRows: View {
    let start: Date
    let isAllDay: Bool
    @Binding var repeatRule: EventRepeat?
    @Binding var alerts: [EventAlert]?

    var body: some View {
        if let rule = repeatRule, let chosen = alerts {
            Section {
                Picker("Repeat", selection: Binding(
                    get: { rule.kind },
                    set: { repeatRule = EventRepeat($0, until: rule.until) })) {
                    ForEach(ReminderRepeat.choices, id: \.self) { Text($0.label).tag($0) }
                    if rule.kind == .other { Text(ReminderRepeat.other.label).tag(ReminderRepeat.other) }
                }
                if rule.repeats, rule.kind != .other {
                    Toggle("End repeat", isOn: Binding(
                        get: { rule.until != nil },
                        set: { on in
                            let day = Calendar.current.date(byAdding: .month, value: 1, to: start) ?? start
                            repeatRule = EventRepeat(rule.kind, until: on ? day : nil)
                        }))
                    if let until = rule.until {
                        DatePicker("Last day", selection: Binding(
                            get: { until },
                            set: { repeatRule = EventRepeat(rule.kind, until: $0) }),
                                   in: Calendar.current.startOfDay(for: start)..., displayedComponents: [.date])
                    }
                }
                alertPicker("Alert", index: 0, in: chosen)
                if !chosen.isEmpty {
                    alertPicker("Second alert", index: 1, in: chosen)
                }
            } footer: {
                if rule.kind == .other {
                    FooterText("It repeats in a way set in Calendar. Inglenook keeps it as it is.")
                }
            }
            .lookRows()
        }
    }

    /// One alert, or None. An alert set in Calendar that isn't a choice here is still offered, so
    /// it shows as it is and stays unless changed.
    private func alertPicker(_ label: String, index: Int, in chosen: [EventAlert]) -> some View {
        let current = index < chosen.count ? chosen[index] : nil
        var options = EventAlert.choices(isAllDay: isAllDay)
        if let current, !options.contains(current) { options.append(current) }
        return Picker(label, selection: Binding<EventAlert?>(
            get: { current },
            set: { picked in
                var next = chosen
                if let picked {
                    if index < next.count { next[index] = picked } else { next.append(picked) }
                } else if index < next.count {
                    next.remove(at: index)
                }
                var seen: [EventAlert] = []
                for alert in next where !seen.contains(alert) { seen.append(alert) }
                alerts = Array(seen.prefix(EventAlert.most))
            })) {
            Text("None").tag(EventAlert?.none)
            ForEach(options, id: \.self) { Text($0.label(isAllDay: isAllDay)).tag(EventAlert?.some($0)) }
        }
    }
}
