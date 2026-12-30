import Foundation

// What a phone does with its chats (`FamilyChat`): write in them, take things back, and show them. All of it goes
// through `FamilyReplica.share`, so the gate decides what may leave (`FamilyShareGate`), and nothing is sealed or sent
// until the next sync.

extension FamilyReplica {
    // MARK: Reading

    /// Every chat this phone's adult is in, the last one written in first.
    public var chats: [FamilyChat] {
        guard phase == .member, let me = memberID else { return [] }
        let all = chatRecords
        return all.keys.compactMap { chat($0, me: me, from: all) }
            .sorted { ($0.lastAt, $0.id.uuidString) > ($1.lastAt, $1.id.uuidString) }
    }

    public func chat(_ id: UUID) -> FamilyChat? {
        guard phase == .member, let me = memberID else { return nil }
        return chat(id, me: me, from: chatRecords)
    }

    /// Whether anything in a chat waits to be read here.
    public var hasNewInChats: Bool { !newInChats.isEmpty && chats.contains { $0.hasNew } }

    /// The live chat records by chat. One that names another writer than its record does is left out. Both are as the phone
    /// that sent it says: a record is sealed with the family's key, and not signed by a person.
    private var chatRecords: [UUID: [SharedChat]] {
        let genuine = live(\.asChat).filter { shared, record in shared.by == nil || shared.by == record.author }
        return Dictionary(grouping: genuine.map(\.0), by: \.chatID)
    }

