import Foundation

// Keeping the conversation in Ask across a lock (Michael's decision, 24 Dec 2026).
//
// Until then a lock dropped the conversation and every change waiting for a tap, so asking for
// something and glancing away lost it. Now the person chooses in Settings how long they last. As
// Inglenook locks, the thread is written into the vault, sealed with the vault's key like everything
// else in it. After Face ID it is put back, and it stays in the vault until its time is up, a new
// conversation is started, or it is cleared in Settings, Privacy, What Inglenook knows.
//
// A reply can quote a calendar or a reminder, so for that long the vault holds words that came from a
// source. That is the one thing rule 6 now allows here, and only for the time chosen. The fuller
// facts shown under an answer (notes, places, attendees) are not kept: they are read again, or left
// out. Nothing here is ever outside the vault (rule 10).

/// How long a conversation in Ask, and the changes waiting for a tap, are kept across a lock.
public enum ConversationKeep: String, Codable, Sendable, CaseIterable, Identifiable {
    /// How it worked before: nothing is written, and a lock clears it.
    case untilLock
    case oneHour
    case oneDay
    case oneWeek
    case thirtyDays
    /// Until the person deletes them (Michael's decision, 26 Dec 2026).
    case forever

    /// Where a new install, and a vault saved before there was a choice, starts.
    public static let standard: ConversationKeep = .oneDay

    public var id: String { rawValue }

    /// Nil for "Until Inglenook locks", which keeps nothing, and for "For ever", which has no end.
    public var seconds: TimeInterval? {
        switch self {
        case .untilLock, .forever: nil
        case .oneHour: 60 * 60
        case .oneDay: 24 * 60 * 60
        case .oneWeek: 7 * 24 * 60 * 60
        case .thirtyDays: 30 * 24 * 60 * 60
        }
    }

    public var label: String {
        switch self {
        case .untilLock: "Until Inglenook locks"
        case .oneHour: "1 hour"
        case .oneDay: "1 day"
        case .oneWeek: "1 week"
        case .thirtyDays: "30 days"
        case .forever: "For ever"
        }
    }

    /// What Settings says under the choice.
    public var footer: String {
        switch self {
        case .untilLock:
            "Cleared every time Inglenook locks, with any change waiting for your tap."
        case .oneHour, .oneDay, .oneWeek, .thirtyDays:
            "Kept on this device for \(label) after its last message, then deleted."
        case .forever:
            "Kept on this device until you delete them, up to \(ConversationShelf.most)."
        }
    }

    /// The rest of it, behind How this works in Settings, Privacy.
    public static let howItWorks = [
        "A conversation, and any change waiting for your tap, is still there after a lock for the time you chose.",
        "Starting a new one puts it under Past conversations for the rest of that time. To keep one longer, touch and hold it there and pin it.",
        "They are kept in the vault on this device, where replies can quote your calendar and reminders.",
        "With Until Inglenook locks, nothing of them is saved, and there are no past conversations."
    ]

    /// True once a thread last touched at `touchedAt` has had its time. A date well in the future,
    /// which only a wrong clock gives, counts as expired. "Until Inglenook locks" and "For ever" have
    /// no time to run out: with the first, what is in memory stays until the lock.
    public func expired(touchedAt: Date, now: Date) -> Bool {
        guard let seconds else { return false }
        let age = now.timeIntervalSince(touchedAt)
        return age >= seconds || age < -60 * 60
    }
}

