import InglenookCore
import SwiftUI

// The family's chat (Michael, 26 and 30 Dec 2026), switched off with the rest of Family in this build. Both adults write
// in it, and Inglenook answers only when one of them asks. Reached from Past conversations, Family; from a conversation
// under way, with Ask Robin too; from Family; and from the notice. What a chat may hold is decided in
// `FamilyChatRules` and at the family's gate, never here.

// MARK: Switching it on

/// Settings, People and invites: the chat and its notice, both off to start with.
struct FamilyChatChoiceSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.mayUseFamilyChat {
            let isOn = model.vault.family?.sharing.chat == true
            Section {
                if model.vault.app.keepConversations == .untilLock {
                    NoticeRow(FamilyChatWords.keepsNothing, kind: .note)
                } else {
                    Toggle("Family chat", isOn: Binding(get: { isOn }, set: { on in Task { await model.setFamilyChat(on) } }))
                        .accessibilityIdentifier("family-chat-on")
                    if isOn {
                        NavigationLink("Open the family chat") { FamilyChatsView() }
                    }
                }
            } header: {
                SectionHeader("Chat")
            } footer: {
                FooterText(FamilyChatWords.switchFooter)
            }
            .lookRows()
            #if os(iOS)
            if model.familyChatOn {
                Section {
                    Toggle("Say when there's a new message", isOn: Binding(get: { model.vault.family?.chatNotice == true },
                                                                          set: { on in Task { await model.setFamilyChatNotice(on) } }))
                    if model.vault.family?.chatNotice == true, model.vault.lockScreenSettings.level == .off {
                        NoticeRow("The briefing is Off, so nothing shows outside Inglenook. Change that in Notifications, under your face on Home.", kind: .note)
                    }
                    if let problem = model.familyChatDesk.noticeProblem { NoticeRow(problem, kind: .warning) }
                } footer: {
                    FooterText(FamilyChatWords.noticeFooter)
                }
                .lookRows()
            }
            #endif
        }
    }
}

// MARK: The chats

/// Every chat, and a way to start one.
struct FamilyChatsView: View {
    @Environment(AppModel.self) private var model
    @State private var words = ""
    @State private var problem: String?
    @State private var started: FamilyChat.ID?
    @State private var deleting: FamilyChat?

    var body: some View {
        let chats = model.familyChats
        List {
            if !model.familyChatOn {
                FamilyChatChoiceSection()
                if !model.mayUseFamilyChat {
                    Section {
                        EmptyState(title: "No family chat yet", systemImage: "bubble.left.and.bubble.right",
                                   message: model.isGrownUpsDevice ? "Start or join a family in Settings, People and invites first." : FamilyChatWords.adultsOnly)
                    }
                    .lookRows()
                }
            } else {
                Section {
                    TextField("What do you want to talk about?", text: $words, axis: .vertical)
                        .lineLimit(1...4)
                        .accessibilityIdentifier("family-chat-first")
                    Button("Start a chat with \(model.familyOtherAdults)", systemImage: "plus.bubble") { start() }
                        .disabled(words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("family-chat-start")
                    if let problem { NoticeRow(problem, kind: .problem) }
                } footer: {
                    FooterText("Such as \u{201C}We need a new hoover\u{201D}. Inglenook joins in only when one of you asks it.")
                }
                .lookRows()
                if chats.isEmpty {
                    Section {
                        EmptyState(title: "No chats yet", systemImage: "bubble.left.and.bubble.right",
                                   message: "Start one here, or from a conversation with Ask \(model.familyOtherAdults) too.")
                    }
                    .lookRows()
                } else {
                    Section {
                        ForEach(chats) { chat in
                            NavigationLink { FamilyChatView(chatID: chat.id) } label: { FamilyChatRow(chat: chat) }
                                .swipeActions(edge: .trailing) { Button("Delete", role: .destructive) { deleting = chat } }
                                .contextMenu { Button("Delete", systemImage: "trash", role: .destructive) { deleting = chat } }
                        }
                    } header: {
                        SectionHeader("Chats")
                    }
                    .lookRows()
                }
            }
        }
        .lookPage()
        .pushedTitle("Family chat")
        .navigationDestination(item: $started) { FamilyChatView(chatID: $0) }
        .deletesFamilyChat($deleting) {}
    }

    private func start() {
        switch model.startFamilyChat(with: words) {
        case .success(let id):
            words = ""
            problem = nil
            started = id
        case .failure(let why): problem = why.words
        }
    }
}

/// What it is about, who wrote last and when. New is a word, not a count.
private struct FamilyChatRow: View {
    let chat: FamilyChat

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(chat.title).lineLimit(2).fontWeight(chat.hasNew ? .semibold : .regular)
            Text(line).font(.footnote).foregroundStyle(Brand.inkMuted)
            if chat.hasNew { Text("New").font(.footnote.weight(.semibold)).foregroundStyle(Brand.tileInk) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var line: String {
        let when = chat.lastAt.formatted(date: .abbreviated, time: .shortened)
        guard let chosen = chat.chosen else { return when }
        return "\(when). Getting \(chosen.name)"
    }
}

/// In Past conversations, Family: the chats, over the conversations that were shared.
struct FamilyChatsSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.familyChatOn {
            Section {
                ForEach(model.familyChats) { chat in
                    NavigationLink { FamilyChatView(chatID: chat.id) } label: { FamilyChatRow(chat: chat) }
                }
                NavigationLink { FamilyChatsView() } label: { Label("Start a family chat", systemImage: "plus.bubble") }
                    .accessibilityIdentifier("family-chat-new")
            } header: {
                SectionHeader("Chats you both write in")
            }
            .lookRows()
        }
    }
}

