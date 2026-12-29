import Foundation

// Children's stickers between the linked adults' phones (Michael, 29 Dec 2026): the sticker on each
// chore, each child's theme and path, and stickers drawn for the family. Off until each adult switches it
// on, and sealed as everything of the family's is. A chore is named by the reminder's external identifier,
// never its title, as a star is.
//
// Each sync, the app shares what changed here since the last one (`shareStickers`), syncs, and takes in
// what the other phones changed (`receiveStickers`). One chore has one sticker a day, whichever phone it
// was ticked on. When two phones chose different ones, the later choice wins, by when it was made and not
// by which phone synced first.

/// What travels: one of three things, each a record of its own.
public enum SharedStickers: Codable, Sendable, Hashable {
    case placed(SharedSticker)
    case child(SharedChildStickers)
    case drawn(DrawnSticker)

    /// The record's name, the same on every phone. A chore's is a hash, so Apple doesn't see it.
    var recordName: String {
        switch self {
        case .placed(let placed): Self.prefix + "on." + FamilyItem.hashed(placed.choreExternalID + "|" + placed.day)
        case .child(let child): Self.prefix + "child." + child.childID.uuidString
        case .drawn(let drawn): Self.prefix + "drawn." + drawn.id.uuidString
        }
    }

    static let prefix = "sticker."

    /// Whether this phone's is newer than the family's, so it goes.
    func beats(_ other: SharedStickers) -> Bool {
        switch (self, other) {
        case (.placed(let mine), .placed(let theirs)): mine.at > theirs.at || mine.first < theirs.first
        case (.child(let mine), .child(let theirs)): mine.at > theirs.at || mine.pathAt > theirs.pathAt
        case (.drawn(let mine), .drawn(let theirs)): mine.at > theirs.at
        default: false
        }
    }

    func validate() throws {
        switch self {
        case .placed(let placed): try placed.validate()
        case .child(let child): try child.validate()
        case .drawn(let drawn): try FamilyLimits.text(drawn.words, max: DrawnSticker.maxWords, what: "Sticker")
        }
    }
}

/// The sticker on one chore, for one day.
public struct SharedSticker: Codable, Sendable, Hashable {
    static let maxNameLength = 60

    public var childID: UUID
    public var choreExternalID: String
    public var day: String
    public var sticker: String
    public var first: Date
    public var at: Date

    func validate() throws {
        try FamilyLimits.text(choreExternalID, max: ChoreAssignment.maxIdentifierLength, what: "Reminder identifier")
        try FamilyLimits.day(day)
        try FamilyLimits.text(sticker, max: Self.maxNameLength, what: "Sticker")
    }
}

/// One child's theme, the reward they are saving for and where their path began. Never a total.
public struct SharedChildStickers: Codable, Sendable, Hashable {
    public struct Reward: Codable, Sendable, Hashable {
        public var name: String
        public var stars: Int
    }

    public var childID: UUID
    /// `StickerTheme`, as text, so one from a newer version is kept as it came.
    public var theme: String
    public var reward: Reward?
    public var needed: Int?
    public var at: Date
    public var pathFrom: Date?
    public var pathAt: Date

    func validate() throws {
        try FamilyLimits.text(theme, max: 20, what: "Theme")
        if let reward {
            try FamilyLimits.text(reward.name, max: StarGoal.maxNameLength, what: "Reward")
            guard (1...StarGoal.maxTarget).contains(reward.stars) else { throw FamilyModelError.invalid("A reward's stars are out of range") }
        }
        if let needed, !(ChildStickers.fewest...ChildStickers.most).contains(needed) {
            throw FamilyModelError.invalid("A path takes \(ChildStickers.fewest) to \(ChildStickers.most) stickers")
        }
    }
}

/// Which child here is which member. One who isn't linked to a member stays on this phone.
public struct FamilyStickerPeople: Sendable {
    let members: [String: UUID]
    let names: [UUID: String]

