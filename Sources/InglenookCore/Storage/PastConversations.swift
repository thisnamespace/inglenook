import Foundation

// Past conversations in Ask, and tidying the stale ones (Michael's decisions, 26 Dec 2026).
//
// Starting a new conversation used to delete the one before. Now it goes on a list, kept in the vault
// for as long as Settings, Privacy, Keep conversations for says, which may be for ever. Only the turns are kept:
// changes waiting for a tap stay with Ask itself. Each is held as `KeptThread` holds one, with labels
// such as "Child B" in place of the family's names.
//
// Tidying is plain code. It looks at when a conversation was last used, how long it is and whether it
// changed anything, never at what was said, and no brain is asked. It moves a conversation to Recently
// deleted, where it waits 30 days and can be put back, so nothing is destroyed without a tap or its
// time running out (rule 4). It suggests at first. If the person chose "Learn, then do it", it tidies a
// kind by itself once they have agreed to that kind often enough, says so, and offers to put them back.

public struct PastConversation: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    /// The turns, with labels in place of names. Never any change waiting for a tap.
    public var thread: KeptThread
    /// Kept whatever the time chosen in Settings, and never suggested for tidying.
    public var pinned: Bool
    /// When it was last opened again from the list.
    public var openedAt: Date?
    /// When it went to Recently deleted. Nil for one on the list.
    public var deletedAt: Date?
    /// Set when tidying moved it there by itself, with the kind it was taken for.
    public var tidiedAs: StaleKind?
    /// The person said to keep it when tidying suggested it, so it isn't suggested again.
    public var keepAsked: Bool
    /// Set once it is shared with the family, by this phone or another (stage 3): it lists under Family.
    public var family: FamilyShelfMark?
    /// Set on each part of one long conversation that was split (`ThreadSplit`), so they can be joined again.
    public var split: SplitMark?
    /// The name the person gave it, in place of the first thing asked.
    public var name: String?

    public init(id: UUID = UUID(), thread: KeptThread, pinned: Bool = false) {
        self.id = id
        self.thread = thread
        self.pinned = pinned
        self.keepAsked = false
    }

    enum CodingKeys: String, CodingKey { case id, thread, pinned, openedAt, deletedAt, tidiedAs, keepAsked, family, split, name }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        thread = try c.decode(KeptThread.self, forKey: .thread)
        pinned = (try? c.decodeIfPresent(Bool.self, forKey: .pinned)) ?? false
        openedAt = try? c.decodeIfPresent(Date.self, forKey: .openedAt)
        deletedAt = try? c.decodeIfPresent(Date.self, forKey: .deletedAt)
        tidiedAs = try? c.decodeIfPresent(StaleKind.self, forKey: .tidiedAs)
        keepAsked = (try? c.decodeIfPresent(Bool.self, forKey: .keepAsked)) ?? false
        family = try? c.decodeIfPresent(FamilyShelfMark.self, forKey: .family)
        split = try? c.decodeIfPresent(SplitMark.self, forKey: .split)
        name = try? c.decodeIfPresent(String.self, forKey: .name)
    }

    /// Which list it is on.
    public var shelf: ConversationShelf.Shelf { family == nil ? .mine : .family }

    /// When it was last of use: its last message, or when it was last opened again.
    public var lastUsed: Date { max(thread.touchedAt, openedAt ?? .distantPast) }

    /// What its time runs from: when it was last of use, or when it was split off a longer one. A part from
    /// weeks ago was kept as long as the whole was, so splitting deletes nothing.
    var keptFrom: Date { max(lastUsed, split?.at ?? .distantPast) }

    /// The name it was given, or else the first thing asked, short, with the names put back.
    public var title: String {
        if let name { return name }
        let title = ConversationTitle.of(thread.named().exchanges.first.map { $0.pasted ? $0.reply : $0.question } ?? "")
        return title.isEmpty ? "Conversation" : title
    }

    /// Whether anything asked or answered in it holds every one of these words.
    func holds(_ words: [String]) -> Bool {
        let text = ([name ?? ""] + thread.named().exchanges.map { $0.question + " " + $0.reply }).joined(separator: " ")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        return words.allSatisfy(text.contains)
    }
}