    private func chat(_ id: UUID, me: UUID, from all: [UUID: [SharedChat]]) -> FamilyChat? {
        guard let records = all[id] else { return nil }
        var room: SharedChatRoom?
        var pick: SharedChatPick?
        var views: [UUID: [SharedChatView]] = [:]
        var agreed: [ChatRecipient: Set<UUID>] = [:]
        for record in records {
            switch record {
            case .room(let value): room = value
            case .pick(let value): pick = value
            case .view(let value): views[value.optionID, default: []].append(value)
            case .agreement(let value): agreed[value.company, default: []].insert(value.by)
            case .message, .option: break
            }
        }
        guard let room, room.people.contains(me) else { return nil }
        let here = adults
        let names = Dictionary(here.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        func name(_ member: UUID) -> String { member == me ? "You" : names[member] ?? "Someone who has left" }

        var placed: [(order: Int, entry: FamilyChat.Entry)] = []
        var lastAt = room.at
        for record in records {
            switch record {
            case .message(let message) where room.people.contains(message.from):
                lastAt = max(lastAt, message.fromBefore ? room.at : message.at)
                let shown = FamilyChat.Message(id: message.id, from: message.from, name: name(message.from), isMine: message.from == me, text: message.text,
                                               at: message.at, isAnswer: message.isAnswer, brain: message.brain, fromBefore: message.fromBefore)
                placed.append((order: message.order, entry: .message(shown)))
            case .option(let option) where room.people.contains(option.from):
                lastAt = max(lastAt, option.at)
                // Someone who has left the family has no say any more.
                let said = (views[option.id] ?? []).filter { room.people.contains($0.by) && names[$0.by] != nil }
                let others = said.filter { $0.by != me }
                let mine = said.first { $0.by == me }
                let chooser = pick?.optionID == option.id ? pick?.by : nil
                let shown = FamilyChat.Option(id: option.id, from: option.from, fromName: name(option.from), isMine: option.from == me, name: option.name,
                                              price: option.price, line: option.line, link: ChatLink.checked(option.link),
                                              liked: others.filter { $0.likes }.map { name($0.by) }.sorted(),
                                              ruledOut: others.filter { !$0.likes }.map { name($0.by) }.sorted(),
                                              myView: mine?.likes, chosenBy: chooser.map { name($0) })
                placed.append((order: option.order, entry: .option(shown)))
            case .room, .message, .option, .view, .pick, .agreement: break
            }
        }
        placed.sort { ($0.order, $0.entry.id.uuidString) < ($1.order, $1.entry.id.uuidString) }
        let hasNew = records.contains { newInChats.contains($0.recordName) }
        return FamilyChat(id: id, title: room.title, keep: room.keep, others: here.filter { $0.id != me && room.people.contains($0.id) },
                          entries: placed.map(\.entry), lastAt: lastAt, agreed: agreed, hasNew: hasNew, me: me, salt: room.salt)
    }

    // MARK: Writing

    /// A place after everything this phone has seen in the chat.
    private func nextOrder(in chat: UUID, now: Date) -> Int {
        let last = (chatRecords[chat] ?? []).map { record -> Int in
            switch record {
            case .message(let message): message.order
            case .option(let option): option.order
            case .room, .view, .pick, .agreement: 0
            }
        }.max() ?? 0
        return max(Int(now.timeIntervalSince1970 * 1_000), last + 1)
    }

    /// Shares one record, with a plain line when it can't go.
    private mutating func put(_ shared: SharedChat, now: Date) throws {
        do {
            try share(.chat(shared), choices: FamilySharingChoices(chat: takesChats), now: now)
        } catch let error as FamilyModelError {
            throw FamilyReplicaError.refused(FamilyChatWords.words(for: error))
        }
    }

    private func room(_ id: UUID) throws -> SharedChatRoom {
        for case .room(let room) in chatRecords[id] ?? [] { return room }
        throw FamilyReplicaError.refused(FamilyChatWords.gone)
    }

    /// Starts one with every adult in the family.
    @discardableResult
    public mutating func startChat(title: String, keep: ConversationKeep, now: Date = Date()) throws -> UUID {
        guard let me = memberID, phase == .member else { throw FamilyReplicaError.notReady("This phone isn't in the family yet.") }
        let people = adults.map(\.id)
        guard people.count > 1 else { throw FamilyReplicaError.refused(FamilyChatWords.nobodyElse) }
        let short = String(ConversationTitle.of(title).prefix(SharedChatRoom.maxTitleLength))
        let room = SharedChatRoom(id: UUID(), from: me, people: people, title: short.isEmpty ? "A family chat" : short,
                                  keep: FamilyChatRules.starting(keep), at: now)
        try put(.room(room), now: now)
        return room.id
    }

    /// Puts an adult's words in a chat, or Inglenook's answer to them.
    /// - Parameters:
    ///   - before: when it was said, for a turn of a conversation the chat was started from.
    @discardableResult
    public mutating func say(_ text: String, in chat: UUID, isAnswer: Bool = false, brain: BrainKind? = nil, before: Date? = nil,
                             now: Date = Date()) throws -> UUID {
        _ = try room(chat)
        guard let me = memberID else { throw FamilyReplicaError.refused(FamilyChatWords.gone) }
        guard (chatRecords[chat] ?? []).count < FamilyChatRules.mostInAChat else { throw FamilyReplicaError.refused(FamilyChatWords.full) }
        let message = SharedChatMessage(id: UUID(), chatID: chat, from: me, text: text.trimmingCharacters(in: .whitespacesAndNewlines),
                                        at: before ?? now, order: nextOrder(in: chat, now: now), isAnswer: isAnswer, brain: isAnswer ? brain : nil,
                                        fromBefore: before != nil)
        try put(.message(message), now: now)
        chatBellDue = true
        return message.id
    }

    @discardableResult
    public mutating func addOption(_ draft: ChatOptionDraft, in chat: UUID, now: Date = Date()) throws -> UUID {
        _ = try room(chat)
        guard let me = memberID else { throw FamilyReplicaError.refused(FamilyChatWords.gone) }
        guard (chatRecords[chat] ?? []).count < FamilyChatRules.mostInAChat else { throw FamilyReplicaError.refused(FamilyChatWords.full) }
        let clean = try draft.cleaned()
        let option = SharedChatOption(id: UUID(), chatID: chat, from: me, name: clean.name, price: clean.price, line: clean.line, link: clean.link,
                                      at: now, order: nextOrder(in: chat, now: now))
        try put(.option(option), now: now)
        chatBellDue = true
        return option.id
    }

    /// Likes an option, rules it out, or with nil says neither.
    public mutating func setView(of option: UUID, in chat: UUID, likes: Bool?, now: Date = Date()) throws {
        guard let me = memberID, hasOption(option, in: chat) else { throw FamilyReplicaError.refused(FamilyChatWords.gone) }
        let view = SharedChatView(chatID: chat, optionID: option, by: me, likes: likes ?? true, salt: try room(chat).salt)
        if likes == nil { return takeBack(.view(view), now: now) }
        try put(.view(view), now: now)
    }

    /// "We're getting this one." Either adult may say it, and another one said later takes its place.
    public mutating func choose(_ option: UUID, in chat: UUID, now: Date = Date()) throws {
        guard let me = memberID, hasOption(option, in: chat) else { throw FamilyReplicaError.refused(FamilyChatWords.gone) }
        try put(.pick(SharedChatPick(chatID: chat, optionID: option, by: me, at: now)), now: now)
    }

    /// Either adult may undo it, whoever chose.
    public mutating func unchoose(in chat: UUID, now: Date = Date()) {
        for case .pick(let pick) in chatRecords[chat] ?? [] { takeBack(.pick(pick), now: now) }
    }

    /// This phone's adult lets the chat's messages go to one place, or takes that back.
    public mutating func agree(to company: ChatRecipient, in chat: UUID, _ yes: Bool = true, now: Date = Date()) throws {
        let salt = try room(chat).salt
        guard let me = memberID else { throw FamilyReplicaError.refused(FamilyChatWords.gone) }
        let agreement = SharedChat.agreement(SharedChatAgreement(chatID: chat, by: me, company: company, at: now, salt: salt))
        if yes { try put(agreement, now: now) } else { takeBack(agreement, now: now) }
    }

    /// How long the chat is kept, for both.
    public mutating func keepChat(_ id: UUID, for keep: ConversationKeep, now: Date = Date()) throws {
        var changed = try room(id)
        guard changed.keep != keep else { return }
        changed.keep = keep
        try put(.room(changed), now: now)
    }

    private func hasOption(_ option: UUID, in chat: UUID) -> Bool {
        (chatRecords[chat] ?? []).contains { record in
            if case .option(let found) = record { return found.id == option }
            return false
        }
    }

    // MARK: Taking back

    /// Leaves a record with no words in it, even for one that hasn't been sent: a sync that was cut off may have sent it.
    private mutating func takeBack(_ shared: SharedChat, now: Date) {
        let item = FamilyItem.chat(shared)
        guard let entry = entries[item.recordName], !entry.record.deleted, !newerVersion.contains(item.recordName) else { return }
        write(item, deleted: true, now: now)
        newInChats.remove(item.recordName)
    }

    /// Takes back this adult's own message or option, or an answer they asked for, from both phones.
    public mutating func takeBackFromChat(_ id: UUID, in chat: UUID, now: Date = Date()) throws {
        for record in chatRecords[chat] ?? [] {
            switch record {
            case .message(let message) where message.id == id:
                guard message.from == memberID else { throw FamilyReplicaError.refused(FamilyChatWords.notYours) }
                takeBack(record, now: now)
            case .option(let option) where option.id == id:
                guard option.from == memberID else { throw FamilyReplicaError.refused(FamilyChatWords.notYours) }
                takeBack(record, now: now)
            case .view(let view) where view.optionID == id: takeBack(record, now: now)
            case .pick(let pick) where pick.optionID == id: takeBack(record, now: now)
            case .room, .message, .option, .view, .pick, .agreement: break
            }
        }
    }

    /// Takes the whole chat back, from both phones.
    public mutating func deleteChat(_ id: UUID, now: Date = Date()) {
        for (shared, _) in live(\.asChat) where shared.chatID == id { takeBack(shared, now: now) }
    }

    /// The person has looked at this chat.
    public mutating func readChat(_ id: UUID) {
        guard !newInChats.isEmpty else { return }
        newInChats.subtract((chatRecords[id] ?? []).map(\.recordName))
    }

    // MARK: Keeping

    /// Before each sync and at each unlock:
    /// - a chat whose time is up is taken back for both;
    /// - what someone wrote in a chat the other deleted meanwhile goes with it.
    public mutating func tidyChats(now: Date = Date()) {
        guard phase == .member, takesChats else { return }
        let everything = live(\.asChat).map(\.0)
        var rooms: [UUID: SharedChatRoom] = [:]
        var lastAt: [UUID: Date] = [:]
        for shared in everything {
            var at: Date?
            switch shared {
            case .room(let room):
                rooms[room.id] = room
                at = room.at
            case .message(let message): at = message.fromBefore ? nil : message.at
            case .option(let option): at = option.at
            case .view, .pick, .agreement: break
            }
            if let at { lastAt[shared.chatID] = max(lastAt[shared.chatID] ?? .distantPast, at) }
        }
        for (id, room) in rooms {
            guard let seconds = room.keep.seconds, let last = lastAt[id], now.timeIntervalSince(last) >= seconds else { continue }
            deleteChat(id, now: now)
        }
        for shared in everything where rooms[shared.chatID] == nil {
            // One whose chat hasn't come yet is left alone.
            guard entries[SharedChat.name(room: shared.chatID)]?.record.deleted == true else { continue }
            takeBack(shared, now: now)
        }
    }

    /// Whether this phone keeps the family's chats. Off, its copies go and none is taken in; the other phone keeps its own.
    /// This adult's yeses are taken back first. What was taken back stays until it has been sent, with no words in it.
    /// On again, the next sync reads everything from the start.
    public mutating func setTakesChats(_ on: Bool, now: Date = Date()) {
        guard takesChats != on else { return }
        if !on {
            for case (.agreement(let yes), _) in live(\.asChat) where yes.by == memberID { takeBack(.agreement(yes), now: now) }
        }
        takesChats = on
        newInChats = []
        chatBellDue = false
        if on {
            changeToken = nil
        } else {
            for (name, entry) in entries where name.hasPrefix(SharedChat.prefix) && !(entry.record.deleted && entry.pending) { entries[name] = nil }
        }
    }

    /// With the chat off, what was taken back goes from here once iCloud has it.
    mutating func dropChatIfOff(_ name: String) {
        guard !takesChats, name.hasPrefix(SharedChat.prefix), let entry = entries[name], !(entry.record.deleted && entry.pending) else { return }
        entries[name] = nil
    }

    /// Marks what another adult wrote as new, the first time it comes in.
    mutating func noteNew(_ incoming: FamilyRecord, isFirst: Bool) {
        switch incoming.item?.asChat {
        case .message?, .option?:
            if isFirst, incoming.author != memberID { newInChats.insert(incoming.name) }
        case nil:
            // Taken back.
            newInChats.remove(incoming.name)
        case .room?, .view?, .pick?, .agreement?:
            break
        }
    }

    // MARK: The bell

    /// A record of its own kind, saved again each time something is written, so iCloud can tell the other adults' phones
    /// that there is something new without either of them being open. It holds a random number and nothing else.
    var chatBell: FamilyCloudRecord? {
        guard chatBellDue, takesChats, phase == .member, adults.count > 1 else { return nil }
        return FamilyCloudRecord(name: "bell." + deviceID.uuidString, type: .chatBell, payload: Data(UUID().uuidString.utf8), tag: chatBellTag)
    }

    mutating func chatBellRang(_ saved: FamilyCloudRecord) {
        chatBellTag = saved.tag
        chatBellDue = false
    }

    /// iCloud has a later one of this phone's than it remembers: rung again on that at the next sync.
    mutating func chatBellMoved(_ server: FamilyCloudRecord) { chatBellTag = server.tag }
}

extension FamilyState {
    /// Switches the chat on or off on this phone.
    public mutating func setSharingChat(_ on: Bool, now: Date = Date()) {
        sharing.chat = on
        if !on { chatNotice = false }
        replica?.setTakesChats(on, now: now)
    }