/// What Inglenook knows: the chats, to open or delete (rule 6). Shown for as long as any are here.
struct FamilyChatsKnownSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if !model.familyChats.isEmpty {
            Section {
                NavigationLink { FamilyChatsView() } label: { ValueRow("Family chats", value: String(model.familyChats.count)) }
            } footer: {
                FooterText("What you and the other adults wrote, the options you put down and what each of you thought of them. Each chat says how long it is kept. Open one to change that, or to delete it from every phone. They aren't in an encrypted copy.")
            }
            .lookRows()
        }
    }
}

private struct DeletesFamilyChat: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var chat: FamilyChat?
    let then: () -> Void

    func body(content: Content) -> some View {
        content.confirmationDialog(FamilyChatWords.deleteTitle, isPresented: Binding(get: { chat != nil }, set: { if !$0 { chat = nil } }),
                                   titleVisibility: .visible, presenting: chat) { chat in
            Button("Delete", role: .destructive) {
                model.deleteFamilyChat(chat.id)
                then()
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text(FamilyChatWords.deleteMessage)
        }
    }
}

private extension View {
    func deletesFamilyChat(_ chat: Binding<FamilyChat?>, then: @escaping () -> Void) -> some View {
        modifier(DeletesFamilyChat(chat: chat, then: then))
    }
}

// MARK: One chat

struct FamilyChatView: View {
    let chatID: FamilyChat.ID

    @Environment(AppModel.self) private var model
    @Environment(HomeTalk.self) private var talk: HomeTalk?
    @State private var words = ""
    /// Why the last thing wasn't sent.
    @State private var problem: String?
    @State private var drafting: DraftedOption?
    @State private var takingBack: UUID?
    @State private var confirmed: String?
    @FocusState private var typing: Bool

    struct DraftedOption: Identifiable {
        let id = UUID()
        var draft: ChatOptionDraft
    }

    var body: some View {
        if let chat = model.familyChat(chatID) {
            thread(chat)
        } else {
            List {
                Section {
                    EmptyState(title: "This chat isn't here", systemImage: "bubble.left.and.bubble.right",
                               message: "It was deleted, or its time was up.")
                }
                .lookRows()
            }
            .lookPage()
            .pushedTitle("Family chat")
        }
    }

