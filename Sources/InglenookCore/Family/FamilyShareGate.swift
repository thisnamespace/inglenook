import Foundation

// The one place that decides whether something may leave this phone for the family (Michael,
// 26 Dec 2026). `FamilyReplica.share` asks it before anything is sealed, so no screen, brain or
// skill can send around it.
//
// Never shared, whatever is asked: profiles and what is in them (allergies, ages, likes, notes),
// health details, personal memory, gift ideas and "Bought", anything learned from an email, and
// anything marked Only me. The item types have no field for most of these, and the gate refuses
// the rest.

/// What keeps an item on this phone, from everyone or from one adult. Only me (`OnlyMe`, on
/// `feat/only-me`) takes this role once it is merged; until then nothing is marked.
public protocol FamilyPrivateMarks: Sendable {
    /// True when this item must not reach this adult. The family shares one zone, so an item
    /// hidden from any adult in it is never sent at all.
    func hides(_ item: FamilyItem, from adult: UUID) -> Bool
}

public struct NoPrivateMarks: FamilyPrivateMarks {
    public init() {}
    public func hides(_ item: FamilyItem, from adult: UUID) -> Bool { false }
}

/// Which of the shared kinds that need a switch are switched on, on this phone. Kept in the vault.
public struct FamilySharingChoices: Codable, Sendable, Hashable {
    /// Children's collections shared with the family, by collection id. None to start with.
    public var collections: Set<UUID>

    /// One week of meals and one recipe book with the family. Off to start with.
    public var meals: Bool

    /// The children's stickers, themes and paths. Off to start with.
    public var stickers: Bool

    /// Family aims and the days they were done. Off to start with.
    public var aims: Bool

    /// A child's firsts, and questions to ask. Off to start with.
    public var firsts: Bool

    /// Stories. Off to start with.
    public var stories: Bool

    /// The family's chat. Off to start with.
    public var chat: Bool

    public init(collections: Set<UUID> = [], meals: Bool = false, stickers: Bool = false, aims: Bool = false, firsts: Bool = false,
                stories: Bool = false, chat: Bool = false) {
        self.collections = collections
        self.meals = meals
        self.stickers = stickers
        self.aims = aims
        self.firsts = firsts
        self.stories = stories
        self.chat = chat
    }

    enum CodingKeys: String, CodingKey { case collections, meals, stickers, aims, firsts, stories, chat }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        collections = try c.decodeIfPresent(Set<UUID>.self, forKey: .collections) ?? []
        meals = try c.decodeIfPresent(Bool.self, forKey: .meals) ?? false
        stickers = try c.decodeIfPresent(Bool.self, forKey: .stickers) ?? false
        aims = try c.decodeIfPresent(Bool.self, forKey: .aims) ?? false
        firsts = try c.decodeIfPresent(Bool.self, forKey: .firsts) ?? false
        stories = try c.decodeIfPresent(Bool.self, forKey: .stories) ?? false
        chat = try c.decodeIfPresent(Bool.self, forKey: .chat) ?? false
    }

    public static let none = FamilySharingChoices()
}