/// Why a conversation looks stale. Each is learned on its own: agreeing that quick questions can go says
/// nothing about long ones.
public enum StaleKind: String, Codable, CodingKeyRepresentable, Sendable, CaseIterable, Hashable {
    /// One question and its answer, a week ago or more, which changed nothing.
    case quickQuestion
    /// It added or changed something, and hasn't been used for a month.
    case finished
    /// Anything else not used for three months.
    case untouched

    public var label: String {
        switch self {
        case .quickQuestion: "One quick question, over a week old"
        case .finished: "Finished, and not used for a month"
        case .untouched: "Not used for three months"
        }
    }

    public static func of(_ conversation: PastConversation, now: Date) -> StaleKind? {
        guard !conversation.pinned, !conversation.keepAsked, conversation.deletedAt == nil else { return nil }
        let days = now.timeIntervalSince(conversation.keptFrom) / 86_400
        let turns = conversation.thread.exchanges
        let changed = turns.contains { !$0.done.isEmpty }
        if days >= 7, turns.count <= 1, !changed { return .quickQuestion }
        if days >= 30, changed { return .finished }
        return days >= 90 ? .untouched : nil
    }
}

/// What tidying may do. It starts at Ask me, as everything that learns does (rule 6).
public enum TidyMode: String, Codable, Sendable, CaseIterable, Identifiable {
    case off, askMe, learn

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .off: "Off"
        case .askMe: "Ask me"
        case .learn: "Learn, then do it"
        }
    }

    public var footer: String {
        switch self {
        case .off: "Inglenook won't suggest old conversations to clear away."
        case .askMe: "Inglenook suggests old ones to clear away, at most once a week. They go to Recently deleted for 30 days."
        case .learn: "Once you've agreed to a kind \(ConversationTidying.enough) times, Inglenook clears that kind away by itself and tells you. They go to Recently deleted for 30 days."
        }
    }
}

/// What tidying has learned: only counts, for each kind of conversation. Never what one said.
public struct ConversationTidying: Codable, Sendable, Equatable {
    /// How many of a kind must have been agreed to, over more than one suggestion, before it is learned.
    public static let enough = 6
    static let suggestionsNeeded = 2
    static let between: TimeInterval = 7 * 86_400

    struct Tally: Codable, Sendable, Equatable {
        var agreed = 0
        var suggestions = 0
    }

    public var mode: TidyMode = .askMe
    var tallies: [StaleKind: Tally] = [:]
    /// When it last suggested or tidied, so it is at most once a week.
    var lastAt: Date?

    public init() {}

    enum CodingKeys: String, CodingKey { case mode, tallies, lastAt }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // A choice this build can't read never tidies by itself.
        mode = (try? c.decodeIfPresent(TidyMode.self, forKey: .mode)) ?? .askMe
        tallies = (try? c.decodeIfPresent([StaleKind: Tally].self, forKey: .tallies)) ?? [:]
        lastAt = try? c.decodeIfPresent(Date.self, forKey: .lastAt)
    }

    public func hasLearned(_ kind: StaleKind) -> Bool {
        guard let tally = tallies[kind] else { return false }
        return tally.agreed >= Self.enough && tally.suggestions >= Self.suggestionsNeeded
    }

    /// The kinds it has learned, for What Inglenook knows.
    public var learned: [StaleKind] { StaleKind.allCases.filter(hasLearned) }

    /// Keeping one, or putting one back, starts that kind again: it asks until it is agreed to afresh.
    mutating func refused(_ kind: StaleKind) { tallies[kind] = nil }

    mutating func agreed(_ kinds: [StaleKind]) {
        for (kind, group) in Dictionary(grouping: kinds, by: { $0 }) {
            tallies[kind, default: Tally()].agreed += group.count
            tallies[kind, default: Tally()].suggestions += 1
        }
    }

    public mutating func forget() { tallies = [:] }
}

/// A conversation shared with the family: which one, and who shared it.
public struct FamilyShelfMark: Codable, Sendable, Equatable {
    /// The `SharedConversation` it is, the same on every phone.
    public var sharedID: UUID
    /// Who shared it. Nil when it was this phone's adult.
    public var fromName: String?
    public var sharedAt: Date

    public init(sharedID: UUID, fromName: String?, sharedAt: Date) {
        self.sharedID = sharedID
        self.fromName = fromName
        self.sharedAt = sharedAt
    }

    /// "Shared by Alex" or "Shared by you".
    public var byLine: String { "Shared by \(fromName ?? "you")" }
}

