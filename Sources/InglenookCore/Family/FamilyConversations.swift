import Foundation

// Sharing a conversation with the family (stage 3, D4, switched off in this build; Michael's yes to
// question 88, 27 Dec 2026). Rule 6: "A conversation you share with the family: its answered turns,
// after Inglenook has shown you which turns name something the other adult can't see, on each adult's
// phone until either deletes it."
//
// What goes is the answered turns, with the family's names put back: the question and the reply. Never
// the label map that turns "Child B" into a name, never a change waiting for a tap, never the brain or
// the access the turns belong to. So the other phone can't send them on to a brain as history: they
// arrive as words someone else wrote, and anything Ask proposes from them waits for a tap (rule 4).
//
// Before anything is shared, `FamilyConversationCheck` lists the turns that name something the other
// adult can't see, and the user chooses: share it all, start a new one without those turns, or cancel.
// A turn with a health detail or a security code is never shared (`FamilyRules.mayShare(.health)`).
//
// Each phone keeps its own copy in Past conversations, under Family. Deleting it on one phone takes the
// family's copy out of iCloud, so a phone that hasn't fetched it yet never will; a phone that already
// has it keeps it until its own adult deletes it.

/// A conversation as the family shares it: answered turns only.
public struct SharedConversation: Codable, Sendable, Hashable, Identifiable {
    public static let maxTurns = 20
    public static let maxQuestionLength = 1_000
    public static let maxReplyLength = 6_000

    public struct Turn: Codable, Sendable, Hashable {
        public var question: String
        public var reply: String
        /// An answer pasted back from the Claude app, rather than a question.
        public var pasted: Bool

        public init(question: String, reply: String, pasted: Bool = false) {
            self.question = question
            self.reply = reply
            self.pasted = pasted
        }
    }

    public var id: UUID
    /// The member who shared it. Only they may.
    public var from: UUID
    public var turns: [Turn]
    /// When its last turn was answered.
    public var at: Date

    public init(id: UUID = UUID(), from: UUID, turns: [Turn], at: Date) {
        self.id = id
        self.from = from
        self.turns = turns
        self.at = at
    }

    /// No turns is how a conversation taken back is written, so its words don't stay in iCloud.
    func validate() throws {
        guard turns.count <= Self.maxTurns else {
            throw FamilyModelError.invalid("A shared conversation has at most \(Self.maxTurns) questions")
        }
        for turn in turns {
            guard turn.question.count <= Self.maxQuestionLength, turn.reply.count <= Self.maxReplyLength else {
                throw FamilyModelError.invalid("A question or answer is too long to share")
            }
        }
    }

    /// The thread as Past conversations keeps it on the phone that receives it: no brain, no access, no
    /// labels and nothing waiting, and marked as words someone else wrote.
    func thread() -> KeptThread {
        KeptThread(touchedAt: at, exchanges: turns.map { KeptExchange(question: $0.question, pasted: $0.pasted, reply: $0.reply) },
                   sawOthers: true)
    }
}

/// What the check found in a conversation before it is shared.
public struct FamilyConversationCheck: Sendable, Equatable {
    /// Why a turn names something the other adult can't see.
    public enum Reason: Sendable, Hashable, Comparable {
        case calendar, list, others, gift, bought, onlyMe, money, detail(ShieldDetail), health, securityCode

        public var phrase: String {
            switch self {
            case .calendar: "a calendar you don't share"
            case .list: "a list you don't share"
            case .others: "something someone else wrote, such as an email"
            case .gift: "a gift idea"
            case .bought: "something you bought as a present"
            case .onlyMe: "something marked Only me"
            case .money: "an amount of money"
            case .detail(let detail): detail.phrase
            case .health: "a health detail"
            case .securityCode: "a security code"
            }
        }

        /// Never shared, whatever is chosen: Apple limits health details in iCloud, a code is never passed on,
        /// and a present may be for the adult it would go to (Michael's decisions 105 and 106, 27 Dec 2026).
        public var neverShared: Bool { self == .health || self == .securityCode || self == .gift || self == .bought }
    }

    /// Something this phone knows that the other adult can't see, to look for in the turns.
    public struct Private: Sendable, Hashable {
        public var words: String
        public var reason: Reason

        public init(_ words: String, _ reason: Reason) {
            self.words = words
            self.reason = reason
        }
    }

    /// One turn that names something private.
    public struct Finding: Sendable, Equatable, Identifiable {
        /// Its place in the conversation, from 0.
        public var turn: Int
        public var question: String
        public var reasons: [Reason]
        /// The private things it names, as this phone knows them: "Lego Orchid".
        public var named: [String]
        public var id: Int { turn }

