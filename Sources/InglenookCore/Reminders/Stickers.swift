import Foundation

// Stickers on chore stars (Michael, 29 Dec 2026). A child picks one for each chore they do, and the
// stickers make a path towards the reward they are saving for, which is `StarBook`'s own: there is no
// second reward here. Plain code. No brain sees a chore, a sticker, a path or a theme, nothing counts a
// chore that wasn't done, and children are never put side by side.

/// What a child's frame looks like. Kept against the child, so it is the one they asked for.
public enum StickerTheme: String, Codable, Sendable, CaseIterable, Identifiable {
    case space, meadow, sea

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .space: "Space"
        case .meadow: "Meadow"
        case .sea: "Sea"
        }
    }
}

/// The sticker on one chore's star, for one day. No title: the chore's id, as a star has (rule 6).
public struct StickerPlacement: Codable, Sendable, Hashable, Identifiable {
    public var person: String
    /// The reminder's id on this device.
    public var choreID: String
    /// The reminder's identifier that is the same on every phone, when it has one.
    public var externalID: String?
    /// "yyyy-MM-dd", as `StarBook.stamp` writes it.
    public var day: String
    /// A name in the pack, or one drawn for the family (`DrawnSticker.name`).
    public var sticker: String
    /// When a sticker was first put on this chore: its place on the path, whatever it is changed to.
    public var first: Date
    /// When this one was chosen. The later of two wins.
    public var at: Date

    public var id: String { (externalID ?? choreID) + "|" + day }

    func isFor(_ choreID: String, externalID: String?, day: String) -> Bool {
        guard self.day == day else { return false }
        if self.choreID == choreID { return true }
        return externalID != nil && self.externalID == externalID
    }
}

/// What is kept against one child: their theme, how many stickers the reward takes, and where the path
/// they are on began.
public struct ChildStickers: Codable, Sendable, Equatable {
    public static let fewest = 3
    public static let most = 10

    public var theme: StickerTheme
    /// How many stickers the reward takes. Nil takes it from the reward's stars.
    public internal(set) var needed: Int?
    /// When the theme, the number or the reward last changed here, so the later of two phones wins.
    public internal(set) var at: Date
    /// The path is the stickers first put on after this.
    public internal(set) var pathFrom: Date?
    /// When the path was last started again.
    public internal(set) var pathAt: Date
    /// The trade that last started it, and where it was before, for Undo.
    var trade: String?
    var pathBefore: Date?

    static let never = Date(timeIntervalSince1970: 0)

    public init(theme: StickerTheme = .space, needed: Int? = nil) {
        self.theme = theme
        self.needed = needed.map(Self.held)
        at = Self.never
        pathAt = Self.never
    }

    static func held(_ count: Int) -> Int { min(max(count, fewest), most) }

    enum CodingKeys: String, CodingKey { case theme, needed, at, pathFrom, pathAt, trade, pathBefore }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // A theme from a newer version shows as the first one.
        theme = (try? c.decodeIfPresent(StickerTheme.self, forKey: .theme)) ?? .space
        needed = ((try? c.decodeIfPresent(Int.self, forKey: .needed)) ?? nil).map(Self.held)
        at = (try? c.decodeIfPresent(Date.self, forKey: .at)) ?? Self.never
        pathFrom = try? c.decodeIfPresent(Date.self, forKey: .pathFrom)
        pathAt = (try? c.decodeIfPresent(Date.self, forKey: .pathAt)) ?? Self.never
        trade = try? c.decodeIfPresent(String.self, forKey: .trade)
        pathBefore = try? c.decodeIfPresent(Date.self, forKey: .pathBefore)
    }
}

/// A child's stickers on the way to the reward they are saving for.
public struct StickerPath: Sendable, Equatable {
    /// Oldest first, at most `needed`.
    public var steps: [StickerPlacement]
    public var needed: Int
    /// Stickers past the last spot, which carry over when the path starts again.
    public var extra: Int
    /// The reward's name (`StarGoal`). A path always has one.
    public var reward: String

    public var left: Int { needed - steps.count }
    public var isEarned: Bool { left <= 0 }

    /// "4 of 10 stickers for Cinema trip", and once it is earned "Cinema trip is ready". Never a
    /// chore that wasn't done.
    public var line: String {
        isEarned ? "\(reward) is ready" : "\(steps.count) of \(needed) stickers for \(reward)"
    }
}

/// Stickers: off for each child until a grown-up switches them on (rule 3).
public struct StickerBook: Codable, Sendable, Equatable {
    public static let maxPlacements = 1_000
    /// How many favourites come first on the sheet.
    public static let favourites = 6
    /// How long after a chore its sticker can still be chosen from the child's screen.
    public static let laterDays = 7

