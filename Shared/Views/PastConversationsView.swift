import InglenookCore
import SwiftUI

/// Ask, Past conversations: every conversation still kept, to open again, search, pin or delete, and
/// what tidying suggests clearing away (Michael's decision, 26 Dec 2026). See `ConversationShelf`.
struct PastConversationsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var choosing: Suggestion?
    /// Mine or Family, once there is a family (stage 3, switched off in this build).
    @State private var shelfShown: ConversationShelf.Shelf = .mine
    @State private var sharing: SharingCheck?
    /// A shared conversation waiting for the delete dialog's yes (Michael's decision 107, 27 Dec 2026).
    @State private var deletingShared: PastConversation?
    /// One about to become a chat both adults write in (`FamilyChatViews.swift`).
    @State private var askingToo: FamilyChatDesk.Starting?
    @State private var renaming: PastConversation.ID?
    @State private var newName = ""

    private struct SharingCheck: Identifiable {
        let id: PastConversation.ID
        let check: FamilyConversationCheck
    }

    private var showsShelves: Bool { model.vault.conversations.hasFamily || model.maySharePastConversations }

    private struct Suggestion: Identifiable {
        let id = UUID()
        let conversations: [PastConversation]
    }

    var body: some View {
        let shelf = model.vault.conversations
        let found = showsShelves ? shelf.matching(query, on: shelfShown) : shelf.matching(query)
        let suggested = query.isEmpty ? shelf.suggestion(now: Date()) : []
        List {
            if showsShelves {
                Section {
                    Picker("Conversations", selection: $shelfShown) {
                        ForEach(ConversationShelf.Shelf.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                } footer: {
                    if shelfShown == .family { FooterText(FamilyConversationWords.footer) }
                }
                .lookRows()
            }
            if query.isEmpty, showsShelves, shelfShown == .family { FamilyChatsSection() }
            if query.isEmpty { SplitThreadRows() }
            // The one that is open isn't in the list below, so it is said where it is.
            if query.isEmpty, shelfShown == .mine, let open = model.openNow {
                Section {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(open.title).lineLimit(2)
                        Text("Open now, \(open.count) \(open.count == 1 ? "question" : "questions")")
                            .font(.footnote)
                            .foregroundStyle(Brand.inkMuted)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("conversation-open-now")
                }
                .lookRows()
            }
            if !suggested.isEmpty {
                Section {
                    Text("\(suggested.count) old conversations look finished with.")
                    Button("Choose what to clear away") { choosing = Suggestion(conversations: suggested) }
                    Button("Not now") { model.update { $0.conversations.putOff(now: Date()) } }
                } header: {
                    SectionHeader("Tidy up?")
                }
                .lookRows()
            }
            if found.isEmpty {
                Section {
                    EmptyState(title: query.isEmpty ? "No past conversations" : "Nothing found", systemImage: "bubble.left.and.bubble.right",
                               message: !query.isEmpty ? "No conversation has all of those words."
                                   : showsShelves && shelfShown == .family ? "Conversations you or your family share come here."
                                   : "When you start a new conversation, the one before comes here.")
                }
                .lookRows()
            }
            let pinned = found.filter(\.pinned)
            if !pinned.isEmpty { list(pinned, title: "Pinned") }
            let rest = found.filter { !$0.pinned }
            if !rest.isEmpty { list(rest, title: pinned.isEmpty ? nil : "Earlier") }

            Section {
                Picker("Tidy up old ones", selection: Binding(
                    get: { shelf.tidying.mode },
                    set: { mode in model.update { $0.conversations.tidying.mode = mode } })) {
                    ForEach(TidyMode.allCases) { Text($0.label).tag($0) }
                }
                Toggle("Offer to carry on an earlier one", isOn: Binding(
                    get: { shelf.picksUp },
                    set: { on in model.update { $0.conversations.picksUp = on } }))
                if !shelf.recentlyDeleted.isEmpty {
                    NavigationLink { DeletedConversationsView() } label: {
                        ValueRow("Recently deleted", value: String(shelf.recentlyDeleted.count))
                    }
                }
            } footer: {
                FooterText(shelf.tidying.mode.footer + " Kept for: \(model.vault.app.keepConversations.label.lowercased()). Change it in Settings, Privacy, Keep conversations for.")
            }
            .lookRows()

            if query.isEmpty { SpokenAtHomeLink() }

            // A shared one has a question of its own, so with any of those they go one at a time.
            if query.isEmpty, !shelf.isEmpty, !shelf.hasFamily { DeletePastConversationsSection() }
        }
        .lookPage()
        .pushedTitle("Past conversations")
        .searchable(text: $query, prompt: typeSize.isAccessibilitySize ? "Search" : "Search what was said")
        .alert("Rename conversation", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newName)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                if let id = renaming { model.update { $0.conversations.rename(id, to: newName) } }
            }
        } message: {
            Text("Leave it empty to use the first thing asked.")
        }
        .sheet(item: $choosing) { TidyConversationsView(conversations: $0.conversations).talksInFront() }
        .sheet(item: $askingToo) { StartFamilyChatView(starting: $0).talksInFront() }
        .sheet(item: $sharing) { ShareConversationView(id: $0.id, check: $0.check).talksInFront() }
        .confirmationDialog(FamilyConversationWords.deleteTitle, isPresented: Binding(
            get: { deletingShared != nil },
            set: { if !$0 { deletingShared = nil } }), titleVisibility: .visible, presenting: deletingShared) { conversation in
            Button("Delete", role: .destructive) { model.deletePastConversation(conversation.id) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text(FamilyConversationWords.deleteMessage)
        }
    }

    /// A conversation of your own goes to Recently deleted at once. A shared one asks first, since
    /// deleting it takes it out of iCloud for the family.
    private func delete(_ conversation: PastConversation) {
        if conversation.family == nil {
            model.deletePastConversation(conversation.id)
        } else {
            deletingShared = conversation
        }
    }

    private func list(_ conversations: [PastConversation], title: String?) -> some View {
        Section {
            ForEach(conversations) { conversation in
                Button {
                    model.openConversation(conversation.id)
                    dismiss()
                } label: {
                    PastConversationRow(conversation: conversation)
                }
                .tint(.primary)
                .accessibilityHint("Opens it, to carry on")
                .swipeActions(edge: .trailing) {
                    Button("Delete", role: .destructive) { delete(conversation) }
                }
                .swipeActions(edge: .leading) { pin(conversation) }
                .contextMenu {
                    pin(conversation)
                    Button("Rename", systemImage: "pencil") {
                        newName = conversation.name ?? ""
                        renaming = conversation.id
                    }
                    if let split = conversation.split, model.vault.conversations.partsLeft(with: conversation.id) > 1 {
                        Button("Put its parts back together", systemImage: "arrow.triangle.merge") { model.joinConversations(split.whole) }
                    }
                    if conversation.family == nil, model.mayAskTheOthers {
                        Button("Ask \(model.familyOtherAdults) too", systemImage: "person.badge.plus") { askingToo = model.startingFamilyChat(past: conversation.id) }
                    }
                    if conversation.family == nil, model.maySharePastConversations {
                        Button("Share with the family", systemImage: "person.2") {
                            if let check = model.familyConversationCheck(conversation.id) {
                                sharing = SharingCheck(id: conversation.id, check: check)
                            }
                        }
                    }
                    Button("Delete", systemImage: "trash", role: .destructive) { delete(conversation) }
                }
            }
        } header: {
            if let title { SectionHeader(title) }
        }
        .lookRows()
    }

    private func pin(_ conversation: PastConversation) -> some View {
        Button(conversation.pinned ? "Unpin" : "Pin", systemImage: conversation.pinned ? "pin.slash" : "pin") {
            model.update { $0.conversations.setPinned(!conversation.pinned, conversation.id) }
        }
    }
}

