import Foundation

// A chat both adults write in, with Inglenook in it (asked for by Michael, 26 and 30 Dec 2026), switched off with the
// rest of Family in this build. `FamilyConversations` shares a conversation that is over; this is one they have together.
//
// Everything in a chat is its own record: the chat, each message, each option, each adult's view of an option, the one
// that was chosen, and each adult's yes to a company. So two phones writing at once never change the same record, and
// both end up with the same chat in the same order, whatever order it arrives in.
//
// - Words can't be edited. Taking one back, or the whole chat, leaves a record with no words in it, as for every shared
//   item, and each phone drops its copy at its next sync.
// - Order is a number that is always past everything the writer had seen, so an answer never comes before its question,
//   even when one phone's clock is behind.
// - How long a chat is kept belongs to the chat, and either adult may change it. When its time is up, the first phone to
//   open takes it back for both, so none of it is left in iCloud.
// - It is for the adults in the family when it was started. One who joins later isn't shown it, and a child never is.

/// What travels for a chat.
public enum SharedChat: Codable, Sendable, Hashable {
    case room(SharedChatRoom)
    case message(SharedChatMessage)
    case option(SharedChatOption)
    case view(SharedChatView)
    case pick(SharedChatPick)
    case agreement(SharedChatAgreement)

    static let prefix = "chat."
    /// Thousandths of a second since 1970, or a little past them. Further on than this is no time at all, and would leave
    /// nowhere for the next message to go.
    static let orders = 1...(1 << 60)

    static func name(room id: UUID) -> String { prefix + "room." + id.uuidString }
    static func name(message id: UUID) -> String { prefix + "message." + id.uuidString }
    static func name(option id: UUID) -> String { prefix + "option." + id.uuidString }

    /// The record's name, the same on every phone, which iCloud can read. One that would say who thinks what is a hash, with
    /// the chat's salt in it, which is only ever sealed.
    var recordName: String {
        switch self {
        case .room(let room): Self.name(room: room.id)
        case .message(let message): Self.name(message: message.id)
        case .option(let option): Self.name(option: option.id)
        case .view(let view): Self.prefix + "view." + FamilyItem.hashed([view.salt, view.optionID, view.by].map(\.uuidString).joined(separator: "|"))
        // One for each chat, so two adults choosing at once settle on one.
        case .pick(let pick): Self.prefix + "pick." + pick.chatID.uuidString
        case .agreement(let yes):
            Self.prefix + "yes." + FamilyItem.hashed([yes.salt.uuidString, yes.by.uuidString, yes.company.kind.rawValue, yes.company.whose?.uuidString ?? "",
                                                      yes.company.place ?? ""].joined(separator: "|"))
        }
    }

    var chatID: UUID {
        switch self {
        case .room(let room): room.id
        case .message(let message): message.chatID
        case .option(let option): option.chatID
        case .view(let view): view.chatID
        case .pick(let pick): pick.chatID
        case .agreement(let yes): yes.chatID
        }
    }

    /// Who wrote it. Nil for the chat itself, whose keeping either adult may change.
    var by: UUID? {
        switch self {
        case .room: nil
        case .message(let message): message.from
        case .option(let option): option.from
        case .view(let view): view.by
        case .pick(let pick): pick.by
        case .agreement(let yes): yes.by
        }
    }

    /// Every word in it, for the gate.
    var texts: [String] {
        switch self {
        case .room(let room): [room.title]
        case .message(let message): [message.text]
        case .option(let option): ChatOptionDraft(name: option.name, price: option.price, line: option.line, link: option.link).texts
        case .view, .pick, .agreement: []
        }
    }

    func validate() throws {
        switch self {
        case .room(let room): try room.validate()
        case .message(let message): try message.validate()
        case .option(let option): try option.validate()
        case .view, .pick: break
        case .agreement(let yes):
            try yes.company.validate()
        }
    }
}

public struct SharedChatRoom: Codable, Sendable, Hashable, Identifiable {
    public static let maxTitleLength = 80
    public static let maxPeople = 12

