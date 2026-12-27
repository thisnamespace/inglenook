import Foundation

/// What AI has added, for the family to look over, and what it learns from what they decide (Michael,
/// 27 Dec 2026: mark what AI made, review it in one place, and learn from the decisions).
///
/// Like the list of what was done without asking, it never holds what a thing is about: an event, a
/// reminder or a recipe is named by its identifier and read live to be shown (rule 6). What it learns is
/// a count of decisions for each kind of thing, never a name, a title or a word of the family's.
public struct AIMade: Codable, Sendable, Hashable, Identifiable {
    /// Where the thing is.
    public enum Ref: Codable, Sendable, Hashable {
        case event(String)
        /// Every day of a repeating event.
        case series(String)
        case reminder(String)
        case memory(UUID)
        case tag(profile: UUID, field: FamilyProfile.Field, tag: UUID)
        /// Someone new, or the tags added to someone already there.
        case person(UUID, new: Bool, tags: [UUID])
        case dish(UUID)
        case recipe(UUID)
        case groceries([UUID])
        /// A new collection, or the things added to one already there.
        case collection(UUID, new: Bool, items: [UUID])
    }

    public enum Reason: String, Codable, Sendable, CaseIterable, Identifiable {
        case notWanted, wrong, alreadyHad
        public var id: String { rawValue }
        public var label: String {
            switch self {
            case .notWanted: "We didn't want it"
            case .wrong: "It was wrong"
            case .alreadyHad: "We already had it"
            }
        }
    }

    public enum Decision: Codable, Sendable, Hashable {
        case kept
        /// The person put it right by hand.
        case corrected
        case removed(Reason)
    }

    public var id: UUID
    public var date: Date
    /// The action, such as "calendar.create".
    public var tool: String
    /// Which brain, by name.
    public var by: String
    public var ref: Ref
    /// The kind of thing within the action, from a short fixed list: "dinner", "likes", "weekly".
    public var trait: String?
    /// Nil while it waits to be looked at.
    public internal(set) var decision: Decision?
    public internal(set) var decidedAt: Date?

    public init(id: UUID = UUID(), date: Date = Date(), tool: String, by: String, ref: Ref, trait: String? = nil) {
        self.id = id
        self.date = date
        self.tool = tool
        self.by = by
        self.ref = ref
        self.trait = trait.flatMap { Self.traits.contains($0) ? $0 : nil }
    }

    /// The only words kept about a thing. Never anything typed or written by a brain.
    static let traits: Set<String> = Set(MealSlot.allCases.map(\.rawValue) + FamilyProfile.Field.allCases.map(\.rawValue)
        + ["daily", "weekly", "fortnightly", "monthly", "quarterly", "yearly", "never"])

    /// The trait of an action from its arguments, where it is one of those.
    public static func trait(of action: ProposedAction) -> String? {
        let words = [action.arguments["slot"], action.arguments["field"], action.arguments[EventRepeat.argument]]
        return words.compactMap { $0?.trimmingCharacters(in: .whitespaces).lowercased() }.first(where: traits.contains)
    }
}

/// Something learned from the decisions, put to a brain as one line of its instructions.
public struct AILesson: Sendable, Hashable, Identifiable {
    /// What the decisions were about: the action and its trait.
    public let id: String
    /// As the brain is told it. No name, title or count of anything of the family's.
    public let words: String
    /// "You removed 4 of the last 5."
    public let why: String
}

public struct MadeByAIBook: Codable, Sendable, Hashable {
    public static let most = 500
    /// How many decisions of each kind are weighed, newest last.
    static let weighed = 10
    /// The fewest that make a lesson.
    static let fewest = 3
    /// How long a removed thing stays on the list.
    static let removedDays = 30

    public private(set) var items: [AIMade] = []
    /// The latest decisions for each kind: "k", "c", or "r" with its reason.
    private var decisions: [String: [String]] = [:]
    /// The lessons the family agreed to while learning from reviews is on Ask me, and those they turned down.
    public private(set) var agreed: Set<String> = []
    public private(set) var refused: Set<String> = []

