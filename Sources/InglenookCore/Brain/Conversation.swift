import Foundation

/// One message in a conversation with Inglenook.
public struct ConversationTurn: Codable, Sendable, Equatable {
    public enum Role: String, Codable, Sendable { case user, assistant }

    public var role: Role
    /// For the user, the question as asked, without the context block. For Inglenook, its reply.
    public var text: String
    /// Apple Health's figures may be in it, or were behind it. Such a turn goes to nobody but Apple's
    /// on-device brain, and is never written down: `Conversation` leaves it out when it is encoded.
    public var sawHealth = false
    /// For an everyday answer from an AI off the device: the details Inglenook put back into it in place of labels, such
    /// as a phone number for "[phone number 1]" (`CloudShielded.putBack(in:)`). Empty when there were none. `CloudShield`
    /// then takes out only those and what is the family's, and leaves the AI's own words as they are. Nil where that
    /// isn't known, and for every other turn: it is cleaned as any words are. Never sent or written down.
    public var putBack: [String]? = nil
    /// The person typed or said these words in this conversation, and nobody else wrote them. An amount, or a word about
    /// health, then goes as they wrote it (rule 13). False for a paste, a file, and words from Siri or a Shortcut.
    public var typed = false

    public init(role: Role, text: String, sawHealth: Bool = false, putBack: [String]? = nil, typed: Bool = false) {
        self.role = role
        self.text = text
        self.sawHealth = sawHealth
        self.putBack = putBack
        self.typed = typed
    }

    enum CodingKeys: String, CodingKey { case role, text, typed }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        role = try c.decode(Role.self, forKey: .role)
        text = try c.decode(String.self, forKey: .text)
        typed = (try? c.decodeIfPresent(Bool.self, forKey: .typed)) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(role, forKey: .role)
        try c.encode(text, forKey: .text)
        if typed { try c.encode(typed, forKey: .typed) }
    }

    /// What the brain sees for this turn. Inglenook's earlier replies are shown in the JSON shape the
    /// brain is asked to answer in, so it keeps answering in that shape.
    public var promptText: String {
        guard role == .assistant else { return text }
        let data = try? JSONSerialization.data(withJSONObject: ["reply": text], options: [.sortedKeys])
        return data.flatMap { String(data: $0, encoding: .utf8) } ?? text
    }
}

/// A conversation held in memory while Inglenook is unlocked. As Inglenook locks it goes into the
/// vault inside a `KeptThread`, for as long as the person chose in Settings, and no longer (rule 6;
/// Michael's decision, 24 Dec 2026). With "Until Inglenook locks" it is never written anywhere.
///
/// It belongs to the brain and the access settings it started with. If either changes, the earlier
/// turns are dropped, so a reply worked out under one brain's view never reaches another brain.
public struct Conversation: Codable, Sendable, Equatable {
    /// Earlier turns sent with each question. Apple's on-device model has a small context window.
    public static let maxTurns = 20
    public static let maxOnDeviceTurns = 6

    public private(set) var turns: [ConversationTurn] = []
    public private(set) var brain: BrainKind?
    public private(set) var policy: AccessPolicy?

    public init() {}

    public var isEmpty: Bool { turns.isEmpty }

    /// The earlier turns to send with the next question, or none if the brain or access changed.
    /// - Parameter aboutHealth: the question is about Apple Health's figures, so Apple's on-device brain
    ///   may have the turns that hold them. No other question gets them, so its answer may be kept and
    ///   may propose a change, and no brain off the device ever does.
    public func history(brain: BrainKind, policy: AccessPolicy, aboutHealth: Bool = false) -> [ConversationTurn] {
        guard self.brain == brain, self.policy == policy else { return [] }
        let limit = brain == .onDevice ? Self.maxOnDeviceTurns : Self.maxTurns
        let given = aboutHealth && !brain.leavesDevice ? turns : withoutHealth.turns
        return Array(given.suffix(limit))
    }

    /// The same conversation without the turns that hold Apple Health's figures.
    public var withoutHealth: Conversation {
        var copy = self
        copy.turns = turns.filter { !$0.sawHealth }
        return copy
    }

    enum CodingKeys: String, CodingKey { case turns, brain, policy }

    /// Health's figures are read live and never kept (rule 6), so the turns that hold them are never written.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(withoutHealth.turns, forKey: .turns)
        try c.encodeIfPresent(brain, forKey: .brain)
        try c.encodeIfPresent(policy, forKey: .policy)
    }

    /// Records a question and its reply. Starts afresh if the brain or access changed since the last turn.
    /// - Parameter sawHealth: the answer was worked out from Apple Health's figures. Only a turn on this
    ///   device can be: one said to come from any other brain is not recorded at all.
    /// - Parameter typed: the person typed or said the question themselves.
    public mutating func record(question: String, reply: String, brain: BrainKind, policy: AccessPolicy, sawHealth: Bool = false,
                                typed: Bool = false) {
        guard !(sawHealth && brain.leavesDevice) else { return }
        if self.brain != brain || self.policy != policy {
            turns = []
            self.brain = brain
            self.policy = policy
        }
        turns.append(ConversationTurn(role: .user, text: question, sawHealth: sawHealth, typed: typed))
        turns.append(ConversationTurn(role: .assistant, text: reply, sawHealth: sawHealth))
    }

    public mutating func clear() {
        self = Conversation()
    }

    /// The same turns, each one's words changed by `transform`, still with the brain and access
    /// they belong to. `KeptThread` uses it to keep labels in place of names.
    public func mappingText(_ transform: (String) -> String) -> Conversation {
        var copy = self
        copy.turns = turns.map { ConversationTurn(role: $0.role, text: transform($0.text), sawHealth: $0.sawHealth, typed: $0.typed) }
        return copy
    }

    /// Only the turns at these places, still with the brain and access they belong to (`ThreadSplit`).
    func taking(_ places: [Int]) -> Conversation {
        var copy = self
        copy.turns = places.filter(turns.indices.contains).map { turns[$0] }
        return copy
    }

    /// Several parts of one conversation as one again, in this order. Parts that belong to different brains
    /// or access can't be one: the last of them is what a brain may still be sent.
    static func joining(_ parts: [Conversation]) -> Conversation {
        guard var whole = parts.last(where: { !$0.isEmpty }) else { return Conversation() }
        whole.turns = parts.filter { $0.brain == whole.brain && $0.policy == whole.policy }.flatMap(\.turns)
        return whole
    }

    /// The same turns with these words, one for each turn: what the shield made of them.
    func withTexts(_ texts: [String]) -> Conversation {
        guard texts.count == turns.count else { return Conversation() }
        var copy = self
        copy.turns = zip(turns, texts).map { ConversationTurn(role: $0.role, text: $1, sawHealth: $0.sawHealth, typed: $0.typed) }
        return copy
    }
}