    public var id: UUID
    public var from: UUID
    /// The adults in the family when it was started, whoever started it included.
    public var people: [UUID]
    public var title: String
    public var keep: ConversationKeep
    public var at: Date
    /// Goes into the names of the records that say what one adult thinks (`SharedChat.recordName`), and nowhere else.
    var salt = UUID()

    func validate() throws {
        try FamilyLimits.text(title, max: Self.maxTitleLength, what: "Title")
        guard (1...Self.maxPeople).contains(people.count), Set(people).count == people.count, people.contains(from) else {
            throw FamilyModelError.invalid("The people in a chat aren't right")
        }
        guard FamilyChatRules.keeps.contains(keep) else { throw FamilyModelError.invalid("A chat can't be kept for that long") }
    }
}

public struct SharedChatMessage: Codable, Sendable, Hashable, Identifiable {
    public static let maxLength = 6_000

    public var id: UUID
    public var chatID: UUID
    /// Who wrote it, or for an answer who asked for it.
    public var from: UUID
    public var text: String
    /// When it was written, to show. `order` decides where it goes.
    public var at: Date
    public var order: Int
    /// Inglenook's words, not the adult's.
    public var isAnswer: Bool
    /// Which brain gave the answer. Nil when plain code did, or it isn't known.
    public var brain: BrainKind?
    /// It was said before the chat began, in a conversation this one was started from.
    public var fromBefore: Bool

    func validate() throws {
        try FamilyLimits.text(text, max: Self.maxLength, what: "Message")
        guard SharedChat.orders.contains(order) else { throw FamilyModelError.invalid("A message has no place") }
        guard isAnswer || brain == nil else { throw FamilyModelError.invalid("Only an answer has a brain") }
    }
}

/// Something they might get: a card both can see.
public struct SharedChatOption: Codable, Sendable, Hashable, Identifiable {
    public static let maxNameLength = 80
    public static let maxPriceLength = 30
    public static let maxLineLength = 200

    public var id: UUID
    public var chatID: UUID
    public var from: UUID
    public var name: String
    /// As it was typed: "£120". Empty when there is none.
    public var price: String
    public var line: String
    /// An https address, opened only by a tap (`ChatLink`). Empty when there is none.
    public var link: String
    public var at: Date
    public var order: Int

    func validate() throws {
        try FamilyLimits.text(name, max: Self.maxNameLength, what: "Name")
        guard price.count <= Self.maxPriceLength, line.count <= Self.maxLineLength else { throw FamilyModelError.invalid("The words on an option are too long") }
        guard link.isEmpty || ChatLink.checked(link) != nil else { throw FamilyModelError.invalid("Not a safe link") }
        guard SharedChat.orders.contains(order) else { throw FamilyModelError.invalid("An option has no place") }
    }
}

/// One adult's view of an option: they like it, or it's ruled out. No view is no record.
public struct SharedChatView: Codable, Sendable, Hashable {
    public var chatID: UUID
    public var optionID: UUID
    public var by: UUID
    public var likes: Bool
    /// The chat's own (`SharedChatRoom.salt`).
    var salt: UUID
}

/// "We're getting this one."
public struct SharedChatPick: Codable, Sendable, Hashable {
    public var chatID: UUID
    public var optionID: UUID
    public var by: UUID
    public var at: Date
}

/// One adult's yes to this chat's messages going to one place, asked once for each.
public struct SharedChatAgreement: Codable, Sendable, Hashable {
    public var chatID: UUID
    public var by: UUID
    public var company: ChatRecipient
    public var at: Date
    /// The chat's own (`SharedChatRoom.salt`).
    var salt: UUID
}

/// Where a chat's messages may go: one company, or the Ollama computer of one of the adults, at the address it has now.
public struct ChatRecipient: Codable, Sendable, Hashable {
    public let kind: BrainKind
    /// Whose Ollama computer it is, and a fingerprint of its address. Nil for a company.
    let whose: UUID?
    let place: String?

    public init(_ kind: BrainKind) {
        self.kind = kind
        whose = nil
        place = nil
    }

    init(ollamaOf member: UUID, place: String) {
        kind = .ollama
        whose = member
        self.place = place
    }