/// Every past conversation at once, and those in Recently deleted (rule 6).
private struct DeletePastConversationsSection: View {
    @Environment(AppModel.self) private var model
    @State private var confirming = false

    var body: some View {
        Section {
            DangerButton("Delete all past conversations") { confirming = true }
                .alert("Delete all past conversations?", isPresented: $confirming) {
                    Button("Cancel", role: .cancel) {}
                    Button("Delete all", role: .destructive) { model.forgetPastConversations() }
                } message: {
                    Text("They go now, with those in Recently deleted and what tidying learned. The conversation you're in stays. This can't be undone.")
                }
        }
        .lookRows()
    }
}

/// The first thing asked, when it was last used and how long it is.
private struct PastConversationRow: View {
    let conversation: PastConversation
    var detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(conversation.title).lineLimit(2)
            Text(detail ?? words)
                .font(.footnote)
                .foregroundStyle(Brand.inkMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var words: String {
        let count = conversation.thread.exchanges.count
        let shared = conversation.family.map { ", \($0.byLine.prefix(1).lowercased() + $0.byLine.dropFirst())" } ?? ""
        return conversation.lastUsed.formatted(date: .abbreviated, time: .shortened) + ", \(count) \(count == 1 ? "question" : "questions")" + shared
    }
}

/// Before a conversation is shared with the family: the questions that name something the other adult
/// can't see, and the three choices (Michael's decision, 27 Dec 2026). Nothing is sent until a tap.
private struct ShareConversationView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let id: PastConversation.ID
    let check: FamilyConversationCheck
    @State private var problem: String?
    @State private var working = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(check.summary(to: model.familyOtherAdults))
                    ForEach(check.findings) { finding in
                        Text(finding.sentence)
                    }
                } footer: {
                    FooterText(FamilyConversationWords.footer)
                }
                .lookRows()
                Section {
                    if check.isClear {
                        Button("Share") { share(.shareAll) }
                    } else {
                        if check.canShareAll { Button("Share it all") { share(.shareAll) } }
                        if check.turnsLeftWithout > 0 {
                            Button("Start a new one without those") { share(.newWithout) }
                        }
                    }
                    if let problem { NoticeRow(problem, kind: .problem) }
                }
                .disabled(working)
                .lookRows()
            }
            .lookPage()
            .navigationTitle("Share with the family")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .wayOut(.cancel(hasChanges: false))
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 420)
        #endif
    }

    private func share(_ choice: FamilyConversationCheck.Choice) {
        working = true
        Task {
            problem = await model.shareConversation(id, check: check, choice: choice)
            working = false
            if problem == nil { dismiss() }
        }
    }
}