    private func thread(_ chat: FamilyChat) -> some View {
        ScrollViewReader { proxy in
            List {
                if chat.entries.isEmpty {
                    Section { EmptyState(title: "Nothing here yet", systemImage: "bubble.left", message: "Write the first message below.") }.lookRows()
                }
                ForEach(chat.entries) { entry in
                    Section {
                        switch entry {
                        case .message(let message):
                            FamilyChatMessageRows(message: message, makeOption: { drafting = DraftedOption(draft: $0) }, takeBack: { takingBack = message.id })
                        case .option(let option):
                            FamilyChatOptionCard(option: option, chatID: chatID, problem: $problem, takeBack: { takingBack = option.id })
                        }
                    }
                    .id(entry.id)
                    .lookRows()
                }
                foot(chat)
                Section {
                    Color.clear.frame(height: 1).bubbleRow().accessibilityHidden(true).id("end")
                }
                .lookRows()
            }
            .lookPage()
            #if os(iOS)
            .listSectionSpacing(12)
            #endif
            .scrollDismissesKeyboard(.interactively)
            .defaultScrollAnchor(chat.entries.isEmpty ? nil : .bottom, for: .sizeChanges)
            .scrollEdgeEffectStyle(.hard, for: .bottom)
            .safeAreaBar(edge: .bottom) {
                FamilyChatBox(words: $words, typing: $typing, answering: isAnswering, mayAsk: !chat.messages.isEmpty,
                              send: send, ask: ask, addOption: { drafting = DraftedOption(draft: ChatOptionDraft(name: words)) })
                    .padding(.horizontal)
                    .padding(.vertical, 8)
            }
            .onChange(of: chat.entries.count) { _, _ in
                model.readFamilyChat(chatID)
                withAnimation { proxy.scrollTo("end", anchor: .bottom) }
            }
            .onChange(of: isAnswering) { _, _ in withAnimation { proxy.scrollTo("end", anchor: .bottom) } }
            .task {
                model.readFamilyChat(chatID)
                // Once the rows are laid out: a scroll asked for before that goes nowhere.
                try? await Task.sleep(for: .milliseconds(300))
                proxy.scrollTo("end", anchor: .bottom)
            }
        }
        .pushedTitle(chat.title)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                NavigationLink { FamilyChatDetailsView(chatID: chatID) } label: { Label("About this chat", systemImage: "info.circle") }
            }
        }
        // While it is open: now, whenever iCloud says something was written, and every so often in case it doesn't.
        .task(id: model.familyChatDesk.bells) {
            guard !model.isUITest else { return }
            while !Task.isCancelled {
                // On its own, so leaving the screen doesn't cut a sync off part way.
                await Task { await model.syncFamily() }.value
                try? await Task.sleep(for: .seconds(20))
            }
        }
        .sheet(item: $drafting) { drafted in
            FamilyChatOptionForm(chatID: chatID, draft: drafted.draft) { words = "" }.talksInFront()
        }
        .confirmationDialog("Take this back?", isPresented: Binding(get: { takingBack != nil }, set: { if !$0 { takingBack = nil } }),
                            titleVisibility: .visible, presenting: takingBack) { id in
            Button("Take it back", role: .destructive) { problem = model.takeBack(id, from: chatID) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text(FamilyChatWords.takeBackNote)
        }
    }

    private var isAnswering: Bool { model.familyChatDesk.answering.contains(chatID) }

    /// What is only for this phone, under the thread: an answer on its way, a yes to give, changes waiting for a tap, and why
    /// something wasn't sent.
    @ViewBuilder private func foot(_ chat: FamilyChat) -> some View {
        if isAnswering {
            Section { ThinkingRow() }.lookRows()
        }
        ForEach(model.companiesToAgree(in: chat), id: \.self) { company in
            Section {
                Text(FamilyChatWords.agreeQuestion(company, in: chat))
                if chat.askedOfMe.contains(company) {
                    Text("\(chat.askers(of: company)) said yes.").font(.footnote).foregroundStyle(Brand.inkMuted)
                }
                Button("I agree") { problem = model.agree(to: company, in: chatID) }
                    .accessibilityIdentifier("family-chat-agree")
                Button("Not now") { model.putOffAgreeing(to: company, in: chatID) }
            } footer: {
                FooterText(FamilyChatWords.agreeNote)
            }
            .lookRows()
        }
        let waiting = model.waiting(in: chatID)
        if !waiting.isEmpty || confirmed != nil {
            Section {
                ForEach(waiting) { item in
                    PendingRow(item: item) { message, _ in confirmed = message }
                }
                if let confirmed { NoticeRow(confirmed, kind: .done) }
            } header: {
                SectionHeader("Waiting for you")
            } footer: {
                FooterText("Only on this phone, and nothing is added until you tap Confirm.")
            }
            .lookRows()
        }
        if let note = model.familyChatDesk.notes[chatID] {
            Section { NoticeRow(note, kind: .note) }.lookRows()
        }
        if let problem {
            Section { NoticeRow(problem, kind: .problem) }.lookRows()
        }
    }

    private func send() {
        let typed = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return }
        problem = model.say(typed, inFamilyChat: chatID)
        // Not sent, it stays to be put right.
        if problem == nil { words = "" }
    }

    /// As anywhere something is asked of a brain, words about being in distress are held for the calm card first.
    private func ask() {
        let typed = words
        let send: () -> Void = {
            problem = model.ask(typed, inFamilyChat: chatID)
            if problem == nil { words = "" }
        }
        if let talk, let card = DistressCardRequest.holding(typed, send: send) {
            talk.distressCard = card
        } else {
            send()
        }
    }
}