    public static let onDevice = ChatRecipient(.onDevice), claude = ChatRecipient(.claude), openAI = ChatRecipient(.openAI), gemini = ChatRecipient(.gemini)

    func validate() throws {
        guard kind.leavesDevice else { throw FamilyModelError.invalid("Nothing leaves the device for that brain") }
        guard (kind == .ollama) == (whose != nil && place != nil) else { throw FamilyModelError.invalid("It isn't said whose computer it is") }
    }
}

/// A web address in an option. Https only, with no sign-in hidden in it, and nothing opens until a tap.
public enum ChatLink {
    public static let maxLength = 500

    public static func checked(_ typed: String) -> URL? {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= maxLength, !text.contains(where: \.isWhitespace),
              let parts = URLComponents(string: text), parts.scheme?.lowercased() == "https",
              parts.user == nil, parts.password == nil, let host = parts.host, host.contains("."),
              !host.hasPrefix("."), !host.hasSuffix(".") else { return nil }
        return parts.url
    }

    /// The address as words, so that what may not be written in a chat isn't in one either.
    static func words(_ link: String) -> String {
        (link.removingPercentEncoding ?? link).split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }

    /// The site's name, to show in place of the whole address.
    public static func site(_ url: URL) -> String {
        let host = url.host ?? ""
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}

extension FamilyItem {
    var asChat: SharedChat? { if case .chat(let value) = self { return value }; return nil }
}

// MARK: As a screen shows it

/// One chat as it is on this phone.
public struct FamilyChat: Sendable, Equatable, Identifiable {
    public struct Message: Sendable, Equatable, Identifiable {
        public var id: UUID
        var from: UUID
        /// "You", a name, or "Someone who has left". For an answer, who asked.
        public var name: String
        public var isMine: Bool
        public var text: String
        public var at: Date
        public var isAnswer: Bool
        public var brain: BrainKind?
        public var fromBefore: Bool

        /// "Answered by Claude (Anthropic)". Nil for what an adult wrote.
        public var answeredBy: String? {
            guard isAnswer else { return nil }
            return "Answered by " + (brain?.noun ?? "Inglenook")
        }
    }

    public struct Option: Sendable, Equatable, Identifiable {
        public var id: UUID
        var from: UUID
        public var fromName: String
        public var isMine: Bool
        public var name: String
        public var price: String
        public var line: String
        public var link: URL?
        /// The others who like it, or have ruled it out, by name. Never a count.
        public var liked: [String]
        public var ruledOut: [String]
        /// This phone's adult's own view: true for liked, false for ruled out.
        public var myView: Bool?
        /// "Robin said: we're getting this one."
        public var chosenBy: String?

        public var isChosen: Bool { chosenBy != nil }

        /// "You like it. Robin has ruled it out." Empty while nobody has said.
        public var views: String { views(calling: "You") }

        /// The same, with a name for this phone's adult.
        func views(calling me: String) -> String {
            func line(_ names: [String], one: String, more: String) -> String? {
                guard !names.isEmpty else { return nil }
                let isOne = names.count == 1 && names != ["You"]
                return "\(FamilyConversationCheck.Finding.list(names)) \(isOne ? one : more) it"
            }
            let likers = (myView == true ? [me] : []) + liked, against = (myView == false ? [me] : []) + ruledOut
            let lines = [line(likers, one: "likes", more: "like").map { $0 + "." },
                         line(against, one: "has ruled", more: "have ruled").map { $0 + " out." }]
            return lines.compactMap { $0 }.joined(separator: " ")
        }
    }

    public enum Entry: Sendable, Equatable, Identifiable {
        case message(Message)
        case option(Option)

        public var id: UUID {
            switch self {
            case .message(let message): message.id
            case .option(let option): option.id
            }
        }

        var from: UUID {
            switch self {
            case .message(let message): message.from
            case .option(let option): option.from
            }
        }
    }

    public var id: UUID
    public var title: String
    public var keep: ConversationKeep
    /// The other adults in it who are still in the family.
    public var others: [FamilyMember]
    public var entries: [Entry]
    /// When something was last written in it.
    public var lastAt: Date
    /// Who has said yes to each place its messages may go.
    var agreed: [ChatRecipient: Set<UUID>]
    /// Something came in that hasn't been read here.
    public var hasNew: Bool
    var me: UUID
    var salt: UUID

