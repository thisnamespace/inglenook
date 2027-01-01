import Foundation

// Every other form keeps what was typed across a lock too (Michael's decision, 30 Dec 2026). The event,
// reminder, recipe, book and meal forms have parts of their own in `KeptForms.swift`. This is one part for all
// the rest: each form says what is in its boxes, and gets the same back.

/// A form part-way through being filled in, as its boxes stood.
public struct KeptTyped: Codable, Sendable, Hashable {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        case aim, dayOut, visit, first, question, story, storyMoment, gift, size, storedClothes, replace, bins, reward, favourite, dishList,
             pantry, eatsElsewhere, chatOption, nextWeek, dinnerShopping, bill, budgets, checkIn, fact, way, collection,
             storyFriend, homeStory, setupGuide

        /// What Settings, Privacy, What Inglenook knows calls it.
        public var words: String {
            switch self {
            case .aim: "A family aim"
            case .dayOut: "A day out"
            case .visit: "Someone coming"
            case .first: "A first"
            case .question: "A question to ask"
            case .story: "A story"
            case .storyMoment: "A moment in a story"
            case .gift: "A gift idea"
            case .size: "A size"
            case .storedClothes: "Clothes put away"
            case .replace: "Something that needs replacing"
            case .bins: "The bins"
            case .reward: "A reward"
            case .favourite: "A favourite dinner"
            case .dishList: "A list of dinners"
            case .pantry: "Food that is in"
            case .eatsElsewhere: "Eats elsewhere"
            case .chatOption: "An option for the family chat"
            case .nextWeek: "What would make next week easier"
            case .dinnerShopping: "What a dinner needs"
            case .bill: "A bill or renewal"
            case .budgets: "Budgets"
            case .checkIn: "A check-in"
            case .fact: "A change to a fact"
            case .way: "How you get there"
            case .collection: "A new collection"
            case .storyFriend: "A story friend"
            case .homeStory: "A story you're making"
            case .setupGuide: "Setting something up"
            }
        }

        /// It can hold an amount, so with the money lock on it is kept behind that lock or without one.
        public var isMoney: Bool { self == .bill || self == .budgets }

        /// Whether it is kept without its amounts. With the money lock on they are only ever behind it: none is written
        /// while money is closed, and none into the vault even while money is open, as when they couldn't be sealed.
        public func losesAmounts(lockIsOn: Bool, isOpen: Bool, intoVault: Bool) -> Bool {
            isMoney && lockIsOn && (!isOpen || intoVault)
        }
    }

    public var kind: Kind
    /// The thing being changed, by its identifier. Nil for a new one.
    public var id: String?
    /// What it is part of, where that isn't in the boxes: the child a size is for, or the story a moment is in.
    public var within: String?
    /// Its name or first words, for the line that says it is kept.
    public var title: String
    /// The boxes, as the form's own view wrote them. Only that form reads them.
    public var fields: Data

    /// Nil when it can't be written, or when something in it reads as a security code, or as words about a hard time
    /// or about eating: those are never kept, here as in the conversation.
    public init?(_ kind: Kind, id: String? = nil, within: String? = nil, title: String = "", fields: some Encodable) {
        guard let data = try? JSONEncoder().encode(fields), !Self.isNeverKept(data) else { return nil }
        self.kind = kind
        self.id = id
        self.within = within
        self.title = title
        self.fields = data
    }

    /// The boxes again. Nil when a later version of the form can't read them.
    public func read<Fields: Decodable>(_ type: Fields.Type = Fields.self) -> Fields? {
        try? JSONDecoder().decode(type, from: fields)
    }

    public var listing: String { KeptText.line(kind.words, title: title) }

    private static func isNeverKept(_ data: Data) -> Bool {
        guard let json = try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed) else { return false }
        func holds(_ value: Any) -> Bool {
            if let text = value as? String {
                return SecurityCodes.isSecurityMessage(text) || DistressCheck.spots(text) || EatingSupport.spots(text)
            }
            if let list = value as? [Any] { return list.contains { holds($0) } }
            if let parts = value as? [String: Any] { return parts.values.contains { holds($0) } }
            return false
        }
        return holds(json)
    }
}
