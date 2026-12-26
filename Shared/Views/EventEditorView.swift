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

    static func draft(of event: FamilyEvent) -> EventDraft {
        EventDraft(title: event.title, start: event.start, end: event.end, isAllDay: event.isAllDay, person: event.person,
                   location: event.location ?? "")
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
    @State private var calendarID = ""
    /// A person chosen under Who who has no calendar of their own here, so the calendar stayed as it
    /// was. Only on screen: otherwise Who is read from whose the calendar is, and nothing is kept.
    @State private var unmatchedWho: FormWho?
    @State private var error: String?
    /// Whether the event being changed is one of a series, asked of the calendar as the form opens.
    @State private var repeats = false
    @FocusState private var titleFocused: Bool
    /// Asks to delete the event being changed, once the form has closed. Nil where the screen
    /// behind has no delete to offer.
    private var onDelete: (() -> Void)?
    /// Told when the event starts, once it is saved, so Today can show that day.
    private var onSaved: ((Date) -> Void)?
    /// The form as it opened, so a lock keeps a change to an event only once there is one. Nil for
    /// a form put back after a lock, which was worth keeping then and still is.
    private let started: KeptEvent?
    /// Opened to move a clashing event: Starts and Ends come first.
    private let timeFirst: Bool
    /// The event being changed, when it is in several calendars Inglenook may change: Save then
    /// asks, on one card, whether to change every copy (`SameEvent`). Nil otherwise, and for a
    /// form put back after a lock.
    private let withCopies: FamilyEvent?
    @State private var askingCopies = false

    init(seed: EditorSeed, onDelete: (() -> Void)? = nil, onSaved: ((Date) -> Void)? = nil) {
        func kept(_ draft: EventDraft) -> KeptEvent {
            KeptEvent(existingID: seed.existing?.id, title: draft.title, location: draft.location ?? "",
                      isAllDay: draft.isAllDay, start: draft.start, end: draft.end, person: draft.person,
                      calendarID: seed.existing?.calendarID ?? "")
        }
        let opened = kept(seed.draft)
        // A move from Find a time opens with a new time, so it starts from the event as the
        // calendar has it: Save is ready, and a lock keeps the change.
        let started = seed.existing.map { kept(EditorSeed.draft(of: $0)) } ?? opened
        self.init(kept: opened, started: started, timeFirst: seed.timeFirst, onDelete: onDelete, onSaved: onSaved,
                  withCopies: seed.existing.flatMap { $0.changeableCopies.count > 1 ? $0 : nil })
    }

    /// The form as it was left when Inglenook locked.
    init(kept: KeptEvent) {
        self.init(kept: kept, started: nil)
    }

    private init(kept: KeptEvent, started: KeptEvent?, timeFirst: Bool = false, onDelete: (() -> Void)? = nil,
                 onSaved: ((Date) -> Void)? = nil, withCopies: FamilyEvent? = nil) {
        self.withCopies = withCopies
        self.onDelete = onDelete
        self.onSaved = onSaved
        self.timeFirst = timeFirst
        person = kept.person
        existingID = kept.existingID
        self.started = started
        _calendarID = State(initialValue: kept.calendarID)
        _title = State(initialValue: kept.title)
        _isAllDay = State(initialValue: kept.isAllDay)
        _start = State(initialValue: kept.start)
        _end = State(initialValue: kept.end)
        _location = State(initialValue: kept.location)
    }

    /// An event opened to change, with nothing changed yet: there is nothing for Save to do.
    private var unchanged: Bool {
        guard existingID != nil, let started else { return false }
        return kept == started
    }

    private var draft: EventDraft {
        EventDraft(title: title, start: start, end: end, isAllDay: isAllDay, person: person, location: location)
    }

    /// The event as the calendar had it when the form opened, so Save writes only what was changed.
    /// Nil for a new event, and for a form put back after a lock.
    private var original: EventDraft? {
        guard existingID != nil, let started else { return nil }
        return EventDraft(title: started.title, start: started.start, end: started.end, isAllDay: started.isAllDay,
                          person: started.person, location: started.location)
    }

    /// The form as it stands, for keeping across a lock.
    private var kept: KeptEvent {
        KeptEvent(existingID: existingID, title: title, location: location, isAllDay: isAllDay, start: start, end: end,
                  person: person, calendarID: calendarID)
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
                }

                // Moving an event that clashes: the time first, where the change is.
                if timeFirst {
                    Section {
                        timeRows
                    } footer: {
                        FooterText("Nothing changes until you tap Save.")
                    }
                }

                Section {
                    TextField("Title", text: $title)
                        .focused($titleFocused)
                    TextField("Location", text: $location)
                    if !timeFirst { timeRows }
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
                }

                // What a change does to a series is said only on an event that is one of a series.
                if existingID != nil, onDelete != nil || repeats {
                    Section {
                        if let onDelete {
                            // The second tap a delete always takes is asked by the screen behind,
                            // once this form has closed (rule 4).
                            Button("Delete event", role: .destructive) {
                                dismiss()
                                onDelete()
                            }
                        }
                    } footer: {
                        if repeats {
                            FooterText("This event repeats. Only this one is changed or deleted.")
                        }
                    }
                }

                if let error {
                    Section { Label(error, systemImage: "exclamationmark.octagon") }
                }
            }
            .navigationTitle(existingID == nil ? "New event" : "Event")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(existingID == nil ? "Add" : "Save") {
                        if withCopies != nil { askingCopies = true } else { save() }
                    }
                    .disabled(!model.canWriteCalendar || !draft.problems.isEmpty || unchanged)
                }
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
                if let existingID { repeats = model.eventRepeats(id: existingID) }
                // A new event for someone with no calendar of their own: Who still says whose it is.
                if existingID == nil, person != nil, !calendars.isEmpty, matcher.who(forCalendar: calendarID) != wanted {
                    unmatchedWho = wanted
                }
            }
            // Moving the start keeps the event's length.
            .onChange(of: start) { old, new in
                end = new.addingTimeInterval(max(end.timeIntervalSince(old), 0))
            }
            // A lock keeps the form as it is, to open again after Face ID (Michael's decision, 23 Dec 2026).
            .keepsPlaceOnLock { place in
                let now = kept
                if started.map({ now.isWorthKeeping(started: $0) }) ?? true { place.form = .event(now) }
            }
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
            _ = try model.changeEventCopies(draft, from: original ?? EditorSeed.draft(of: event), calendarID: calendarID.isEmpty ? nil : calendarID, event: event)
            onSaved?(draft.start)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func save() {
        do {
            _ = try model.addEvent(draft, from: original, calendarID: calendarID.isEmpty ? nil : calendarID, id: existingID)
            onSaved?(draft.start)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