/// Who and when, then the words, then for an answer which brain gave it.
private struct FamilyChatMessageRows: View {
    let message: FamilyChat.Message
    let makeOption: (ChatOptionDraft) -> Void
    let takeBack: () -> Void

    private var isYours: Bool { message.isMine && !message.isAnswer }
    private var who: String { message.isAnswer ? "Inglenook" : message.name }

    private var when: String {
        let isToday = Calendar.current.isDateInToday(message.at)
        let time = isToday ? message.at.formatted(date: .omitted, time: .shortened) : message.at.formatted(date: .abbreviated, time: .shortened)
        return message.fromBefore ? "\(time), before this chat" : time
    }

    var body: some View {
        Text("\(who), \(when)")
            .font(.caption)
            .foregroundStyle(Brand.inkMuted)
            .frame(maxWidth: .infinity, alignment: isYours ? .trailing : .leading)
            .bubbleRow()
            // The bubble says it with the words.
            .accessibilityHidden(true)
        Bubble(side: isYours ? .you : .inglenook) {
            // The label is on a wrapper and not on the text, as in the conversation (`ConversationThread`).
            VStack(alignment: .leading) { Text(verbatim: message.text).textSelection(.enabled) }
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isStaticText)
                .accessibilityLabel("\(who), \(when): \(message.text)")
        }
        .contextMenu { actions }
        .swipeActions(edge: .trailing) {
            if message.isMine { Button("Take back", role: .destructive, action: takeBack) }
        }
        if let answeredBy = message.answeredBy {
            Text(answeredBy)
                .font(.footnote)
                .foregroundStyle(Brand.inkMuted)
                .frame(maxWidth: .infinity, alignment: .leading)
                .bubbleRow()
            Button("Make it an option", systemImage: "plus.rectangle.on.rectangle") { makeOption(.from(answer: message.text)) }
                .font(.footnote.weight(.medium))
                .frame(minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
                .buttonStyle(.plain)
                .foregroundStyle(.tint)
                .bubbleRow()
        }
    }

    @ViewBuilder private var actions: some View {
        Button("Make it an option", systemImage: "plus.rectangle.on.rectangle") { makeOption(.from(answer: message.text)) }
        if message.isMine { Button("Take back", systemImage: "arrow.uturn.backward", role: .destructive, action: takeBack) }
    }
}

