import InglenookCore
import SwiftUI

/// Under something found in a letter, a screenshot or an email: what to wear and bring, whether it is in the
/// calendar already, and what to do with it. If it is there, it goes on that event and not a second one; if the day,
/// the time or the place differs, both are said, with where each came from. Every button opens the form filled in,
/// and nothing changes until its Save (rule 4). The calendar is read live, and nothing is kept (rule 6).
struct FoundDayActions: View {
    @Environment(AppModel.self) private var model
    let found: FoundDay
    /// What Add opens the form on, before what was found is put on it.
    let draft: EventDraft
    /// A reminder has a form of its own, which `onAddReminder` opens. Nil for an event.
    var onAddReminder: (() -> Void)?
    /// On Capture's list, where one tap adds everything ticked: a new thing then has Change it first here, and no Add of its own.
    var isOnList = false
    let onOpen: (EditorSeed) -> Void
    let onSkip: () -> Void
    @State private var match: EventMatch?
    @State private var choosingFamily = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                if let line = found.details.line { Text(line) }
                if let by = found.details.beThereBy {
                    Text("Be there by \(by.formatted(.dateTime.hour().minute()))")
                }
                if let place = found.details.place { Text("Where: \(place)") }
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            if let match {
                NoticeRow(EventMatcher.alreadyLine(match, calendar: .current))
                if let differs = EventMatcher.differenceLine(match, found: found, calendar: .current) {
                    NoticeRow(differs, kind: .warning)
                }
            }
            buttons
            tellTheFamily
        }
        // Read once for each thing found, and again when something else changes the calendar.
        .task(id: model.calendarReads) { match = model.eventMatching(found) }
    }

    @ViewBuilder private var buttons: some View {
        if let match, !match.isSettled, match.event.calendarMayChange {
            ConfirmSkipButtons(confirmTitle: match.differs.isEmpty ? "Add to \(match.event.title)" : "Change \(match.event.title)",
                               onConfirm: { onOpen(seed(match)) }, onSkip: onSkip)
            Button(onAddReminder == nil ? "Add as a new event" : "Add as a reminder", action: add)
                .buttonStyle(.borderless)
        } else if isOnList {
            Button(action: add) { Text("Change it first").tapHeight() }
                .buttonStyle(.borderless)
        } else {
            ConfirmSkipButtons(confirmTitle: onAddReminder != nil ? "Add reminder" : match == nil ? "Add event" : "Add as a new event",
                               onConfirm: add, onSkip: onSkip)
        }
    }

    /// In the calendar the family shares, so it isn't in one person's inbox alone. It says which calendar, and who sees it.
    @ViewBuilder private var tellTheFamily: some View {
        let choices = model.familyCalendarChoices, family = model.familyCalendar
        if !choices.isEmpty, TellTheFamily.isOffered(match: match, familyCalendar: family?.id) {
            VStack(alignment: .leading, spacing: 2) {
                Button("Tell the family") {
                    if let family { tell(family.id) } else { choosingFamily = true }
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("tell-the-family")
                Text(TellTheFamily.line(calendar: family?.title))
                    .font(.footnote)
                    .foregroundStyle(Brand.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .confirmationDialog("Which calendar does your family share?", isPresented: $choosingFamily, titleVisibility: .visible) {
                ForEach(choices) { calendar in
                    Button(calendar.title) {
                        model.update { $0.daysThatMatter.familyCalendar = calendar.id }
                        tell(calendar.id)
                    }
                }
            } message: {
                Text("Remembered for next time. Change it in Settings, Privacy, What Inglenook knows.")
            }
        }
    }

    /// The form, in the family's calendar. Its Save is what tells them.
    private func tell(_ calendarID: String) {
        var seed = EditorSeed(draft: EventMatcher.newDraft(draft, found: found, calendar: .current))
        seed.calendarID = calendarID
        onOpen(seed)
    }

    private func seed(_ match: EventMatch) -> EditorSeed {
        EditorSeed(changing: match.event, to: EventMatcher.draft(of: match, with: found, changing: true, calendar: .current))
    }

    private func add() {
        if let onAddReminder {
            onAddReminder()
        } else {
            onOpen(EditorSeed(draft: EventMatcher.newDraft(draft, found: found, calendar: .current)))
        }
    }
}

/// On an event's own screen: what to wear, bring, pay and sign, and when to be there, from the lines in its notes
/// and what the family has told Inglenook ("Swimming needs a towel").
struct EventDayRows: View {
    @Environment(AppModel.self) private var model
    let event: FamilyEvent

    var body: some View {
        let needs = EventNeeds.needs(on: event.start, events: [event], facts: model.vault.memory, people: model.vault.people, calendar: .current)
        let by = event.beThereBy(), source = EventLines.source(in: event.notes)
        if !needs.isEmpty || by != nil || source != nil {
            Section {
                if let by { Label("Be there by \(by.formatted(.dateTime.hour().minute()))", systemImage: "clock") }
                if let source { NoticeRow("The time is from \(source).") }
                if let need = needs.first {
                    Label {
                        Text(need.items.joined(separator: ", ")).fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "bag").accessibilityHidden(true)
                    }
                    .accessibilityLabel("To get ready: \(need.items.joined(separator: ", "))")
                }
            } header: {
                SectionHeader(needs.isEmpty ? "The time" : "To get ready")
            }
            .lookRows()
        }
    }
}