/// Every past conversation, in the vault.
public struct ConversationShelf: Codable, Sendable, Equatable {
    /// Past conversations' two lists (stage 3): your own, and those shared with the family.
    public enum Shelf: String, Codable, Sendable, CaseIterable, Identifiable {
        case mine, family
        public var id: String { rawValue }
        public var label: String { self == .mine ? "Mine" : "Family" }
    }

    /// How many are held. At the limit the oldest that isn't pinned goes to Recently deleted.
    public static let most = 1000
    /// How long one waits in Recently deleted.
    public static let deletedFor: TimeInterval = 30 * 86_400
    /// Fewer than this aren't worth a suggestion.
    static let worthSuggesting = 3

    var all: [PastConversation] = []
    /// The one opened again in Ask, so going back to the list changes it and doesn't add another.
    public private(set) var openID: UUID?
    public var tidying = ConversationTidying()
    /// Whether a question about something talked about before offers to carry on from it (`pickUp`).
    public var picksUp = true
    /// Splitting one long conversation was offered, and answered. It is offered once.
    public var splitAsked = false
    /// The family's shared conversations already taken in here, so one deleted here doesn't come back.
    /// Only ids the family still holds a record for are kept.
    var familyTaken: Set<UUID> = []

    public init() {}

    enum CodingKeys: String, CodingKey { case all, openID, tidying, picksUp, splitAsked, familyTaken }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        all = ((try? c.decodeIfPresent([Lenient<PastConversation>].self, forKey: .all)) ?? []).compactMap(\.value)
        openID = try? c.decodeIfPresent(UUID.self, forKey: .openID)
        tidying = (try? c.decodeIfPresent(ConversationTidying.self, forKey: .tidying)) ?? ConversationTidying()
        picksUp = (try? c.decodeIfPresent(Bool.self, forKey: .picksUp)) ?? true
        splitAsked = (try? c.decodeIfPresent(Bool.self, forKey: .splitAsked)) ?? false
        familyTaken = (try? c.decodeIfPresent(Set<UUID>.self, forKey: .familyTaken)) ?? []
    }

    /// The list, newest first, without the one open in Ask.
    public var listed: [PastConversation] {
        all.filter { $0.deletedAt == nil && $0.id != openID }.sorted { ($0.lastUsed, $0.id.uuidString) > ($1.lastUsed, $1.id.uuidString) }
    }

    /// One of the two lists, newest first.
    public func listed(on shelf: Shelf) -> [PastConversation] { listed.filter { $0.shelf == shelf } }

    /// Whether any conversation, deleted or not, is the family's. Past conversations shows Mine and Family once one is.
    public var hasFamily: Bool { all.contains { $0.family != nil } }

    public var recentlyDeleted: [PastConversation] {
        all.filter { $0.deletedAt != nil }.sorted { ($0.deletedAt ?? .distantPast) > ($1.deletedAt ?? .distantPast) }
    }

    public var isEmpty: Bool { all.isEmpty }

    /// Those on the list where every word typed was said.
    public func matching(_ query: String) -> [PastConversation] {
        let words = query.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).split(separator: " ").map(String.init)
        return words.isEmpty ? listed : listed.filter { $0.holds(words) }
    }

    /// The same, on one list.
    public func matching(_ query: String, on shelf: Shelf) -> [PastConversation] {
        matching(query).filter { $0.shelf == shelf }
    }

    public func conversation(_ id: UUID) -> PastConversation? { all.first { $0.id == id } }

    // MARK: The family's

    /// After the user shares all of one: it moves to Family, as shared by you.
    public mutating func markShared(_ id: UUID, as shared: SharedConversation, now: Date) {
        guard let index = all.firstIndex(where: { $0.id == id }) else { return }
        all[index].family = FamilyShelfMark(sharedID: shared.id, fromName: nil, sharedAt: now)
    }

    /// After the user starts a new one without the private turns: the new one is under Family, and the
    /// whole conversation stays under Mine.
    public mutating func addShared(_ shared: SharedConversation, keep: ConversationKeep, now: Date) {
        guard keep != .untilLock, !shared.turns.isEmpty else { return }
        var past = PastConversation(thread: KeptThread(touchedAt: shared.at, exchanges: shared.turns.map {
            KeptExchange(question: $0.question, pasted: $0.pasted, reply: $0.reply)
        }))
        past.family = FamilyShelfMark(sharedID: shared.id, fromName: nil, sharedAt: now)
        all.append(past)
    }

    /// After a sync: takes in what the other adults shared, once each. One deleted here isn't taken in
    /// again; and deleting one on another phone leaves the copy here alone. Returns how many came in.
    @discardableResult
    public mutating func receive(from family: FamilyReplica, keep: ConversationKeep, now: Date) -> Int {
        guard keep != .untilLock, family.phase == .member else { return 0 }
        var count = 0
        for (shared, name) in family.conversationsFromOthers() where !familyTaken.contains(shared.id) {
            familyTaken.insert(shared.id)
            guard !all.contains(where: { $0.family?.sharedID == shared.id }) else { continue }
            var past = PastConversation(thread: shared.thread())
            past.family = FamilyShelfMark(sharedID: shared.id, fromName: name, sharedAt: now)
            all.append(past)
            count += 1
        }
        familyTaken.formIntersection(family.conversationIDs)
        purge(keep: keep, now: now)
        return count
    }

    /// Out of the family: what the others shared goes with the rest of the family's (`FamilyRules.departure`),
    /// and what this phone's adult shared stays, under Mine.
    public mutating func leftFamily() {
        all.removeAll { $0.family?.fromName != nil }
        for index in all.indices { all[index].family = nil }
        if let openID, !all.contains(where: { $0.id == openID }) { self.openID = nil }
        familyTaken = []
    }

    // MARK: To and from Ask

    /// Puts the conversation in Ask on the list, as a new one starts. Its waiting changes don't come. Returns
    /// which it is there, or nil when it isn't kept.
    @discardableResult
    public mutating func add(_ thread: KeptThread, keep: ConversationKeep, now: Date) -> UUID? {
        defer { openID = nil }
        var turns = thread
        turns.pending = []
        turns.handedOver = nil
        guard keep != .untilLock, !turns.exchanges.isEmpty else { return nil }
        var added = PastConversation(thread: turns)
        if let openID, let index = all.firstIndex(where: { $0.id == openID }) {
            all[index].thread = turns
            added = all[index]
        } else {
            all.append(added)
        }
        purge(keep: keep, now: now)
        while all.filter({ $0.deletedAt == nil }).count > Self.most,
              let oldest = all.indices.filter({ all[$0].deletedAt == nil && !all[$0].pinned }).min(by: { all[$0].lastUsed < all[$1].lastUsed }) {
            all[oldest].deletedAt = now
        }
        return conversation(added.id)?.deletedAt == nil ? conversation(added.id)?.id : nil
    }

    /// Opens one again: its thread, for Ask to put back. Nil once it has gone.
    public mutating func open(_ id: UUID, now: Date) -> KeptThread? {
        guard let index = all.firstIndex(where: { $0.id == id && $0.deletedAt == nil }) else { return nil }
        all[index].openedAt = now
        openID = id
        return all[index].thread
    }

    /// Forgets which is open, such as when Ask is cleared and it goes with it.
    public mutating func closeOpen(deleting: Bool) {
        if deleting, let openID { all.removeAll { $0.id == openID } }
        openID = nil
    }

    // MARK: Keeping and deleting

    public mutating func setPinned(_ pinned: Bool, _ id: UUID) {
        guard let index = all.firstIndex(where: { $0.id == id }) else { return }
        all[index].pinned = pinned
    }

    /// Gives one a name. An empty one goes back to the first thing asked.
    public mutating func rename(_ id: UUID, to name: String) {
        guard let index = all.firstIndex(where: { $0.id == id }) else { return }
        let name = String(name.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(80))
        all[index].name = name.isEmpty ? nil : name
    }

    /// To Recently deleted, where it can be put back.
    public mutating func delete(_ id: UUID, now: Date) {
        guard let index = all.firstIndex(where: { $0.id == id }) else { return }
        all[index].deletedAt = now
        all[index].tidiedAs = nil
    }

    public mutating func putBack(_ id: UUID, now: Date) {
        guard let index = all.firstIndex(where: { $0.id == id }) else { return }
        // Tidying got this one wrong, so it asks about its kind again.
        if let kind = all[index].tidiedAs { tidying.refused(kind) }
        all[index].deletedAt = nil
        all[index].tidiedAs = nil
        all[index].keepAsked = true
        // Used now, so its time doesn't run out as it comes back.
        all[index].openedAt = now
    }

    /// Gone now, from Recently deleted.
    public mutating func deleteForGood(_ id: UUID) { all.removeAll { $0.id == id } }

    public mutating func emptyRecentlyDeleted() { all.removeAll { $0.deletedAt != nil } }

    /// Every conversation goes. What tidying learned goes with them; its switch stays.
    public mutating func clear() {
        all = []
        openID = nil
        tidying.forget()
    }

    /// The family conversations among these ids: deleting them here takes the family's copy out of iCloud.
    public func familyIDs(of ids: [UUID]) -> [UUID] {
        ids.compactMap { id in all.first { $0.id == id }?.family?.sharedID }
    }

    /// How many a shorter time would delete, to say before it is chosen.
    public func wouldGo(keeping keep: ConversationKeep, now: Date) -> Int {
        all.count - Self.left(all, keep: keep, now: now).count
    }

    /// Deletes what has had its time: the time chosen in Settings, unless pinned, and 30 days in
    /// Recently deleted. "Until Inglenook locks" keeps none at all.
    public mutating func purge(keep: ConversationKeep, now: Date) {
        all = Self.left(all, keep: keep, now: now)
        if keep == .untilLock { openID = nil }
    }

    private static func left(_ all: [PastConversation], keep: ConversationKeep, now: Date) -> [PastConversation] {
        guard keep != .untilLock else { return [] }
        return all.filter { conversation in
            if let deletedAt = conversation.deletedAt {
                guard now.timeIntervalSince(deletedAt) < Self.deletedFor else { return false }
            }
            return conversation.pinned || !keep.expired(touchedAt: conversation.keptFrom, now: now)
        }
    }

    // MARK: Tidying

    private func stale(now: Date) -> [(id: UUID, kind: StaleKind)] {
        listed.compactMap { conversation in StaleKind.of(conversation, now: now).map { (conversation.id, $0) } }
    }

    private func isDue(_ now: Date) -> Bool {
        guard let last = tidying.lastAt else { return true }
        return now.timeIntervalSince(last) >= ConversationTidying.between || last > now.addingTimeInterval(3600)
    }

    /// The stale conversations to suggest clearing away, or none: when it is off, when it asked in the
    /// last week, or when there are too few to be worth a card.
    public func suggestion(now: Date) -> [PastConversation] {
        guard tidying.mode != .off, isDue(now) else { return [] }
        let ids = Set(stale(now: now).map(\.id))
        return ids.count >= Self.worthSuggesting ? listed.filter { ids.contains($0.id) } : []
    }

    /// The answer to a suggestion: these go to Recently deleted, and the rest of what was suggested stays
    /// and isn't suggested again.
    public mutating func answer(suggested: [UUID], clearing: Set<UUID>, now: Date) {
        tidying.lastAt = now
        var agreed: [StaleKind] = []
        var kept: Set<StaleKind> = []
        for id in suggested {
            guard let index = all.firstIndex(where: { $0.id == id }), let kind = StaleKind.of(all[index], now: now) else { continue }
            if clearing.contains(id) {
                agreed.append(kind)
                all[index].deletedAt = now
            } else {
                kept.insert(kind)
                all[index].keepAsked = true
            }
        }
        tidying.agreed(agreed)
        kept.forEach { tidying.refused($0) }
    }

    /// Not now: asks again in a week. Nothing is learned from it.
    public mutating func putOff(now: Date) { tidying.lastAt = now }

    /// Clears away the kinds it has learned, when the person chose "Learn, then do it". Returns those it
    /// moved to Recently deleted, for Ask to say so with a way to put them back.
    public mutating func tidyByItself(now: Date) -> [UUID] {
        guard tidying.mode == .learn, isDue(now) else { return [] }
        let moving = stale(now: now).filter { tidying.hasLearned($0.kind) }
        guard !moving.isEmpty else { return [] }
        // The week isn't used up: a suggestion about a kind not learned yet may still follow.
        for (id, kind) in moving {
            guard let index = all.firstIndex(where: { $0.id == id }) else { continue }
            all[index].deletedAt = now
            all[index].tidiedAs = kind
        }
        return moving.map(\.id)
    }
}