/// Something they might get. Each adult's view is by name, with no count, and either may say it is the one.
private struct FamilyChatOptionCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let option: FamilyChat.Option
    let chatID: FamilyChat.ID
    @Binding var problem: String?
    let takeBack: () -> Void
    /// What was done with the chosen one here, a line for each tap.
    @State private var done: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(option.name).font(.headline)
            if !option.price.isEmpty { Text(option.price) }
            if !option.line.isEmpty { Text(option.line) }
            Text("From \(option.isMine ? "you" : option.fromName)").font(.footnote).foregroundStyle(Brand.inkMuted)
            if !option.views.isEmpty { Text(option.views).font(.footnote).foregroundStyle(Brand.inkMuted) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .contextMenu {
            if option.isMine { Button("Take back", systemImage: "arrow.uturn.backward", role: .destructive, action: takeBack) }
        }
        .swipeActions(edge: .trailing) {
            if option.isMine { Button("Take back", role: .destructive, action: takeBack) }
        }
        // Another app or website, opened by this tap and nothing else.
        if let link = option.link {
            Link(destination: link) { Label("Look at it on \(ChatLink.site(link))", systemImage: "arrow.up.right.square") }
        }
        // One under the other at the largest text, so neither is cut.
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        layout {
            Button(option.myView == true ? "You like it" : "Like it", systemImage: option.myView == true ? "hand.thumbsup.fill" : "hand.thumbsup") {
                problem = model.setView(of: option.id, in: chatID, likes: option.myView == true ? nil : true)
            }
            .accessibilityAddTraits(option.myView == true ? .isSelected : [])
            Button(option.myView == false ? "You ruled it out" : "Rule it out", systemImage: option.myView == false ? "xmark.circle.fill" : "xmark.circle") {
                problem = model.setView(of: option.id, in: chatID, likes: option.myView == false ? nil : false)
            }
            .accessibilityAddTraits(option.myView == false ? .isSelected : [])
        }
        .buttonStyle(.bordered)
        if let chosenBy = option.chosenBy {
            Label("\(chosenBy) said: we're getting this one", systemImage: "checkmark.seal")
                .fontWeight(.semibold)
            Button("Add to my shopping list", systemImage: "cart.badge.plus") { done = model.addToShopping(option) }
                .accessibilityIdentifier("family-chat-shopping")
            let collections = model.vault.collections.collections
            if !collections.isEmpty {
                Menu("Add to a collection", systemImage: "square.stack.badge.plus") {
                    ForEach(collections) { collection in
                        Button(collection.name) { done = model.add(option, toCollection: collection.id) }
                    }
                }
            }
            Button("Make me a reminder", systemImage: "bell.badge") { done = model.remind(about: option) }
            if let done { NoticeRow(done, kind: .note) }
            Button("Undo, we're still deciding", systemImage: "arrow.uturn.backward") {
                done = nil
                problem = model.choose(nil, in: chatID)
            }
        } else {
            Button("We're getting this one", systemImage: "checkmark") { problem = model.choose(option.id, in: chatID) }
                .accessibilityIdentifier("family-chat-choose")
        }
    }
}

/// Where you write, at the foot of the chat: to the other adults with Send, or to Inglenook as well with Ask.
private struct FamilyChatBox: View {
    @Binding var words: String
    var typing: FocusState<Bool>.Binding
    let answering: Bool
    let mayAsk: Bool
    let send: () -> Void
    let ask: () -> Void
    let addOption: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    private var isEmpty: Bool { words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TextField("Message", text: $words, axis: .vertical)
                .lineLimit(typeSize.isAccessibilitySize ? 1...2 : 1...6)
                .focused(typing)
                .textFieldStyle(.plain)
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, 6)
                .accessibilityIdentifier("family-chat-words")
            HStack(spacing: 0) {
                Button(action: addOption) { AskRoundLabel { Image(systemName: "plus").foregroundStyle(Brand.tileInk) } }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Add an option")
                    .accessibilityIdentifier("family-chat-option")
                Spacer(minLength: 4)
                Button(action: ask) {
                    Text(typeSize.isAccessibilitySize ? "Ask" : "Ask Inglenook")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Brand.tileInk)
                        .lineLimit(1)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 36)
                        .background(Brand.tileWash, in: .capsule)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(answering || (isEmpty && !mayAsk))
                .accessibilityLabel("Ask Inglenook")
                .accessibilityHint(isEmpty ? "It answers the last message, for all of you to read" : "Sends this, and Inglenook answers for all of you to read")
                .accessibilityIdentifier("family-chat-ask")
                Button(action: send) {
                    AskRoundLabel(fill: isEmpty ? AnyShapeStyle(Color.secondary.opacity(0.25)) : AnyShapeStyle(Color.accentColor)) {
                        Image(systemName: "arrow.up").foregroundStyle(isEmpty ? Color.primary : Brand.onTile)
                    }
                }
                .buttonStyle(.plain)
                .disabled(isEmpty)
                .accessibilityLabel("Send")
                .accessibilityIdentifier("family-chat-send")
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 6)
        }
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
        .accessibilityElement(children: .contain)
    }
}