    public init(_ book: ProfileBook) {
        let linked = book.people.compactMap { profile in profile.memberID.map { (profile.name, $0) } }
        members = Dictionary(linked, uniquingKeysWith: { first, _ in first })
        names = Dictionary(linked.map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Everything of the stickers' that the family shares, by record name.
    func items(of book: StickerBook, stars: StarBook) -> [String: SharedStickers] {
        var items: [SharedStickers] = book.placements.compactMap { placement in
            guard let child = members[placement.person], let external = placement.externalID else { return nil }
            return .placed(SharedSticker(childID: child, choreExternalID: external, day: placement.day, sticker: placement.sticker,
                                         first: placement.first, at: placement.at))
        }
        items += book.children.compactMap { person, kept in
            guard let child = members[person] else { return nil }
            let goal = stars.goal(for: person)
            return .child(SharedChildStickers(childID: child, theme: kept.theme.rawValue,
                                              reward: goal.map { .init(name: $0.name, stars: $0.target) }, needed: kept.needed,
                                              at: kept.at, pathFrom: kept.pathFrom, pathAt: kept.pathAt))
        }
        items += book.drawn.map { .drawn($0) }
        return Dictionary(items.map { ($0.recordName, $0) }, uniquingKeysWith: { first, _ in first })
    }
}

extension FamilyReplica {
    /// What the family has of the stickers, by record name. Nil for one taken back.
    var stickers: [String: SharedStickers?] {
        entries.filter { $0.key.hasPrefix(SharedStickers.prefix) }.mapValues { entry in
            if case .stickers(let shared)? = entry.record.item { return shared }
            return nil
        }
    }

    func takenBackByAnother(_ name: String) -> Bool {
        guard let record = entries[name]?.record else { return false }
        return record.deleted && record.deviceID != deviceID
    }
}

extension FamilyState {
    /// Before a sync: shares what changed on this phone since the last one. Nothing while it is off.
    /// Anything the gate refuses, such as a chore in an Only me list, stays on this phone.
    public mutating func shareStickers(_ book: StickerBook, stars: StarBook, people: FamilyStickerPeople, marks: FamilyOnlyMe,
                                       now: Date = Date()) {
        guard sharing.stickers, var replica, replica.phase == .member else { return }
        let mine = people.items(of: book, stars: stars), known = stickersKnown ?? [], theirs = replica.stickers
        for (name, item) in mine.sorted(by: { $0.key < $1.key }) {
            if let held = theirs[name] ?? nil {
                guard item.beats(held) else { continue }
                // The path and the rest of a child's are settled apart, so a newer theme here never undoes a
                // path started again there.
                try? replica.share(.stickers(item.settled(with: held)), choices: sharing, marks: marks, now: now)
            } else if !(known.contains(name) && replica.takenBackByAnother(name)) {
                try? replica.share(.stickers(item), choices: sharing, marks: marks, now: now)
            }
        }
        for name in known.sorted() where mine[name] == nil {
            guard let held = theirs[name] ?? nil, !book.hasFolded(held) else { continue }
            try? replica.unshare(.stickers(held), now: now)
        }
        self.replica = replica
    }

    /// After a sync: takes in what the other phones changed.
    /// - Parameter snapshot: the stickers as `shareStickers` read them. One taken off here since then
    ///   isn't put back, and goes at the next sync.
    /// - Parameter chores: this phone's id for each chore, by its external identifier.
    public mutating func receiveStickers(into book: inout StickerBook, stars: inout StarBook, sharedFrom snapshot: StickerBook,
                                         people: FamilyStickerPeople, chores: [String: String] = [:]) {
        guard sharing.stickers, let replica, replica.phase == .member else { return }
        let before = people.items(of: snapshot, stars: stars), known = stickersKnown ?? []
        var here = people.items(of: book, stars: stars)
        var next: Set<String> = []
        for (name, held) in replica.stickers.sorted(by: { $0.key < $1.key }) {
            if let held {
                next.insert(name)
                if before[name] != nil, here[name] == nil { continue }
                book.take(held, stars: &stars, people: people, chores: chores)
            } else if known.contains(name), replica.takenBackByAnother(name), let mine = here[name] {
                book.drop(mine, people: people)
                here[name] = nil
            }
        }
        stickersKnown = next
    }

    /// Switches it on or off on this phone. Off keeps what the family already has, and shares nothing more.
    public mutating func setSharingStickers(_ on: Bool) {
        sharing.stickers = on
        stickersKnown = nil
    }
}

extension SharedStickers {
    /// This phone's, with whatever part of the family's is newer.
    func settled(with other: SharedStickers) -> SharedStickers {
        switch (self, other) {
        case (.placed(let mine), .placed(let theirs)):
            var settled = mine.at > theirs.at ? mine : theirs
            settled.first = min(mine.first, theirs.first)
            return .placed(settled)
        case (.child(let mine), .child(let theirs)):
            var settled = mine.at > theirs.at ? mine : theirs
            let path = mine.pathAt > theirs.pathAt ? mine : theirs
            settled.pathFrom = path.pathFrom
            settled.pathAt = path.pathAt
            return .child(settled)
        default:
            return self
        }
    }
}

extension StickerBook {
    /// One that only dropped off this phone's list isn't taken back from the family.
    func hasFolded(_ shared: SharedStickers) -> Bool {
        guard case .placed(let placed) = shared, let foldedTo else { return false }
        return placed.first <= foldedTo
    }

    mutating func take(_ shared: SharedStickers, stars: inout StarBook, people: FamilyStickerPeople, chores: [String: String]) {
        switch shared {
        case .placed(let placed):
            guard let person = people.names[placed.childID] else { return }
            receive(StickerPlacement(person: person, choreID: chores[placed.choreExternalID] ?? placed.choreExternalID,
                                     externalID: placed.choreExternalID, day: placed.day,
                                     sticker: placed.sticker, first: placed.first, at: placed.at))
        case .child(let theirs):
            guard let person = people.names[theirs.childID] else { return }
            var mine = child(person)
            if theirs.at > mine.at {
                mine.theme = StickerTheme(rawValue: theirs.theme) ?? mine.theme
                mine.needed = theirs.needed
                mine.at = theirs.at
                stars.setGoal(theirs.reward.map { StarGoal(person: person, name: $0.name, target: $0.stars) }, for: person)
            }
            if theirs.pathAt > mine.pathAt {
                mine.pathFrom = theirs.pathFrom
                mine.pathAt = theirs.pathAt
                mine.trade = nil
                mine.pathBefore = nil
            }
            setChild(mine, for: person)
        case .drawn(let sticker):
            if drawing(sticker.name).map({ sticker.at > $0.at }) ?? true { keep(sticker) }
        }
    }

    mutating func drop(_ shared: SharedStickers, people: FamilyStickerPeople) {
        switch shared {
        case .placed(let placed): remove(choreID: placed.choreExternalID, externalID: placed.choreExternalID, day: placed.day)
        case .child(let theirs):
            if let person = people.names[theirs.childID] { forgetChild(person) }
        case .drawn(let sticker): deleteDrawing(sticker.id)
        }
    }
}