/// One answered turn of the thread in Ask, as it is kept. The question, the reply and what the
/// reply did. The events and reminders listed under an answer are not kept.
public struct KeptExchange: Codable, Sendable, Equatable {
    public var question: String
    public var feature: BrainFeature
    /// Siri, a Shortcut or a screen of Inglenook's wrote the words.
    public var handedOver: Bool
    /// The brain the turn was sent to.
    public var brain: BrainSettings?
    /// An answer pasted back from the Claude app, rather than a question.
    public var pasted: Bool
    public var reply: String
    /// What the reply did, as it was said then. A change made without asking is listed here too:
    /// its Undo lasted five minutes and is not kept.
    public var done: [String]
    public var refused: [String]
    /// For a refusal a grant made, by its place in `refused`: the source whose screen in Settings
    /// changes it. Nil in a thread kept before this was added.
    public var refusedSources: [Int: ConnectorID]?
    public var sentTo: String?
    /// The changes this answer proposed, by `KeptPending.id`, so they show under it again.
    public var proposed: [UUID]
    /// The brain was shown something another person wrote, such as an invitation.
    public var sawOthers: Bool
    /// When it was asked. Nil for a turn kept before 30 Dec 2026, when a thread had one time for all of it.
    public var at: Date?
    /// The answer holds Apple Health's figures, which are never kept: `KeptThread` drops the turn. So it
    /// is never true of a turn in the vault, and isn't written.
    public var sawHealth = false
    /// What the answer cost on the user's own key, for its badge and the conversation's limit (`CostSum`).
    /// Nil for an answer that cost nothing, and for one kept before this was added.
    public var cost: String?
    /// True when plain code answered it, so its badge names no brain. Nil for any other answer, and for one kept before
    /// this was added.
    public var plainly: Bool?
    /// True for an answer from the everyday lane (`EverydayQuestion`), so a follow-up stays in it. Its pages
    /// are in `sources`. Nil for any other answer, and for one kept before this was added.
    public var everyday: Bool?
    /// "A picture", where one went with the question. Nothing else of it is ever kept.
    public var attached: String?
    /// The pages an everyday answer drew on, kept for as long as the conversation is.
    public var sources: [AnswerSource]?

    enum CodingKeys: String, CodingKey {
        case question, feature, handedOver, brain, pasted, reply, done, refused, refusedSources, sentTo, proposed, sawOthers, at, cost, plainly, everyday, attached, sources
    }

    /// The same, as a sum.
    public var spent: CostSum {
        get { cost.flatMap(CostSum.init(kept:)) ?? CostSum() }
        set { cost = newValue.uses == 0 ? nil : newValue.kept }
    }

    public init(question: String, feature: BrainFeature = .ask, handedOver: Bool = false, brain: BrainSettings? = nil,
                pasted: Bool = false, reply: String, done: [String] = [], refused: [String] = [], sentTo: String? = nil,
                proposed: [UUID] = [], sawOthers: Bool = false, refusedSources: [Int: ConnectorID]? = nil, sawHealth: Bool = false, at: Date? = nil) {
        self.question = ShownAsk.short(question)
        self.feature = feature
        self.handedOver = handedOver
        self.brain = brain
        self.pasted = pasted
        self.reply = reply
        self.done = done
        self.refused = refused
        self.refusedSources = refusedSources
        self.sentTo = sentTo
        self.proposed = proposed
        self.sawOthers = sawOthers
        self.sawHealth = sawHealth
        self.at = at
    }

    /// A turn kept when the thread showed the whole of an instruction Inglenook wrote opens with the short
    /// form of it (`ShownAsk`).
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        question = ShownAsk.short(try c.decode(String.self, forKey: .question))
        feature = try c.decode(BrainFeature.self, forKey: .feature)
        handedOver = try c.decode(Bool.self, forKey: .handedOver)
        brain = try c.decodeIfPresent(BrainSettings.self, forKey: .brain)
        pasted = try c.decode(Bool.self, forKey: .pasted)
        // One kept before an answer's tags were taken out opens without them.
        reply = RawTags.removed(from: try c.decode(String.self, forKey: .reply))
        done = try c.decode([String].self, forKey: .done)
        refused = try c.decode([String].self, forKey: .refused).map(RawTags.removed)
        refusedSources = try c.decodeIfPresent([Int: ConnectorID].self, forKey: .refusedSources)
        sentTo = try c.decodeIfPresent(String.self, forKey: .sentTo)
        proposed = try c.decode([UUID].self, forKey: .proposed)
        sawOthers = try c.decode(Bool.self, forKey: .sawOthers)
        at = try? c.decodeIfPresent(Date.self, forKey: .at)
        cost = try? c.decodeIfPresent(String.self, forKey: .cost)
        plainly = try? c.decodeIfPresent(Bool.self, forKey: .plainly)
        everyday = try? c.decodeIfPresent(Bool.self, forKey: .everyday)
        attached = try? c.decodeIfPresent(String.self, forKey: .attached)
        sources = try? c.decodeIfPresent([AnswerSource].self, forKey: .sources)
    }
}