/// A name, a price, one line and a link.
struct FamilyChatOptionForm: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let chatID: FamilyChat.ID
    @State var draft: ChatOptionDraft
    /// Added: what was being typed is in it now.
    let added: () -> Void
    @State private var problem: String?

    private var typed: [String] {
        get { [draft.name, draft.price, draft.line, draft.link] }
        nonmutating set {
            guard newValue.count == 4 else { return }
            draft = ChatOptionDraft(name: newValue[0], price: newValue[1], line: newValue[2], link: newValue[3])
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name, such as the red one", text: $draft.name, axis: .vertical)
                        .accessibilityIdentifier("option-name")
                    TextField("Price, if you know it", text: $draft.price)
                    TextField("One line about it", text: $draft.line, axis: .vertical)
                    TextField("Link, starting https://", text: $draft.link)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        #endif
                    if let problem { NoticeRow(problem, kind: .problem) }
                } footer: {
                    FooterText("You can type one in the chat too: \u{201C}option: the red one, £120\u{201D}. Inglenook never opens the link itself.")
                }
                .lookRows()
            }
            .lookPage()
            .navigationTitle("Add an option")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .wayOut(keeping: Binding(get: { typed }, set: { typed = $0 }), as: .chatOption, within: chatID.uuidString) { $0.first ?? "" }
            .saveButton("Add", missing: WhatIsMissing.name(draft.name)) {
                problem = model.addOption(draft, to: chatID)
                guard problem == nil else { return }
                added()
                dismiss()
            }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 380)
        #endif
    }
}

/// Who is in it, how long it is kept, which companies you said it may go to, and deleting it.
struct FamilyChatDetailsView: View {
    let chatID: FamilyChat.ID
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var deleting: FamilyChat?
    @State private var problem: String?

    var body: some View {
        Form {
            if let chat = model.familyChat(chatID) {
                Section {
                    Text("You")
                    ForEach(chat.others) { Text($0.name) }
                } header: {
                    SectionHeader("In this chat")
                } footer: {
                    FooterText("The adults in your family when it was started. Someone who joins later isn't shown it.")
                }
                .lookRows()
                Section {
                    Picker("Keep it for", selection: Binding(get: { chat.keep }, set: { problem = model.keepFamilyChat(chatID, for: $0) })) {
                        ForEach(FamilyChatRules.keeps) { Text($0.label).tag($0) }
                    }
                    if let problem { NoticeRow(problem, kind: .problem) }
                } footer: {
                    FooterText(FamilyChatWords.kept(chat.keep) + " Either of you can change this, for both of you.")
                }
                .lookRows()
                let agreed = chat.agreedByMe
                if !agreed.isEmpty {
                    Section {
                        ForEach(agreed, id: \.self) { company in
                            Toggle(chat.name(of: company).capitalisedFirst, isOn: Binding(get: { chat.hasAgreed(to: company) },
                                                                                   set: { problem = model.agree(to: company, in: chatID, $0) }))
                            let waiting = chat.stillToAgree(to: company)
                            if !waiting.isEmpty {
                                Text("Waiting for \(waiting.map(\.name).formatted(.list(type: .and))).").font(.footnote).foregroundStyle(Brand.inkMuted)
                            }
                        }
                    } header: {
                        SectionHeader("You said its messages may go to")
                    } footer: {
                        FooterText("Nothing goes to a company until everyone in the chat has said yes, and what someone who has left wrote never goes. What has gone already can't be taken back.")
                    }
                    .lookRows()
                }
                Section {
                    Button("Delete this chat", role: .destructive) { deleting = chat }
                }
                .lookRows()
            }
        }
        .lookPage()
        .pushedTitle("About this chat")
        .deletesFamilyChat($deleting) { dismiss() }
    }
}

// MARK: Starting one from a conversation

/// "Ask Robin too": in the toolbar of the conversation, once something has been said in it.
struct AskTheOthersButton: View {
    @Environment(AppModel.self) private var model
    @State private var starting: FamilyChatDesk.Starting?

    var body: some View {
        if model.mayAskTheOthers, !model.exchanges.isEmpty {
            Button("Ask \(model.familyOtherAdults) too", systemImage: "person.badge.plus") { starting = model.startingFamilyChat() }
                .accessibilityIdentifier("ask-them-too")
                .sheet(item: $starting) { StartFamilyChatView(starting: $0).talksInFront() }
        }
    }
}