/// What tidying suggests, all chosen to start with. Those left out are kept and not suggested again.
private struct TidyConversationsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let conversations: [PastConversation]
    @State private var keeping: Set<PastConversation.ID> = []

    var body: some View {
        NavigationStack {
            Form {
                ForEach(StaleKind.allCases, id: \.self) { kind in
                    let group = conversations.filter { StaleKind.of($0, now: Date()) == kind }
                    if !group.isEmpty {
                        Section {
                            ForEach(group) { conversation in
                                Toggle(isOn: Binding(
                                    get: { !keeping.contains(conversation.id) },
                                    set: { on in if on { keeping.remove(conversation.id) } else { keeping.insert(conversation.id) } })) {
                                    PastConversationRow(conversation: conversation)
                                }
                            }
                        } header: {
                            SectionHeader(kind.label)
                        }
                        .lookRows()
                    }
                }
                Section {
                    EmptyView()
                } footer: {
                    FooterText("Switch off any you want to keep. The rest go to Recently deleted for 30 days.")
                }
                .lookRows()
            }
            .lookPage()
            .navigationTitle("Tidy up")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .wayOut(askingAbout: keeping)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Clear away \(conversations.count - keeping.count)") {
                        let ids = conversations.map(\.id)
                        model.update { $0.conversations.answer(suggested: ids, clearing: Set(ids).subtracting(keeping), now: Date()) }
                        dismiss()
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 480)
        #endif
    }
}

/// Conversations deleted in the last 30 days, to put back or delete now.
struct DeletedConversationsView: View {
    @Environment(AppModel.self) private var model
    @State private var confirming = false

    var body: some View {
        let deleted = model.vault.conversations.recentlyDeleted
        List {
            Section {
                if deleted.isEmpty { Text("Nothing here").foregroundStyle(Brand.inkMuted) }
                ForEach(deleted) { conversation in
                    PastConversationRow(conversation: conversation, detail: conversation.tidiedAs.map { "Cleared away: \($0.label)" })
                        .swipeActions(edge: .leading) { putBack(conversation) }
                        .swipeActions(edge: .trailing) { deleteNow(conversation) }
                        .contextMenu {
                            putBack(conversation)
                            deleteNow(conversation)
                        }
                }
            } footer: {
                FooterText("Each goes for good 30 days after it was deleted, or sooner if its time in Settings, Privacy, Keep conversations for runs out.")
            }
            .lookRows()
            if !deleted.isEmpty {
                Section {
                    DangerButton("Delete all now") { confirming = true }
                }
                .lookRows()
            }
        }
        .lookPage()
        .pushedTitle("Recently deleted")
        .confirmationDialog("Delete all of these now?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Delete all", role: .destructive) { model.update { $0.conversations.emptyRecentlyDeleted() } }
        } message: {
            Text("They can't be put back after this.")
        }
    }

    private func putBack(_ conversation: PastConversation) -> some View {
        Button("Put back", systemImage: "arrow.uturn.backward") { model.update { $0.conversations.putBack(conversation.id, now: Date()) } }
    }

    private func deleteNow(_ conversation: PastConversation) -> some View {
        Button("Delete now", systemImage: "trash", role: .destructive) { model.update { $0.conversations.deleteForGood(conversation.id) } }
    }
}

/// In an empty Ask: what tidying cleared away by itself, with a way to put it back.
struct TidiedNotice: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let count = model.tidiedConversations.count
        if count > 0 {
            Section {
                Text("Cleared away \(count) old \(count == 1 ? "conversation" : "conversations"), as you usually do.")
                Button("Put back") { model.putBackTidied() }
                Button("OK") { model.tidiedConversations = [] }
            }
            .lookRows()
        }
    }
}

/// In Ask: the earlier conversations this question seems to go back to, with the way into each. A yes, said or
/// typed, does the same. See `AppModel.PickedUp`.
struct PickedUpRows: View {
    @Environment(AppModel.self) private var model
    let found: [AppModel.PickedUp]

    var body: some View {
        Section {
            ForEach(found, id: \.id) { picked in
                let when = picked.lastUsed.formatted(.dateTime.weekday(.wide).day().month(.wide))
                Text("You asked about this on \(when): \u{201C}\(picked.title)\u{201D}")
                Button("Carry on from it") { Task { await model.carryOn(from: picked) } }
                    .accessibilityLabel("Carry on from \u{201C}\(picked.title)\u{201D}")
                    .accessibilityIdentifier("carry-on-from-it")
            }
            Button("Stay here") { model.stayHere() }
        }
        .lookRows()
    }
}