/// A change waiting for the person's tap, as it is kept. It is checked against the grant again when
/// it is put back, and again on Confirm, for the same proposer (rule 4).
public struct KeptPending: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var action: ProposedAction
    public var summary: String
    /// Where it came from when not the person's own question: a skill's name, or an AI app on the Mac.
    public var from: String?
    public var proposer: Proposer
    /// The brain or app behind it.
    public var by: String?
    /// `ProposedAction.fromOthers`, which the action doesn't encode itself so that no brain's reply
    /// can set or clear it. Kept here, by Inglenook, so the mark survives the lock.
    public var fromOthers: Bool

    public init(id: UUID, action: ProposedAction, summary: String, from: String? = nil,
                proposer: Proposer, by: String? = nil) {
        self.id = id
        self.action = action
        self.summary = summary
        self.from = from
        self.proposer = proposer
        self.by = by
        self.fromOthers = action.fromOthers
    }

    enum CodingKeys: String, CodingKey { case id, action, summary, from, proposer, by, fromOthers }

    /// A mark that can't be read is taken as set: the stricter reading.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        action = try c.decode(ProposedAction.self, forKey: .action)
        summary = try c.decode(String.self, forKey: .summary)
        from = try c.decodeIfPresent(String.self, forKey: .from)
        proposer = try c.decode(Proposer.self, forKey: .proposer)
        by = try c.decodeIfPresent(String.self, forKey: .by)
        fromOthers = (try? c.decodeIfPresent(Bool.self, forKey: .fromOthers)) ?? true
    }

    /// The action as it was proposed, with its mark put back. Decoding gives an action a new id of
    /// its own, which nothing refers to: the change is known by `id` above.
    public var restoredAction: ProposedAction {
        var copy = action
        copy.fromOthers = fromOthers
        return copy
    }

    /// False once the grant no longer allows it, such as when its source has been switched off.
    public func stillAllowed(by policy: AccessPolicy) -> Bool {
        if case .denied = ActionValidator.decide(restoredAction, policy: policy, from: proposer) { return false }
        return true
    }
}

/// The thread in Ask and the changes waiting for a tap, kept in the vault while Inglenook is locked
/// and until their time is up.
public struct KeptThread: Codable, Sendable, Equatable {
    /// When the last turn was answered. With no turns, when the waiting changes were first kept.
    public var touchedAt: Date
    /// The turns as the brain is sent them, with the brain and the access they belong to. Put back
    /// as it was, so `Conversation.history` still gives nothing to another brain or after a change
    /// of access.
    public var conversation: Conversation
    public var exchanges: [KeptExchange]
    /// True once a turn was answered from something another person wrote. Kept with the thread, so
    /// what it proposes after a lock still waits for a tap (rule 4).
    public var sawOthers: Bool
    public var pending: [KeptPending]
    /// Set once the thread is kept with labels such as "Child B" in place of names
    /// (`labelled(with:)`): each label with the name to put back on this device. Nil for a thread
    /// kept with the names as they were.
    public var names: [String: String]?
    /// The labels the last hand-over to the Claude app carried, such as "[phone number 1]", each with
    /// the words it stands for, so an answer pasted after a lock has them put back.
    public var handedOver: [String: String]?

    /// The turns with Apple Health's figures in them are left out here, so neither the vault, a past
    /// conversation nor one shared with the family can hold a figure (rule 6).
    public init(touchedAt: Date, conversation: Conversation = Conversation(), exchanges: [KeptExchange] = [],
                sawOthers: Bool = false, pending: [KeptPending] = [], names: [String: String]? = nil) {
        self.touchedAt = touchedAt
        self.conversation = conversation.withoutHealth
        self.exchanges = exchanges.filter { !$0.sawHealth }
        self.sawOthers = sawOthers
        self.pending = pending
        self.names = names
    }

