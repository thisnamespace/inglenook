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

    /// The record's name, the same on every phone. One that would say who thinks what is a hash.
    var recordName: String {
        switch self {
        case .room(let room): Self.name(room: room.id)
        case .message(let message): Self.name(message: message.id)
        case .option(let option): Self.name(option: option.id)
        case .view(let view): Self.prefix + "view." + FamilyItem.hashed(view.optionID.uuidString + "|" + view.by.uuidString)
        // One for each chat, so two adults choosing at once settle on one.
        case .pick(let pick): Self.prefix + "pick." + pick.chatID.uuidString
        case .agreement(let yes):
            Self.prefix + "yes." + FamilyItem.hashed([yes.chatID.uuidString, yes.by.uuidString, yes.company.rawValue].joined(separator: "|"))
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
        case .option(let option): [option.name, option.line]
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
            guard yes.company.leavesDevice else { throw FamilyModelError.invalid("Nothing leaves the device for that brain") }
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
}

/// "We're getting this one."
public struct SharedChatPick: Codable, Sendable, Hashable {
    public var chatID: UUID
    public var optionID: UUID
    public var by: UUID
    public var at: Date
}

/// One adult's yes to this chat's messages going to one company, asked once for each.
public struct SharedChatAgreement: Codable, Sendable, Hashable {
    public var chatID: UUID
    public var by: UUID
    public var company: BrainKind
    public var at: Date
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
    }

    public var id: UUID
    public var title: String
    public var keep: ConversationKeep
    /// The other adults in it who are still in the family.
    public var others: [FamilyMember]
    public var entries: [Entry]
    /// When something was last written in it.
    public var lastAt: Date
    /// Who has said yes to each company.
    public var agreed: [BrainKind: Set<UUID>]
    /// Something came in that hasn't been read here.
    public var hasNew: Bool
    var me: UUID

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

    public func hasAgreed(to company: BrainKind) -> Bool { agreed[company]?.contains(me) == true }

    /// The other adults whose yes to this company is still to come.
    public func stillToAgree(to company: BrainKind) -> [FamilyMember] {
        others.filter { agreed[company]?.contains($0.id) != true }
    }

    /// Whether every adult in it has said yes to its messages going to this company.
    public func mayGo(to company: BrainKind) -> Bool {
        !company.leavesDevice || (hasAgreed(to: company) && stillToAgree(to: company).isEmpty)
    }

    /// Companies another adult has said yes to, that wait for this phone's adult.
    public var askedOfMe: [BrainKind] {
        BrainKind.allCases.filter { !(agreed[$0] ?? []).isEmpty && !hasAgreed(to: $0) }
    }

    /// Who asked for one of those: "Robin".
    public func askers(of company: BrainKind) -> String {
        let names = others.filter { agreed[company]?.contains($0.id) == true }.map(\.name)
        return names.isEmpty ? "Someone" : FamilyConversationCheck.Finding.list(names)
    }
}