/// Before a conversation becomes a chat: what the other adult can't see in it, and the choices (`FamilyConversationCheck`).
/// Nothing goes until a tap. Then the chat itself.
struct StartFamilyChatView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let starting: FamilyChatDesk.Starting
    @State private var started: FamilyChat.ID?
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            if let started {
                FamilyChatView(chatID: started).wayOut(.close)
            } else {
                choices
            }
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 520)
        #endif
    }

    private var choices: some View {
        let check = starting.check
        return Form {
            Section {
                Text(check.summary(to: model.familyOtherAdults))
                ForEach(check.findings) { Text($0.sentence) }
            } footer: {
                FooterText("The questions and answers go into a chat you both write in. Your own conversation stays as it is.")
            }
            .lookRows()
            Section {
                if check.isClear {
                    Button("Start the chat") { start(.shareAll) }.accessibilityIdentifier("start-family-chat")
                } else {
                    if FamilyChatRules.mayCarryAll(check) {
                        Button("Go ahead with all of it") { start(.shareAll) }
                    } else if check.canShareAll {
                        Text(FamilyChatWords.onlyMeStays)
                    }
                    if check.turnsLeftWithout > 0 {
                        Button("Start one without those") { start(.newWithout) }.accessibilityIdentifier("start-family-chat-without")
                    } else {
                        Text(FamilyChatWords.nothingLeft).foregroundStyle(Brand.inkMuted)
                    }
                }
                if let problem { NoticeRow(problem, kind: .problem) }
            }
            .lookRows()
        }
        .lookPage()
        .navigationTitle("Ask \(model.familyOtherAdults) too")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .wayOut(.cancel(hasChanges: false))
    }

    private func start(_ choice: FamilyConversationCheck.Choice) {
        switch model.startFamilyChat(from: starting, choice: choice) {
        case .success(let id): started = id
        case .failure(let why): problem = why.words
        }
    }
}

// MARK: Over whatever is in front

extension View {
    /// Opens the chats for a tap on the notice, from Home's menu or when they are asked for by name, once Inglenook is
    /// unlocked. Every layer has this, and the one in front takes what is asked for (`HomeTalkSheets`).
    func familyChatSheets(when isInFront: Bool) -> some View { modifier(FamilyChatSheets(isInFront: isInFront)) }
}

private struct FamilyChatSheets: ViewModifier {
    @Environment(AppModel.self) private var model
    let isInFront: Bool
    /// Taken from the desk by this layer, so that no other shows it as well.
    @State private var opened: FamilyChatDesk.Opened?
    @State private var starting: FamilyChatDesk.Starting?

    func body(content: Content) -> some View {
        let desk = model.familyChatDesk
        content
            // Each on a view of its own: two sheets on one view get in each other's way.
            .background {
                Color.clear.sheet(item: $opened) { opened in
                    NavigationStack {
                        Group {
                            if let chat = opened.chat { FamilyChatView(chatID: chat) } else { FamilyChatsView() }
                        }
                        .wayOut(.close)
                    }
                    #if os(macOS)
                    .frame(minWidth: 480, minHeight: 560)
                    #endif
                    .talksInFront()
                }
            }
            .background {
                Color.clear.sheet(item: $starting) { StartFamilyChatView(starting: $0).talksInFront() }
            }
            .onChange(of: isInFront && model.familyChatOn && desk.opened != nil, initial: true) { _, isAsked in
                guard isAsked else { return }
                opened = desk.opened
                desk.opened = nil
            }
            .onChange(of: isInFront && desk.starting != nil, initial: true) { _, isAsked in
                guard isAsked else { return }
                starting = desk.starting
                desk.starting = nil
            }
    }
}

/// One of these screens as it is with something in it, for a shot (`SettingsScreen`).
struct FamilyChatShot: View {
    enum Part { case chat, option, starting, details }
    @Environment(AppModel.self) private var model
    let part: Part
    @State private var showing = true

    var body: some View {
        if let chat = model.familyChats.first {
            switch part {
            case .chat: FamilyChatView(chatID: chat.id)
            case .option:
                FamilyChatView(chatID: chat.id).sheet(isPresented: $showing) {
                    FamilyChatOptionForm(chatID: chat.id, draft: ChatOptionDraft(name: "The green one", price: "£95")) {}.talksInFront()
                }
            case .details: FamilyChatDetailsView(chatID: chat.id)
            case .starting:
                #if DEBUG
                if let starting = model.startingFamilyChat(past: FamilyChatSeed.conversation) { StartFamilyChatView(starting: starting) }
                #else
                EmptyView()
                #endif
            }
        }
    }
}