    /// Whose chores ask for a sticker. No one, to start with.
    public private(set) var people: [String]
    public private(set) var children: [String: ChildStickers]
    /// Oldest first, by `first`. At most `maxPlacements`; older ones are folded into `picked`.
    public private(set) var placements: [StickerPlacement]
    /// How often each sticker was picked, by child, from placements that dropped off the list.
    public private(set) var picked: [String: [String: Int]]
    /// Stickers drawn for the family, each approved by a grown-up. At most `DrawnSticker.most`.
    public private(set) var drawn: [DrawnSticker]
    /// Placements first put on up to here have dropped off the list. They weren't taken back.
    private(set) var foldedTo: Date?

    public init() {
        people = []
        children = [:]
        placements = []
        picked = [:]
        drawn = []
    }

    public static let off = StickerBook()

    enum CodingKeys: String, CodingKey { case people, children, placements, picked, drawn, foldedTo }

    /// One entry this version can't read is dropped alone.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        people = (try? c.decodeIfPresent([String].self, forKey: .people)) ?? []
        children = ((try? c.decodeIfPresent([String: Lenient<ChildStickers>].self, forKey: .children)) ?? [:]).compactMapValues(\.value)
        placements = ((try? c.decodeIfPresent([Lenient<StickerPlacement>].self, forKey: .placements)) ?? []).compactMap(\.value)
        picked = (try? c.decodeIfPresent([String: [String: Int]].self, forKey: .picked)) ?? [:]
        drawn = ((try? c.decodeIfPresent([Lenient<DrawnSticker>].self, forKey: .drawn)) ?? []).compactMap(\.value)
        foldedTo = try? c.decodeIfPresent(Date.self, forKey: .foldedTo)
    }

    /// To the millisecond, so a time is the same after it has been sealed and read back.
    static func moment(_ date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 * 1_000).rounded() / 1_000)
    }

    // MARK: Who chooses

    /// Whether a chore of theirs asks for a sticker: they collect stars, and a grown-up switched it on.
    public func asks(_ person: String?, stars: StarBook) -> Bool {
        guard let person, stars.collects(person) else { return false }
        return people.contains(person)
    }

    public mutating func setAsks(_ on: Bool, for person: String) {
        people.removeAll { $0 == person }
        if on { people.append(person) }
    }

    /// A child has another name now, so their stickers go with it.
    mutating func rename(_ old: String, to new: String) {
        func now(_ name: String) -> String { ProfileText.isSame(name, old) ? new : name }
        var named: [String] = []
        for person in people.map(now) where !named.contains(person) { named.append(person) }
        people = named
        children = Dictionary(children.map { (now($0.key), $0.value) }, uniquingKeysWith: { first, _ in first })
        for index in placements.indices { placements[index].person = now(placements[index].person) }
        picked = Dictionary(picked.map { (now($0.key), $0.value) }, uniquingKeysWith: { $0.merging($1, uniquingKeysWith: +) })
    }

    // MARK: Stickers on chores

    public func placement(for choreID: String, externalID: String? = nil, day: String) -> StickerPlacement? {
        placements.first { $0.isFor(choreID, externalID: externalID, day: day) }
    }

    /// Puts a sticker on a chore, or changes the one there. One chore has one sticker a day.
    public mutating func place(_ sticker: String, person: String, choreID: String, externalID: String? = nil, day: String, at now: Date) {
        let now = Self.moment(now)
        if let index = placements.firstIndex(where: { $0.isFor(choreID, externalID: externalID, day: day) }) {
            placements[index].sticker = sticker
            // Always later than the one it takes the place of, whatever this device's clock says.
            placements[index].at = max(now, placements[index].at.addingTimeInterval(0.001))
            placements[index].choreID = choreID
            placements[index].externalID = placements[index].externalID ?? externalID
            return
        }
        // Each has a moment of its own, so the path has one order on every phone.
        let last = placements.last { $0.person == person }?.first
        let first = last.map { max(now, Self.moment($0.addingTimeInterval(0.001))) } ?? now
        insert(StickerPlacement(person: person, choreID: choreID, externalID: externalID, day: day, sticker: sticker, first: first, at: first))
    }

    /// Takes in one another phone shared. The later choice wins; its place on the path is the earlier.
    mutating func receive(_ other: StickerPlacement) {
        if let index = placements.firstIndex(where: { $0.isFor(other.choreID, externalID: other.externalID, day: other.day) }) {
            var mine = placements.remove(at: index)
            if other.at > mine.at {
                mine.sticker = other.sticker
                mine.at = other.at
            }
            mine.first = min(mine.first, other.first)
            // Until it is ticked here, a chore from another phone is known only by the identifier they share.
            if mine.choreID == mine.externalID { mine.choreID = other.choreID }
            mine.externalID = mine.externalID ?? other.externalID
            insert(mine)
        } else if foldedTo.map({ other.first > $0 }) ?? true {
            insert(other)
        }
    }

    private mutating func insert(_ placement: StickerPlacement) {
        let index = placements.lastIndex { ($0.first, $0.id) < (placement.first, placement.id) }.map { $0 + 1 } ?? 0
        placements.insert(placement, at: index)
        guard placements.count > Self.maxPlacements else { return }
        let old = placements.removeFirst()
        picked[old.person, default: [:]][old.sticker, default: 0] += 1
        foldedTo = old.first
    }

    /// Takes a sticker off, as when its star is taken back.
    public mutating func remove(choreID: String, externalID: String? = nil, day: String) {
        placements.removeAll { $0.isFor(choreID, externalID: externalID, day: day) }
    }

    public mutating func delete(_ id: StickerPlacement.ID) { placements.removeAll { $0.id == id } }

    /// Everything kept about one child's stickers. Whether they are asked stays.
    public mutating func clear(_ person: String) {
        placements.removeAll { $0.person == person }
        picked[person] = nil
        children[person] = nil
    }

    /// Newest first.
    public func placements(of person: String) -> [StickerPlacement] {
        placements.filter { $0.person == person }.reversed()
    }

    /// Stars this child earned in the last few days that have no sticker, newest first, to choose later.
    public func waiting(for person: String, stars: StarBook, now: Date, calendar: Calendar) -> [StarAward] {
        guard asks(person, stars: stars), let from = calendar.date(byAdding: .day, value: -(Self.laterDays - 1), to: now) else { return [] }
        let oldest = StarBook.stamp(from, calendar: calendar)
        return stars.awards.reversed().filter { award in
            award.person == person && award.day >= oldest && placement(for: award.choreID, day: award.day) == nil
        }
    }

    // MARK: Favourites

    /// How often this child picked each sticker.
    public func picks(of person: String) -> [String: Int] {
        placements.reduce(into: picked[person] ?? [:]) { counts, placement in
            if placement.person == person { counts[placement.sticker, default: 0] += 1 }
        }
    }

    /// This child's favourites, the most picked first, then the latest. Only stickers there still are.
    public func favourites(of person: String, pack: StickerPack) -> [String] {
        let latest = Dictionary(placements.enumerated().filter { $1.person == person }.map { ($1.sticker, $0) },
                                uniquingKeysWith: { $1 })
        return picks(of: person).filter { pack.knows($0.key) || drawing($0.key) != nil }
            .sorted { ($0.value, latest[$0.key] ?? -1, $1.key) > ($1.value, latest[$1.key] ?? -1, $0.key) }
            .prefix(Self.favourites).map(\.key)
    }

    // MARK: Themes and the path

    public func child(_ person: String) -> ChildStickers { children[person] ?? ChildStickers() }

    public mutating func setTheme(_ theme: StickerTheme, for person: String, at now: Date) {
        change(person, at: now) { $0.theme = theme }
    }

    public mutating func setNeeded(_ count: Int, for person: String, at now: Date) {
        change(person, at: now) { $0.needed = ChildStickers.held(count) }
    }

    private mutating func change(_ person: String, at now: Date, _ change: (inout ChildStickers) -> Void) {
        var child = child(person)
        change(&child)
        child.at = max(Self.moment(now), child.at.addingTimeInterval(0.001))
        children[person] = child
    }

    mutating func forgetChild(_ person: String) { children[person] = nil }

    mutating func setChild(_ child: ChildStickers, for person: String) { children[person] = child }

    /// How many stickers the reward takes: the number chosen, or the reward's stars held to 3 to 10.
    public func needed(for person: String, stars: StarBook) -> Int {
        child(person).needed ?? ChildStickers.held(stars.goal(for: person)?.target ?? 5)
    }

    /// Nil while the child isn't saving for anything.
    public func path(for person: String, stars: StarBook) -> StickerPath? {
        guard let goal = stars.goal(for: person) else { return nil }
        let from = child(person).pathFrom ?? .distantPast
        let on = placements.filter { $0.person == person && $0.first > from }
        let needed = needed(for: person, stars: stars)
        return StickerPath(steps: Array(on.prefix(needed)), needed: needed, extra: max(0, on.count - needed), reward: goal.name)
    }

    /// The reward was had: the stickers that earned it come off the path, and any extra carry over.
    mutating func startAgain(_ person: String, after count: Int, trade: String, at now: Date) {
        var child = child(person)
        let on = placements.filter { $0.person == person && $0.first > (child.pathFrom ?? .distantPast) }
        child.pathBefore = child.pathFrom
        child.pathFrom = on.prefix(count).last?.first ?? child.pathFrom
        child.pathAt = max(Self.moment(now), child.pathAt.addingTimeInterval(0.001))
        child.trade = trade
        children[person] = child
    }

    /// Keeps the stickers right after the stars changed, however they changed: a star taken back takes its
    /// sticker, a reward traded for starts the path again, its Undo puts the path back, and a path starts
    /// afresh for a child who had nothing to save for.
    public mutating func follow(from old: StarBook, to new: StarBook, at now: Date) {
        let kept = Set(new.awards.map(\.id))
        // Awards fold away in order once there are too many: those weren't taken back.
        let folded = new.carried != old.carried && new.awards.count == StarBook.maxAwards
        if !folded {
            for award in old.awards where !kept.contains(award.id) { remove(choreID: award.choreID, day: award.day) }
        }
        for person in Set(old.goals.map(\.person)).union(new.goals.map(\.person)) {
            let before = old.goal(for: person), after = new.goal(for: person)
            guard before != after else { continue }
            change(person, at: now) { _ in }
            if before == nil, let last = placements.last(where: { $0.person == person })?.first {
                children[person]?.pathFrom = last
                children[person]?.pathAt = Self.moment(now)
            }
        }
        let known = Set(old.trades.map(\.id)), traded = Set(new.trades.map(\.id))
        for trade in new.trades where !known.contains(trade.id) && old.goal(for: trade.person)?.name == trade.name {
            startAgain(trade.person, after: needed(for: trade.person, stars: old), trade: trade.id, at: now)
        }
        for trade in old.trades where !traded.contains(trade.id) && children[trade.person]?.trade == trade.id {
            guard var child = children[trade.person] else { continue }
            child.pathFrom = child.pathBefore
            child.pathAt = max(Self.moment(now), child.pathAt.addingTimeInterval(0.001))
            child.trade = nil
            child.pathBefore = nil
            children[trade.person] = child
        }
    }

    // MARK: Drawn for the family

    public func drawing(_ name: String) -> DrawnSticker? { drawn.first { $0.name == name } }

    /// Keeps a drawing a grown-up approved. Returns false when there is no room.
    @discardableResult
    public mutating func keep(_ sticker: DrawnSticker) -> Bool {
        if let index = drawn.firstIndex(where: { $0.id == sticker.id }) {
            drawn[index] = sticker
            return true
        }
        guard drawn.count < DrawnSticker.most else { return false }
        drawn.append(sticker)
        return true
    }

    /// The spots it was on go blank.
    public mutating func deleteDrawing(_ id: DrawnSticker.ID) { drawn.removeAll { $0.id == id } }

    /// What VoiceOver says for a sticker, or nil for one there isn't: its spot is blank.
    public func spoken(_ name: String, pack: StickerPack) -> String? {
        pack.knows(name) ? StickerPack.spoken(name) : drawing(name)?.words
    }
}

extension StarBook {
    /// The sticker path to the reward a child is saving for was finished, so they have had it: noted with
    /// what was traded, with the stars they have towards it, so one reward isn't paid for twice.
    @discardableResult
    public mutating func tradeForPath(_ person: String, on date: Date, calendar: Calendar) -> StarTrade? {
        guard collects(person), let goal = goal(for: person) else { return nil }
        return note(StarTrade(person: person, name: goal.name, stars: min(total(for: person), goal.target),
                              day: StarBook.stamp(date, calendar: calendar)))
    }
}

extension Vault {
    /// Changes the stars, and the stickers with them (`StickerBook.follow`).
    public mutating func setStars(_ book: StarBook, at now: Date = Date()) {
        let old = stars
        stars = book
        stickers.follow(from: old, to: book, at: now)
    }

    /// Start again: only once the reward is earned.
    @discardableResult
    public mutating func startStickersAgain(for person: String, at now: Date = Date(), calendar: Calendar = .current) -> StarTrade? {
        guard stickers.path(for: person, stars: stars)?.isEarned == true else { return nil }
        var book = stars
        guard let trade = book.tradeForPath(person, on: now, calendar: calendar) else { return nil }
        setStars(book, at: now)
        return trade
    }
}
