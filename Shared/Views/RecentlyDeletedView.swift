import InglenookCore
import SwiftUI

// Recently deleted (Pip's decision, 2 Jan 2027): events, conversations and everything else deleted in Inglenook, in one list,
// to put back for 30 days. Opened from What Inglenook knows, Calendar, Past conversations and Settings.

struct RecentlyDeletedView: View {
    @Environment(AppModel.self) private var model
    @State private var isClearing = false

    /// One row, whatever it was.
    private enum Row: Identifiable {
        case event(DeletedEvent)
        case conversation(PastConversation)
        case thing(DeletedThing)

        var id: UUID {
            switch self {
            case .event(let event): event.id
            case .conversation(let conversation): conversation.id
            case .thing(let thing): thing.id
            }
        }

        var deletedAt: Date {
            switch self {
            case .event(let event): event.deletedAt
            case .conversation(let conversation): conversation.deletedAt ?? .distantPast
            case .thing(let thing): thing.deletedAt
            }
        }
    }

    private var rows: [Row] {
        let things = model.vault.deletedThings.newestFirst(for: model.vault.profiles.owner).map(Row.thing)
        return (model.vault.deletedEvents.newestFirst.map(Row.event) + model.vault.conversations.recentlyDeleted.map(Row.conversation) + things)
            .sorted { $0.deletedAt > $1.deletedAt }
    }

    var body: some View {
        let rows = rows
        List {
            if rows.isEmpty {
                EmptyState(title: "Nothing here", systemImage: "trash", message: "What you delete in Inglenook is here for \(DeletedThings.days) days.")
            } else {
                Section {
                    ForEach(rows) { row($0) }
                } footer: {
                    FooterText(DeletedThings.known + " A conversation goes sooner if its time in Keep conversations for runs out.")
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
            Button("Clear", role: .destructive) { model.clearRecentlyDeleted() }
        } message: {
            Text("They can't be put back after this.")
        }
        .saysWhatHappened()
        .pushedTitle("Recently deleted")
        .lookPage()
    }

    @ViewBuilder private func row(_ row: Row) -> some View {
        switch row {
        case .event(let event):
            NavigationLink { DeletedEventView(id: event.id) } label: {
                words(event.title, [event.calendarName.isEmpty ? "Event" : "Event, \(event.calendarName)", whenItIs(event), whenItGoes(event)])
            }
            .accessibilityIdentifier("deleted-event")
        case .conversation(let conversation):
            words(conversation.title, [conversation.tidiedAs.map { "Conversation, cleared away: \($0.label)" } ?? "Conversation", left(row)])
                .swipeActions(edge: .leading) { putBack(conversation) }
                .swipeActions(edge: .trailing) { deleteNow(conversation) }
                .contextMenu {
                    putBack(conversation)
                    deleteNow(conversation)
                }
                .accessibilityIdentifier("deleted-conversation")
        case .thing(let thing):
            NavigationLink { DeletedThingView(id: thing.id) } label: { words(thing.title, [thing.kind, left(row)]) }
                .accessibilityIdentifier("deleted-thing")
        }
    }

    private func words(_ title: String, _ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            ForEach(lines, id: \.self) { Text($0).font(.footnote).foregroundStyle(Brand.inkMuted) }
        }
        .accessibilityElement(children: .combine)
    }

    private func left(_ row: Row) -> String { DeletedThings.left(row.deletedAt, now: Date()) }

    private func putBack(_ conversation: PastConversation) -> some View {
        Button("Put back", systemImage: "arrow.uturn.backward") {
            model.update { $0.conversations.putBack(conversation.id, now: Date()) }
            ResultDesk.shared.say("\(conversation.title) is back")
        }
    }

    private func deleteNow(_ conversation: PastConversation) -> some View {
        Button("Delete now", systemImage: "trash", role: .destructive) { model.update { $0.conversations.deleteForGood(conversation.id) } }
    }
}

/// One thing, with Put back.
struct DeletedThingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let id: DeletedThing.ID
    @State private var listID: String?
    @State private var problem: String?
    @State private var isDeleting = false
    @State private var isBusy = false

    var body: some View {
        Form {
            if let thing = model.vault.deletedThings.newestFirst(for: model.vault.profiles.owner).first(where: { $0.id == id }) {
                Section {
                    Text(thing.title).font(.headline)
                    Text(thing.kind)
                } footer: {
                    FooterText(DeletedThings.left(thing.deletedAt, now: Date()) + "." + (thing.lost.map { " " + $0 } ?? ""))
                }
                .lookRows()
                actions(thing)
            } else {
                EmptyState(title: "It isn't here any more", systemImage: "trash", message: "It was put back or deleted, or its \(DeletedThings.days) days were up.")
            }
        }
        .confirmationDialog("Delete it now?", isPresented: $isDeleting, titleVisibility: .visible) {
            Button("Delete now", role: .destructive) {
                model.update { $0.deletedThings.remove(id) }
                model.dropUnusedPictures()
                dismiss()
            }
        } message: {
            Text("It can't be put back after this.")
        }
        .pushedTitle("Deleted")
        .lookPage()
    }

    private func actions(_ thing: DeletedThing) -> some View {
        Section {
            if case .reminder(let copy) = thing.what, model.canWriteReminders {
                let lists = model.sources.writableReminderLists()
                if !lists.contains(where: { $0.id == copy.listID }) {
                    Text("The list it was in has gone or can't be changed. Choose another.")
                    Picker("List", selection: $listID) {
                        Text("None chosen").tag(String?.none)
                        ForEach(lists) { Text($0.account.isEmpty ? $0.title : "\($0.title), \($0.account)").tag(Optional($0.id)) }
                    }
                }
            }
            if let problem {
                NoticeRow(problem, kind: .problem)
                if case .reminder = thing.what, !model.canWriteReminders { SourceSettingsLink(id: .reminders) { Text("Open Reminders") } }
            }
            Button("Put back", systemImage: "arrow.uturn.backward") { putBack(thing) }
                .disabled(isBusy)
                .accessibilityIdentifier("deleted-thing-put-back")
            DangerButton("Delete now") { isDeleting = true }
        }
        .lookRows()
    }

    private func putBack(_ thing: DeletedThing) {
        isBusy = true
        Task {
            let said = await model.putBack(thing, inList: listID)
            isBusy = false
            guard said.isBack else { return problem = said.words }
            // The list says it, since this page goes with the thing.
            ResultDesk.shared.say(said.words)
            dismiss()
        }
    }
}

/// What Inglenook knows (rule 6), and Calendar and Past conversations while there is something in it.
struct RecentlyDeletedLink: View {
    @Environment(AppModel.self) private var model
    var identifier = "deleted-events"

    var body: some View {
        NavigationLink { RecentlyDeletedView() } label: { ValueRow("Recently deleted", value: "\(model.recentlyDeletedCount)") }
            .accessibilityIdentifier(identifier)
    }
}

struct RecentlyDeletedKnownSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.recentlyDeletedCount > 0 {
            Section { RecentlyDeletedLink() } footer: { FooterText(DeletedThings.known) }
                .lookRows()
        }
    }
}