        /// "Question 2 names Lego Orchid: a gift idea."
        public var sentence: String {
            let what = named.isEmpty ? "" : " " + named.map { "\u{201C}\($0)\u{201D}" }.joined(separator: ", ")
            return "Question \(turn + 1)\(what.isEmpty ? " has" : " names\(what):") \(Self.list(reasons.map(\.phrase)))."
        }

        static func list(_ phrases: [String]) -> String {
            guard let last = phrases.last else { return "" }
            return phrases.count == 1 ? last : phrases.dropLast().joined(separator: ", ") + " and " + last
        }
    }

    public enum Choice: Sendable, Equatable {
        case shareAll, newWithout, cancel
    }

    public let turns: [SharedConversation.Turn]
    public let touchedAt: Date
    public let findings: [Finding]

    /// - Parameters:
    ///   - thread: the conversation as it is kept. Its names are put back; its labels and changes waiting stay here.
    ///   - privateThings: what this phone knows the other adult can't see (`privateThings(...)`).
    ///   - home: the family's home, which the cloud shield also looks for.
    public init(_ thread: KeptThread, privateThings: [Private], home: [String] = [], now: Date = Date()) {
        let named = thread.named()
        turns = named.exchanges.map { SharedConversation.Turn(question: $0.question, reply: $0.reply, pasted: $0.pasted) }
        touchedAt = thread.touchedAt
        let shield = CloudShield(rules: .standard, names: nil, home: home, now: now)
        let things = privateThings.filter { $0.words.trimmingCharacters(in: .whitespaces).count >= Self.shortest }
        findings = named.exchanges.enumerated().compactMap { index, exchange in
            let text = exchange.question + "\n" + exchange.reply
            var reasons = Set<Reason>()
            var names: [String] = []
            for thing in things where Self.names(thing.words, in: text) {
                reasons.insert(thing.reason)
                if !names.contains(thing.words) { names.append(thing.words) }
            }
            if exchange.sawOthers { reasons.insert(.others) }
            if SearchShield.hasPersonalHealth(text) { reasons.insert(.health) }
            do {
                for detail in try shield.plainClean(CloudWords(question: text)).removed where detail != .name {
                    reasons.insert(detail == .amount ? .money : detail == .health ? .health : .detail(detail))
                }
            } catch {
                reasons.insert(.securityCode)
            }
            guard !reasons.isEmpty else { return nil }
            return Finding(turn: index, question: exchange.question, reasons: reasons.sorted(), named: names)
        }
    }

    /// Shorter words than this match too much to be worth naming.
    static let shortest = 4