public enum FamilyShareGate {
    /// Whether this item may be shared by this member now.
    /// - Parameters:
    ///   - me: the member sharing it.
    ///   - members: the family as this phone knows it.
    ///   - learnedFrom: for a fact, where Inglenook learned it, if it did.
    public static func check(_ item: FamilyItem, me: UUID, members: [FamilyMember],
                             choices: FamilySharingChoices = .none, marks: any FamilyPrivateMarks = NoPrivateMarks(),
                             learnedFrom: LearningSource? = nil) -> FamilyRuleDecision {
        let base = FamilyRules.mayShare(FamilyRules.content(of: item.kind), by: .user)
        guard base == .allowed else { return base }
        if learnedFrom == .email { return FamilyRules.mayShare(.fromEmail, by: .user) }
        for adult in members where adult.role == .adult && adult.id != me {
            if marks.hides(item, from: adult.id) { return FamilyRules.mayShare(.onlyMe, by: .user) }
        }
        let byID = Dictionary(members.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        func isChild(_ id: UUID) -> Bool { byID[id]?.role == .child }
        switch item {
        case .member(let member):
            if member.role == .child, !member.devices.isEmpty { return .refused(FamilyRules.childrenHaveNoDevice) }
        case .request(let request):
            guard request.from == me else { return .refused("A request is sent by the person asking.") }
            let ask = FamilyRules.mayAsk(byID[request.to], from: me)
            guard ask == .allowed else { return ask }
            if let person = request.forMember, byID[person] == nil { return .refused("They're not in the family.") }
        case .answer(let answer):
            guard answer.by == me else { return .refused("Only the person it was sent to can answer it.") }
        case .star(let star):
            guard isChild(star.childID) else { return .refused("Stars are shared for children only.") }
        case .collection(let collection):
            guard isChild(collection.childID) else { return .refused("Only a child's collection can be shared.") }
            guard choices.collections.contains(collection.id) else {
                return .refused("Sharing is off for this collection. Switch it on in Collections first.")
            }
        case .chore(let chore):
            guard byID[chore.memberID] != nil else { return .refused("They're not in the family.") }
        case .personTag(let tag):
            guard byID[tag.memberID] != nil else { return .refused("They're not in the family.") }
        case .eventOwner(let owner):
            guard byID[owner.memberID] != nil else { return .refused("They're not in the family.") }
        case .recipe(let recipe):
            guard choices.meals else { return .refused(mealsOff) }
            return aboutSomeonesHealth([recipe.title] + recipe.tags + recipe.ingredients.compactMap(\.note), members: members)
        case .meal(let meal):
            guard choices.meals else { return .refused(mealsOff) }
            return aboutSomeonesHealth(meal.dishes.flatMap { [$0.title] + $0.swaps.map(\.title) }, members: members)
        case .eatsElsewhere(let entry):
            guard choices.meals else { return .refused(mealsOff) }
            guard byID[entry.memberID] != nil else { return .refused("They're not in the family.") }
            return aboutSomeonesHealth([entry.place], members: members)
        case .voicePick(let pick):
            guard pick.from == me else { return .refused("A voice is shared by the person who chose it.") }
            // Only a recipe travels: never a voice made from someone's recording.
            if pick.isRecorded { return FamilyRules.mayShare(.recordedVoice, by: .user) }
        case .conversation(let conversation):
            guard conversation.from == me else { return .refused("A conversation is shared by the person who had it.") }
            guard !conversation.turns.isEmpty else { return .refused("There's nothing left to share.") }
            // The check left these out, and the gate makes sure.
            if conversation.turns.contains(where: { SearchShield.hasPersonalHealth($0.question + "\n" + $0.reply) }) {
                return FamilyRules.mayShare(.health, by: .user)
            }
        case .familySetting(let setting):
            guard byID[me]?.role == .adult else { return .refused(FamilySettingWords.adultsOnly) }
            guard setting.everyChild.allSatisfy(isChild) else { return .refused("Stars are shared for children only.") }
            if setting.holdsASignIn { return FamilyRules.mayShare(.signIn, by: .user) }
            return aboutSomeonesHealth(setting.value.texts, members: members)
        case .stickers(let shared):
            guard choices.stickers else { return .refused("Sharing is off for stickers. Switch it on in Family first.") }
            switch shared {
            case .placed(let placed):
                guard isChild(placed.childID) else { return .refused("Stickers are shared for children only.") }
            case .child(let child):
                guard isChild(child.childID) else { return .refused("Stickers are shared for children only.") }
                return aboutSomeonesHealth([child.reward?.name].compactMap { $0 }, members: members)
            case .drawn(let sticker):
                return aboutSomeonesHealth([sticker.words], members: members)
            }
        case .aims(let shared):
            guard choices.aims else { return .refused("Sharing is off for family aims. Switch it on in Family first.") }
            switch shared {
            case .aim(let aim):
                guard aim.memberIDs.allSatisfy({ byID[$0] != nil }) else { return .refused("They're not in the family.") }
                // An aim is something to do together, never a health kind, and is refused here if its words are
                // one: weight and eating less as well as a condition or a figure.
                if AimSafety.refusal(of: aim.title) != nil { return FamilyRules.mayShare(.health, by: .user) }
                return aboutSomeonesHealth([aim.title], members: members)
            case .done:
                // The aim and the day, with no words in it.
                break
            }
        case .firsts(let shared):
            guard choices.firsts else { return .refused("Sharing is off for firsts. Switch it on in Family first.") }
            switch shared {
            case .first(let first):
                guard isChild(first.childID) else { return .refused("Firsts are shared for children only.") }
                return aboutSomeonesHealth([first.line, first.words], members: members)
            case .question(let question):
                if let child = question.childID, !isChild(child) { return .refused("Questions are shared about children only.") }
                // What someone asks a doctor is a health detail, whatever the words.
                if question.to == .doctor { return FamilyRules.mayShare(.health, by: .user) }
                return aboutSomeonesHealth([question.text, question.answer], members: members)
            }
        case .stories(let shared):
            guard choices.stories else { return .refused("Sharing is off for stories. Switch it on in Family first.") }
            // A child's, the family's, or the sharer's own. Never one of them about another adult.
            guard shared.whose.isFamily || (!shared.whose.memberIDs.isEmpty && shared.whose.memberIDs.allSatisfy { $0 == me || isChild($0) }) else {
                return .refused("A story about another grown-up is theirs to share.")
            }
            return aboutSomeonesHealth(shared.texts, members: members)
        case .aiKey(let shared):
            return check(shared, me: me, members: members)
        case .chat(let shared):
            guard choices.chat else { return .refused(FamilyChatWords.off) }
            guard byID[me]?.role == .adult else { return .refused(FamilyChatWords.adultsOnly) }
            // Each adult's words are their own. The chat itself has no writer: either may change how long it is kept.
            if let by = shared.by, by != me { return .refused(FamilyChatWords.notYours) }
            if case .room(let room) = shared, !room.people.contains(me) { return .refused(FamilyChatWords.gone) }
            if shared.texts.contains(where: { SecurityCodes.screen($0).leftOut > 0 }) { return .refused(FamilyChatWords.securityCode) }
            return aboutSomeonesHealth(shared.texts, members: members)
        case .fact(let fact):
            // Plain code catches the common words; `factNote` says the rest is for the user to keep back.
            if fact.text.range(of: "allerg", options: [.caseInsensitive, .diacriticInsensitive]) != nil {
                return FamilyRules.mayShare(.allergies, by: .user)
            }
            if SearchShield.hasPersonalHealth(fact.text) { return FamilyRules.mayShare(.health, by: .user) }
        }
        return .allowed
    }

    static let mealsOff = "Sharing is off for meals. Switch it on in Family first."

    /// "Dairy-free pancakes" is a recipe and is shared. "Percy's allergy pancakes" is about a person, so it isn't.
    static func aboutSomeonesHealth(_ texts: [String], members: [FamilyMember]) -> FamilyRuleDecision {
        for text in texts {
            if text.range(of: "allerg", options: [.caseInsensitive, .diacriticInsensitive]) != nil,
               members.contains(where: { text.range(of: $0.name, options: [.caseInsensitive, .diacriticInsensitive]) != nil }) {
                return FamilyRules.mayShare(.allergies, by: .user)
            }
            if SearchShield.hasPersonalHealth(text) { return FamilyRules.mayShare(.health, by: .user) }
        }
        return .allowed
    }

    /// Said beside sharing a fact. Apple limits health information in iCloud.
    public static let factNote = "Your family sees this on their phones. Keep health details and allergies out: Apple limits health information in iCloud, so Inglenook never shares it. Allergies are added on each adult's phone."
}