    /// Whether iCloud should tell this phone that something was written: only with the chat and its notice on, in a family.
    public var wantsChatNotice: Bool { sharing.chat && chatNotice && endedNotice == nil && phase == .member }

    /// The chats to show, none while it is switched off here.
    public var chats: [FamilyChat] { sharing.chat ? replica?.chats ?? [] : [] }
}

#if DEBUG
extension FamilyReplica {
    /// What another adult wrote, as if it had come from their phone, for a UI test's seed (rule 7).
    public mutating func invent(_ text: String, from member: UUID, in chat: UUID, at date: Date, isAnswer: Bool = false, brain: BrainKind? = nil) {
        invent(.message(SharedChatMessage(id: UUID(), chatID: chat, from: member, text: text, at: date, order: nextOrder(in: chat, now: date),
                                          isAnswer: isAnswer, brain: brain, fromBefore: false)), from: member, at: date)
    }

    /// The same, for their view of an option, and for their yes to a company.
    public mutating func inventView(of option: UUID, by member: UUID, likes: Bool, in chat: UUID, at date: Date) {
        invent(.view(SharedChatView(chatID: chat, optionID: option, by: member, likes: likes, salt: (try? room(chat))?.salt ?? UUID())), from: member, at: date)
    }

    public mutating func inventYes(to company: ChatRecipient, by member: UUID, in chat: UUID, at date: Date) {
        invent(.agreement(SharedChatAgreement(chatID: chat, by: member, company: company, at: date, salt: (try? room(chat))?.salt ?? UUID())), from: member, at: date)
    }

    private mutating func invent(_ shared: SharedChat, from member: UUID, at date: Date) {
        let record = FamilyRecord(item: .chat(shared), counter: 1, deviceID: UUID(), author: member, at: date)
        noteNew(record, isFirst: true)
        entries[record.name] = Entry(record: record, serverTag: nil, pending: false, sealedEpoch: epoch)
    }
}
#endif