    public var messages: [Message] {
        entries.compactMap { entry in
            if case .message(let message) = entry { return message }
            return nil
        }
    }

    public var options: [Option] {
        entries.compactMap { entry in
            if case .option(let option) = entry { return option }
            return nil
        }
    }

    public var chosen: Option? { options.first { $0.isChosen } }

    /// "Robin", or "Robin and Gran".
    public var otherNames: String {
        others.isEmpty ? "the other adult" : FamilyConversationCheck.Finding.list(others.map(\.name))
    }

    /// Where this chat's messages would go with a brain set up on this phone.
    public func recipient(for settings: BrainSettings) -> ChatRecipient {
        guard settings.kind == .ollama else { return ChatRecipient(settings.kind) }
        let address = HostName.scheme(of: settings.ollamaHost) + "://" + (HostName.hostAndPort(of: settings.ollamaHost) ?? "").lowercased()
        return ChatRecipient(ollamaOf: me, place: FamilyItem.hashed(salt.uuidString + "|" + address))
    }

    /// "Anthropic", or "Robin's Ollama computer".
    public func name(of recipient: ChatRecipient) -> String {
        guard let whose = recipient.whose else { return ConsentBook.recipient(recipient.kind) }
        if whose == me { return "your Ollama computer" }
        return others.first { $0.id == whose }.map { "\($0.name)'s Ollama computer" } ?? "an Ollama computer"
    }

    public func hasAgreed(to recipient: ChatRecipient) -> Bool { agreed[recipient]?.contains(me) == true }

    /// The other adults whose yes to this is still to come.
    public func stillToAgree(to recipient: ChatRecipient) -> [FamilyMember] {
        others.filter { agreed[recipient]?.contains($0.id) != true }
    }

    /// Whether every adult in it has said yes to its messages going there.
    public func mayGo(to recipient: ChatRecipient) -> Bool {
        !recipient.kind.leavesDevice || (hasAgreed(to: recipient) && stillToAgree(to: recipient).isEmpty)
    }

    /// The adults whose words may go there: in the family now, with a yes that stands. Nobody else's do, such as those of
    /// someone who has left.
    public func heard(by recipient: ChatRecipient) -> Set<UUID> {
        Set(([me] + others.map(\.id)).filter { agreed[recipient]?.contains($0) == true })
    }

    /// Whether something in it was written by someone whose words don't go there.
    public func leavesOut(for recipient: ChatRecipient) -> Bool {
        guard recipient.kind.leavesDevice else { return false }
        let whose = heard(by: recipient)
        return entries.contains { !whose.contains($0.from) }
    }

    /// Whether what was made ready to go there still may: nobody whose words are in it has taken their yes back or left.
    public func stillMayGo(to recipient: ChatRecipient, heard before: Set<UUID>) -> Bool {
        mayGo(to: recipient) && (!recipient.kind.leavesDevice || before.isSubset(of: heard(by: recipient)))
    }

    /// Where this phone's adult has said it may go.
    public var agreedByMe: [ChatRecipient] { inOrder { hasAgreed(to: $0) } }

    /// What another adult in it has said yes to, that waits for this phone's adult.
    public var askedOfMe: [ChatRecipient] {
        inOrder { recipient in !hasAgreed(to: recipient) && others.contains { agreed[recipient]?.contains($0.id) == true } }
    }

    private func inOrder(_ which: (ChatRecipient) -> Bool) -> [ChatRecipient] {
        agreed.keys.filter(which).sorted { ($0.kind.rawValue, $0.place ?? "") < ($1.kind.rawValue, $1.place ?? "") }
    }

    /// Who asked for one of those: "Robin".
    public func askers(of recipient: ChatRecipient) -> String {
        let names = others.filter { agreed[recipient]?.contains($0.id) == true }.map(\.name)
        return names.isEmpty ? "Someone" : FamilyConversationCheck.Finding.list(names)
    }
}