    enum CodingKeys: String, CodingKey { case touchedAt, conversation, exchanges, sawOthers, pending, names, handedOver }

    /// Each part on its own, and each turn and change on its own: one this build can't read, such as
    /// a change from a proposer a later version added, is dropped and the rest kept. A thread whose
    /// turns can't be read comes back without them, never with turns marked as the person's own that
    /// were not: `sawOthers` that can't be read is taken as true.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        touchedAt = try c.decode(Date.self, forKey: .touchedAt)
        conversation = (try? c.decodeIfPresent(Conversation.self, forKey: .conversation)) ?? Conversation()
        exchanges = ((try? c.decodeIfPresent([Lenient<KeptExchange>].self, forKey: .exchanges)) ?? []).compactMap(\.value)
        sawOthers = (try? c.decodeIfPresent(Bool.self, forKey: .sawOthers)) ?? true
        pending = ((try? c.decodeIfPresent([Lenient<KeptPending>].self, forKey: .pending)) ?? []).compactMap(\.value)
        names = try? c.decodeIfPresent([String: String].self, forKey: .names)
        handedOver = try? c.decodeIfPresent([String: String].self, forKey: .handedOver)
    }

    // MARK: Labels in place of names

    /// The thread as it is kept: every family name in the turns, the answers and the changes
    /// waiting, as its label, so the conversation that may be sent again holds labels only. The
    /// labels and their names go with it, to be put back by `named()`.
    public func labelled(with mask: NameMask) -> KeptThread {
        guard names == nil, !mask.isEmpty else { return self }
        var copy = self
        copy.swapText(mask.masking, action: mask.masking)
        copy.names = mask.labels
        return copy
    }

    /// The thread as it is shown: each label as the name it stood for when it was kept.
    public func named() -> KeptThread {
        guard let names else { return self }
        let mask = NameMask(labels: names)
        var copy = self
        copy.swapText(mask.unmasking, action: mask.unmasking)
        copy.names = nil
        return copy
    }

    private mutating func swapText(_ text: (String) -> String, action: (ProposedAction) -> ProposedAction) {
        conversation = conversation.mappingText(text)
        exchanges = exchanges.map { turn in
            var turn = turn
            turn.question = text(turn.question)
            turn.reply = text(turn.reply)
            turn.done = turn.done.map(text)
            turn.refused = turn.refused.map(text)
            turn.sources = turn.sources?.map { source in
                var source = source
                source.title = text(source.title)
                return source
            }
            return turn
        }
        pending = pending.map { waiting in
            var waiting = waiting
            waiting.summary = text(waiting.summary)
            waiting.action = action(waiting.action)
            return waiting
        }
    }

    public var isEmpty: Bool { conversation.isEmpty && exchanges.isEmpty && pending.isEmpty }

    /// True when this should no longer be in the vault: its time is up, or nothing is to be kept.
    public func isExpired(keep: ConversationKeep, now: Date) -> Bool {
        keep == .untilLock || keep.expired(touchedAt: touchedAt, now: now)
    }

    /// The changes to put back: those the grant still allows.
    public func pendingStillAllowed(by policy: AccessPolicy) -> [KeptPending] {
        pending.filter { $0.stillAllowed(by: policy) }
    }

    /// What Settings, Privacy, What Inglenook knows says about it, a line for each part.
    public var listings: [String] {
        var lines: [String] = []
        if let first = exchanges.first {
            let count = exchanges.count
            lines.append("A conversation, \(count) \(count == 1 ? "question" : "questions"), starting \(KeptText.quoted(first.question))")
        }
        if !pending.isEmpty {
            lines.append("\(pending.count) \(pending.count == 1 ? "change" : "changes") waiting for your tap")
        }
        return lines
    }
}