    /// Whether the text holds these words as whole words, whatever the case and accents.
    static func names(_ words: String, in text: String) -> Bool {
        let fold: (String) -> String = { $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        let wanted = fold(words.trimmingCharacters(in: .whitespacesAndNewlines)), haystack = fold(text)
        var start = haystack.startIndex
        while let found = haystack.range(of: wanted, range: start..<haystack.endIndex) {
            let before = found.lowerBound == haystack.startIndex ? nil : haystack[haystack.index(before: found.lowerBound)]
            let after = found.upperBound == haystack.endIndex ? nil : haystack[found.upperBound]
            if !(before?.isLetter ?? false) && !(before?.isNumber ?? false) && !(after?.isLetter ?? false) && !(after?.isNumber ?? false) {
                return true
            }
            start = haystack.index(after: found.lowerBound)
        }
        return false
    }

    public var isClear: Bool { findings.isEmpty }

    /// False when a turn holds something never shared, so only a new one without it is offered.
    public var canShareAll: Bool { !findings.contains { $0.reasons.contains(where: \.neverShared) } }

    /// How many turns a new one without those details would keep.
    public var turnsLeftWithout: Int { turns.count - findings.count }

    /// What the sheet says above the findings.
    public func summary(to adult: String) -> String {
        guard !findings.isEmpty else { return "Nothing in this conversation names anything \(adult) can't see." }
        let count = findings.count
        let some = "\(count) of \(turns.count) \(turns.count == 1 ? "question names" : "questions name") something \(adult) can't see."
        return canShareAll ? some : some + " A health detail, a security code or a present is never shared, so share it without those."
    }

    /// Which turns go for a choice, by their places. Nil when it was cancelled, or for all of it when a turn can't be shared.
    func places(_ choice: Choice) -> [Int]? {
        switch choice {
        case .cancel: return nil
        case .shareAll: return canShareAll ? Array(turns.indices) : nil
        case .newWithout:
            let flagged = Set(findings.map(\.turn))
            return turns.indices.filter { !flagged.contains($0) }
        }
    }

    /// The conversation to share for a choice, or nil: cancelled, nothing left, or all of it when a turn
    /// can't be shared.
    public func shared(_ choice: Choice, from member: UUID, id: UUID = UUID()) -> SharedConversation? {
        guard let kept = places(choice)?.map({ turns[$0] }), !kept.isEmpty else { return nil }
        return SharedConversation(id: id, from: member, turns: kept, at: touchedAt)
    }

    // MARK: What the other adult can't see

    /// What this phone knows that the other adult can't see:
    /// - events and reminders in calendars and lists no family tag names, or marked Only me;
    /// - gift ideas, and what was bought as a present for a collection.
    /// Calendars and lists a person tag names are shared through iCloud, so the other adult sees them.
    public static func privateThings(events: [FamilyEvent] = [], reminders: [FamilyReminder] = [], sharedTags: [SharedPersonTag] = [],
                                     onlyMe: OnlyMe = OnlyMe(), gifts: GiftBook = .empty, collections: [ItemCollection] = []) -> [Private] {
        let calendars = Set(sharedTags.filter { $0.collection == .calendar }.map { SharedPersonTag.folded($0.title) })
        let lists = Set(sharedTags.filter { $0.collection == .reminderList }.map { SharedPersonTag.folded($0.title) })
        var out: [Private] = []
        for event in events {
            if onlyMe.isPrivate(event) {
                out.append(Private(event.title, .onlyMe))
            } else if !calendars.contains(SharedPersonTag.folded(event.calendarTitle)) {
                out.append(Private(event.title, .calendar))
            }
        }
        for reminder in reminders {
            if onlyMe.isPrivate(reminder) {
                out.append(Private(reminder.title, .onlyMe))
            } else if !lists.contains(SharedPersonTag.folded(reminder.listTitle)) {
                out.append(Private(reminder.title, .list))
            }
        }
        out += gifts.ideas.map { Private($0.what, .gift) }
        for collection in collections {
            out += collection.items.filter { $0.bought != nil }.map { Private($0.name, .bought) }
        }
        return Array(Set(out)).sorted { ($0.words, $0.reason) < ($1.words, $1.reason) }
    }
}

extension FamilyReplica {
    /// Shares a conversation the user chose to share, after the check. Reaches the others at the next sync.
    public mutating func shareConversation(_ conversation: SharedConversation, now: Date = Date()) throws {
        guard !conversation.turns.isEmpty else { throw FamilyReplicaError.refused("There's nothing left to share.") }
        do {
            _ = try FamilyRecord(item: .conversation(conversation), counter: 1, deviceID: deviceID).encoded()
        } catch FamilyModelError.tooLarge, FamilyModelError.invalid {
            throw FamilyReplicaError.refused(FamilyConversationWords.tooLong)
        }
        try share(.conversation(conversation), now: now)
    }

    /// Takes the family's copy out of iCloud, without its words. Phones that already have it keep theirs.
    public mutating func takeBackConversation(_ id: UUID, now: Date = Date()) throws {
        let name = FamilyItem.conversationName(id)
        guard let entry = entries[name], case .conversation(let conversation)? = entry.record.item else { return }
        if entry.serverTag == nil, entry.record.author == memberID {
            // Never reached iCloud: nothing to take back, so nothing is sent.
            entries[name] = nil
            return
        }
        try guardNewer(name)
        write(.conversation(conversation), deleted: true, now: now)
    }

    /// Conversations other adults shared, as they are now, each with who shared it.
    func conversationsFromOthers() -> [(conversation: SharedConversation, fromName: String)] {
        let names = Dictionary(members.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        return live(\.asConversation)
            .filter { conversation, record in conversation.from != memberID && record.author == conversation.from && !conversation.turns.isEmpty }
            .sorted { $0.0.at < $1.0.at }
            .map { ($0.0, names[$0.0.from] ?? "Someone who has left") }
    }

    /// Every conversation record this phone holds, live or taken back, by id.
    var conversationIDs: Set<UUID> {
        let prefix = FamilyItem.conversationPrefix
        return Set(entries.keys.filter { $0.hasPrefix(prefix) }.compactMap { UUID(uuidString: String($0.dropFirst(prefix.count))) })
    }
}

extension FamilyItem {
    var asConversation: SharedConversation? { if case .conversation(let value) = self { return value }; return nil }

    static let conversationPrefix = "conversation."
    static func conversationName(_ id: UUID) -> String { conversationPrefix + id.uuidString }
}

public enum FamilyConversationWords {
    public static let tooLong = "This conversation is too long to share. Start a new one with fewer questions, or shorter answers."
    /// The dialog before a shared conversation is deleted (Michael's decision 107, 27 Dec 2026).
    public static let deleteTitle = "Delete this shared conversation?"
    public static let deleteMessage = "It comes out of iCloud, so an adult whose phone doesn't have it yet won't get it. A phone that already has it keeps its copy until that adult deletes it."
    public static let footer = "Shared conversations are on each adult's phone until they delete them. Only the questions and answers go: never a change waiting for your tap, or which AI answered."
}
