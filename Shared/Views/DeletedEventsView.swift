import InglenookCore
import SwiftUI

// Events deleted in Inglenook, to put back for 30 days (`DeletedEvents`). Opened from What Inglenook knows, and from the
// foot of Calendar while something is in it.

/// "Friday 8 January at 09:00", or the day and "all day".
private func whenItIs(_ event: DeletedEvent) -> String {
    let start = event.times().start, day = start.asHeading(now: Date())
    return event.isAllDay ? day + ", all day" : day + " at " + start.formatted(.dateTime.hour().minute())
}

private func whenItGoes(_ event: DeletedEvent) -> String {
    "Goes on " + DeletedEvents.goes(event).formatted(.dateTime.day().month(.wide))
}

struct DeletedEventsView: View {
    @Environment(AppModel.self) private var model
    @State private var isClearing = false

    var body: some View {
        let events = model.vault.deletedEvents.newestFirst
        Form {
            if events.isEmpty {
                EmptyState(title: "Nothing here", systemImage: "trash", message: "An event you delete in Inglenook is here for \(DeletedEvents.days) days.")
            } else {
                Section {
                    ForEach(events) { event in
                        NavigationLink { DeletedEventView(id: event.id) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(event.title)
                                Text(whenItIs(event)).font(.footnote).foregroundStyle(Brand.inkMuted)
                                if !event.calendarName.isEmpty { Text(event.calendarName).font(.footnote).foregroundStyle(Brand.inkMuted) }
                                Text(whenItGoes(event)).font(.footnote).foregroundStyle(Brand.inkMuted)
                            }
                            .accessibilityElement(children: .combine)
                        }
                        .accessibilityIdentifier("deleted-event")
                    }
                } footer: {
                    FooterText(DeletedEvents.known)
                }
                .lookRows()
                Section {
                    DangerButton("Clear") { isClearing = true }
                        .accessibilityIdentifier("deleted-events-clear")
                }
                .lookRows()
            }
        }
        .confirmationDialog("Clear Recently deleted?", isPresented: $isClearing, titleVisibility: .visible) {
            Button("Clear", role: .destructive) { model.update { $0.deletedEvents.clear() } }
        } message: {
            Text("They can't be put back after this.")
        }
        .saysWhatHappened()
        .pushedTitle("Recently deleted events")
        .lookPage()
    }
}

/// One of them, with what won't come back with it.
struct DeletedEventView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let id: DeletedEvent.ID
    /// Where it goes, when the calendar it was in has gone or can't be changed.
    @State private var calendarID: String?
    @State private var outcome: AppModel.PutBackOutcome?
    @State private var isDeleting = false

    var body: some View {
        Form {
            if let event = model.vault.deletedEvents[id] {
                details(event)
                lost(event)
                actions(event)
            } else {
                EmptyState(title: "It isn't here any more", systemImage: "trash", message: "It was put back or deleted, or its \(DeletedEvents.days) days were up.")
            }
        }
        .confirmationDialog("Delete it now?", isPresented: $isDeleting, titleVisibility: .visible) {
            Button("Delete now", role: .destructive, action: remove)
        } message: {
            Text("It can't be put back after this.")
        }
        .pushedTitle("Deleted event")
        .lookPage()
    }

    private func details(_ event: DeletedEvent) -> some View {
        Section {
            Text(event.title).font(.headline)
            Text(whenItIs(event))
            if let location = event.location, !location.isEmpty { Text(location) }
            if !event.calendarName.isEmpty { ValueRow("Calendar", value: event.calendarName) }
            if let notes = event.notes, !notes.isEmpty { Text(notes) }
        } footer: {
            FooterText(whenItGoes(event) + ".")
        }
        .lookRows()
    }

    private func lost(_ event: DeletedEvent) -> some View {
        Section {
            ForEach(DeletedEvents.lostLines(for: event), id: \.self) { Text($0) }
        } header: {
            SectionHeader("What won't come back")
        }
        .lookRows()
    }

    private func actions(_ event: DeletedEvent) -> some View {
        let choices = model.eventFormCalendars
        return Section {
            if model.canWriteCalendar, !choices.contains(where: { $0.id == event.calendarID }) {
                Text("The calendar it was in has gone or can't be changed. Choose another.")
                Picker("Calendar", selection: $calendarID) {
                    Text("None chosen").tag(String?.none)
                    ForEach(choices) { Text($0.account.isEmpty ? $0.title : "\($0.title), \($0.account)").tag(Optional($0.id)) }
                }
                .accessibilityIdentifier("deleted-event-calendar")
            }
            switch outcome {
            case .alreadyThere:
                NoticeRow("It's in the calendar already.", kind: .note)
                Button("Remove from this list", action: remove)
                    .accessibilityIdentifier("deleted-event-remove")
            case .needsCalendar:
                NoticeRow("Choose a calendar first.", kind: .warning)
            case .refused(let why):
                NoticeRow(why, kind: .problem)
                if !model.canWriteCalendar { SourceSettingsLink(id: .calendar) { Text("Open Calendars") } }
            case .done, nil:
                EmptyView()
            }
            Button("Put back", systemImage: "arrow.uturn.backward", action: putBack)
                .accessibilityIdentifier("deleted-event-put-back")
            DangerButton("Delete now") { isDeleting = true }
                .accessibilityIdentifier("deleted-event-delete")
        }
        .lookRows()
    }

    private func putBack() {
        let said = model.putBack(id, in: calendarID)
        outcome = said
        guard case .done(let words) = said else { return }
        // The list says it, since this page goes with the event.
        ResultDesk.shared.say(words)
        dismiss()
    }

    private func remove() {
        model.update { $0.deletedEvents.remove(id) }
        dismiss()
    }
}

/// The one deleted last, for a picture or a test of its page.
struct LastDeletedEventView: View {
    @Environment(AppModel.self) private var model
    @State private var id: DeletedEvent.ID?

    var body: some View {
        DeletedEventView(id: id ?? model.vault.deletedEvents.newestFirst.first?.id ?? UUID())
            .onAppear { id = id ?? model.vault.deletedEvents.newestFirst.first?.id }
    }
}

/// What Inglenook knows (rule 6).
struct DeletedEventsKnownSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let count = model.vault.deletedEvents.items.count
        if count > 0 {
            Section {
                NavigationLink { DeletedEventsView() } label: { ValueRow("Recently deleted events", value: "\(count)") }
                    .accessibilityIdentifier("deleted-events")
            } footer: {
                FooterText(DeletedEvents.known)
            }
            .lookRows()
        }
    }
}