    public init() {}

    enum CodingKeys: String, CodingKey { case items, decisions, agreed, refused }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        items = ((try? c.decodeIfPresent([Lenient<AIMade>].self, forKey: .items)) ?? []).compactMap(\.value)
        decisions = (try? c.decodeIfPresent([String: [String]].self, forKey: .decisions)) ?? [:]
        agreed = (try? c.decodeIfPresent(Set<String>.self, forKey: .agreed)) ?? []
        refused = (try? c.decodeIfPresent(Set<String>.self, forKey: .refused)) ?? []
    }

    public var waiting: [AIMade] { items.filter { $0.decision == nil } }
    public var looked: [AIMade] { items.filter { $0.decision != nil } }

    /// Newest first. When it is full the oldest already looked at goes, then the oldest.
    public mutating func add(_ item: AIMade) {
        items.insert(item, at: 0)
        while items.count > Self.most {
            items.remove(at: items.lastIndex { $0.decision != nil } ?? items.count - 1)
        }
    }

    /// - Parameter learns: false with learning from reviews off: the decision is kept on the thing, and nothing is counted.
    public mutating func decide(_ id: AIMade.ID, _ decision: AIMade.Decision, learns: Bool, at date: Date = Date()) {
        guard let index = items.firstIndex(where: { $0.id == id }), items[index].decision != decision else { return }
        let first = items[index].decision == nil
        items[index].decision = decision
        items[index].decidedAt = date
        guard learns else { return }
        let key = Self.key(items[index])
        var list = decisions[key] ?? []
        // A second thought about the same thing counts once, as the later one.
        if !first, !list.isEmpty { list.removeLast() }
        list.append(Self.code(decision))
        decisions[key] = Array(list.suffix(Self.weighed))
        // A lesson the decisions no longer bear out is asked about afresh if it comes back.
        let holds = lessonsFound.contains { $0.id == key }
        if !holds { agreed.remove(key); refused.remove(key) }
    }

    /// Things that have gone from where they were, deleted elsewhere: nothing is learned from that, since
    /// Inglenook doesn't know why.
    public mutating func forget(_ ids: Set<AIMade.ID>) { items.removeAll { ids.contains($0.id) } }

    public mutating func dropOld(now: Date = Date()) {
        let cutoff = now.addingTimeInterval(-Double(Self.removedDays) * 86_400)
        items.removeAll { item in
            if case .removed = item.decision { return (item.decidedAt ?? item.date) < cutoff }
            return false
        }
    }

    // MARK: Is this one made by AI?

    /// An event by its id, on any day of it; or a reminder.
    public func made(calendarItem id: String) -> AIMade? {
        let base = EventOccurrenceRef(token: id).identifier
        return live.first { item in
            switch item.ref {
            case .event(let made), .series(let made): EventOccurrenceRef(token: made).identifier == base
            case .reminder(let made): made == id
            default: false
            }
        }
    }

    /// A tag, fact, dish, recipe, shopping item, collection or a thing in one, or someone new.
    public func made(_ id: UUID) -> AIMade? {
        live.first { item in
            switch item.ref {
            case .memory(let made), .dish(let made), .recipe(let made), .tag(_, _, let made): made == id
            case .groceries(let made): made.contains(id)
            case .person(let person, let new, let tags): (new && person == id) || tags.contains(id)
            case .collection(let made, let new, let things): (new && made == id) || things.contains(id)
            case .event, .series, .reminder: false
            }
        }
    }

    private var live: [AIMade] {
        items.filter { if case .removed = $0.decision { false } else { true } }
    }

    // MARK: Lessons

    static func key(_ item: AIMade) -> String { item.tool + (item.trait.map { "/" + $0 } ?? "") }

    private static func code(_ decision: AIMade.Decision) -> String {
        switch decision {
        case .kept: "k"
        case .corrected: "c"
        case .removed(let reason): "r-" + reason.rawValue
        }
    }

    /// Every lesson the decisions bear out, whether or not it is in use.
    public var lessonsFound: [AILesson] {
        decisions.keys.sorted().compactMap { key in
            let list = decisions[key] ?? []
            let parts = key.split(separator: "/", maxSplits: 1).map(String.init)
            guard list.count >= Self.fewest, let tool = ToolDescriptor.descriptor(parts[0]) else { return nil }
            let removed = list.filter { $0.hasPrefix("r-") }.count, corrected = list.filter { $0 == "c" }.count
            // More than half went or had to be put right.
            guard (removed + corrected) * 2 > list.count else { return nil }
            func count(_ reason: AIMade.Reason) -> Int { list.filter { $0 == "r-" + reason.rawValue }.count }
            let wrong = count(.wrong) + corrected, had = count(.alreadyHad), unwanted = count(.notWanted)
            let what = Self.noun(tool, trait: parts.count > 1 ? parts[1] : nil)
            let words = if wrong >= max(had, unwanted) {
                "The family often has to correct \(what) you add. Check the day, time, name and spelling against what they said, and ask when unsure."
            } else if had >= unwanted {
                "The family often already has \(what) you add. Look for one in the context first, and say if you can't see."
            } else {
                "The family usually removes \(what) you add. Propose one only when they ask for it."
            }
            let did = [removed > 0 ? "removed \(removed)" : nil, corrected > 0 ? "corrected \(corrected)" : nil].compactMap { $0 }.joined(separator: " and ")
            return AILesson(id: key, words: words, why: "You \(did) of the last \(list.count).")
        }
    }

    /// The lessons a brain is told, by how the family lets reviews teach.
    public func lessons(_ mode: LearningMode) -> [AILesson] {
        switch mode {
        case .off: []
        case .askMe: lessonsFound.filter { agreed.contains($0.id) }
        case .learnAndShow: lessonsFound.filter { !refused.contains($0.id) }
        }
    }

    /// Those waiting for a yes or no.
    public func lessonsToAsk(_ mode: LearningMode) -> [AILesson] {
        mode == .askMe ? lessonsFound.filter { !agreed.contains($0.id) && !refused.contains($0.id) } : []
    }

    public mutating func answer(_ lesson: AILesson.ID, use: Bool) {
        if use { agreed.insert(lesson); refused.remove(lesson) } else { refused.insert(lesson); agreed.remove(lesson) }
    }

    /// Deletes a lesson and the decisions behind it.
    public mutating func forgetLesson(_ lesson: AILesson.ID) {
        decisions[lesson] = nil
        agreed.remove(lesson)
        refused.remove(lesson)
    }

    /// "dinners", "tags under likes", "repeating events": what the thing is, in our words only.
    static func noun(_ tool: ToolDescriptor, trait: String?) -> String {
        switch tool.id {
        case "calendar.create": return trait == nil || trait == "never" ? "events" : "repeating events"
        case "reminders.create": return "reminders"
        case BuildTools.chore: return "chores"
        case BuildTools.bill: return "bills"
        case BuildTools.person: return "people's profiles"
        case MemoryItem.saveTool: return "facts to remember"
        case ProfileBook.addTool: return trait.flatMap(FamilyProfile.Field.init(rawValue:)).map { "tags under \($0.phrase)" } ?? "tags"
        case MealProposal.planTool: return trait.flatMap(MealSlot.init(rawValue:)).map { "dishes for \($0.label.lowercased())" } ?? "dishes"
        case MealProposal.recipeTool: return "recipes"
        case MealProposal.shopTool: return "shopping"
        case CollectionBuild.tool: return "collections"
        default: return "things"
        }
    }

    /// For another device: what was learned goes, and the list doesn't, since it names this device's own items.
    public var forAnotherDevice: MadeByAIBook {
        var copy = self
        copy.items = []
        return copy
    }
}
