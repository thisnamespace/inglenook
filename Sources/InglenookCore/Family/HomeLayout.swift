import Foundation

// Home as its owner arranged it (Michael, 29 Dec 2026: "let people configure their own Home Screen like
// apple does with widgets"). Which parts are on home, in what order, and which tiles stay when they are
// empty. Plain code, with no brain (rule 12), kept in the vault for this device only.

/// A part of home that can be moved or taken off. What isn't here can't be: `HomeLayout.alwaysShown`.
public enum HomePart: String, CaseIterable, Sendable, Hashable, Identifiable {
    // In the order home starts with. A part added later goes in its place here, and so into its place on a
    // home arranged before there was one.
    case week, checkIns, today, coming, toDos, visitors, house, aims, movement
    // Around the house, a tile each, named as `HouseFeature` is.
    case meals, shopping, bills, money, chores, daysOut, collections, gifts
    case support

    public var id: String { rawValue }

    /// The feature a tile is for. Nil for a part that isn't a tile.
    public var feature: HouseFeature? { HouseFeature(rawValue: rawValue) }
    public var isTile: Bool { feature != nil }

    public init(_ feature: HouseFeature) {
        switch feature {
        case .meals: self = .meals
        case .shopping: self = .shopping
        case .bills: self = .bills
        case .money: self = .money
        case .chores: self = .chores
        case .daysOut: self = .daysOut
        case .collections: self = .collections
        case .gifts: self = .gifts
        }
    }

    public var title: String {
        switch self {
        case .week: "The week"
        case .checkIns: "Check-ins"
        case .today: "Today"
        case .coming: "Coming up"
        case .toDos: "To do"
        case .visitors: "Visitors"
        case .house: "The house"
        case .aims: "Family aims"
        case .movement: "Steps and standing"
        case .support: "Sit with me and Rough day"
        case .meals, .shopping, .bills, .money, .chores, .daysOut, .collections, .gifts: feature?.title ?? rawValue
        }
    }

    /// Why a part that is on home isn't to be seen there now.
    public var whenEmpty: String {
        switch self {
        case .week: "Shows with Calendars on"
        case .checkIns: "Shows on days you have one"
        case .today: "Shows every day"
        case .coming: "Shows once today has nothing more on"
        case .toDos: "Shows when something is due"
        case .visitors: "Shows in the days before a visit"
        case .house: "Shows when something is running low, due or worth saying"
        case .aims: "Shows while you have an aim"
        case .movement: "Shows with steps or standing on"
        case .support: "Shows with Extra support on"
        case .meals, .shopping, .bills, .money, .chores, .daysOut, .collections, .gifts: "Shows once it has something in it"
        }
    }

    /// The calendar's parts, which share a column where there are two.
    var isOfTheDay: Bool { self == .week || self == .today || self == .coming }
    /// Parts that go across both columns while they are first.
    var goesAcross: Bool { self == .week || self == .checkIns }
    /// Whether it can be kept on home whatever else there is. The day is always there, so its parts have no need.
    public var canBePinned: Bool { !isOfTheDay }
}

extension HouseFeature {
    /// What a tap does, on a tile kept on home with nothing in it yet.
    public var firstTap: String {
        switch self {
        case .meals: "Plan a dinner"
        case .shopping: "Add something to buy"
        case .bills: "Add a bill or renewal"
        case .money: "Read a bank statement"
        case .chores: "Set up stars"
        case .daysOut: "Find somewhere to go"
        case .collections: "Start a collection"
        case .gifts: "Add an idea"
        }
    }
}

/// What home draws, from the top of a column.
public enum HomeBlock: Hashable, Sendable, Identifiable {
    case part(HomePart)
    /// What Inglenook asks now and then, such as how a day out was. It follows the to-dos' place, and each
    /// has its own way to put it away.
    case asides
    /// Tiles with nothing drawn between them, side by side. One group has the heading, with All, and still
    /// does with no tile left, so everything stays in reach.
    case tiles(Int, [HomePart], headed: Bool)

    /// The same as tiles come and go, so a screen opened from one stays open.
    public var id: String {
        switch self {
        case .part(let part): "part-\(part.rawValue)"
        case .asides: "asides"
        case .tiles(let place, _, _): "tiles-\(place)"
        }
    }
}

/// Home in a wide window: what goes across, then the two columns. `right` is empty when one is enough.
public struct HomeColumns: Equatable, Sendable {
    public let across: [HomeBlock]
    public let left: [HomeBlock]
    public let right: [HomeBlock]
}

/// Which parts are on home, in what order, and which are kept there. A tile kept there shows when it is empty too, and
/// a card once it has something to say (`HomeDeck` has the rest).
///
/// Kept as names, so a part from a newer version keeps its place through an older one. A part this version
/// added since goes where it is in `HomePart`, after the part it follows there, and is shown.
public struct HomeLayout: Codable, Sendable, Equatable {
    /// Empty while the order is the one home starts with.
    private var order: [String]
    private var hidden: Set<String>
    private var pinned: Set<String>

    /// Home as it starts.
    public static let standard = HomeLayout()

    /// Said at the foot of Edit home.
    public static let alwaysShown = "These always show: the date, anything that couldn't be saved, a change waiting for your tap, an allergy warning, and a check-in that is asking now."

    /// The most to-dos listed on home.
    public static let mostToDos = 5

    public init() {
        order = []
        hidden = []
        pinned = []
    }

    enum CodingKeys: String, CodingKey { case order, hidden, pinned }

    /// A piece that can't be read is as home starts, and the rest is kept.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read(_ key: CodingKeys) -> [String] { ((try? c.decodeIfPresent([String].self, forKey: key)) ?? nil) ?? [] }
        self.init()
        hidden = Set(read(.hidden))
        pinned = Set(read(.pinned))
        keep(Self.complete(read(.order)))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(order, forKey: .order)
        // In one order, so the same home is always the same bytes.
        try c.encode(hidden.sorted(), forKey: .hidden)
        try c.encode(pinned.sorted(), forKey: .pinned)
    }

    // MARK: Reading

    /// Every part once, the hidden ones in their places.
    public var parts: [HomePart] { Self.complete(order).compactMap(HomePart.init(rawValue:)) }
    /// The parts on home, in order.
    public var shown: [HomePart] { parts.filter(isShown) }
    /// The parts taken off, in the order home starts with.
    public var removed: [HomePart] { HomePart.allCases.filter { !isShown($0) } }

    public func isShown(_ part: HomePart) -> Bool { !hidden.contains(part.rawValue) }
    /// Whether a part is always on home.
    public func isPinned(_ part: HomePart) -> Bool { part.canBePinned && pinned.contains(part.rawValue) }
    /// The parts kept on home, and those of them moved over today.
    public var kept: Set<HomePart> { Set(shown.filter(isPinned)) }
    public var keptAboveToday: Set<HomePart> { Set(shown.prefix(while: { $0 != .today }).filter(isPinned)) }

    /// The stored names, each once, with every part this version knows.
    private static func complete(_ stored: [String]) -> [String] {
        var seen = Set<String>()
        var names = stored.filter { seen.insert($0).inserted }
        let standard = HomePart.allCases.map(\.rawValue)
        for (index, name) in standard.enumerated() where !seen.contains(name) {
            // The one before it is there by now: each is put in, in turn.
            let after = index == 0 ? nil : names.firstIndex(of: standard[index - 1])
            names.insert(name, at: after.map { $0 + 1 } ?? 0)
        }
        return names
    }

    private mutating func keep(_ names: [String]) {
        order = names == HomePart.allCases.map(\.rawValue) ? [] : names
    }

    // MARK: Changing

    /// Moves parts among those on home, as a list's drag gives them: `destination` is counted before they
    /// are lifted out. A hidden part stays where it was, to come back to.
    /// - Parameter unseen: parts that are on home and weren't in the list, such as those not in use. They stay put too.
    public mutating func move(fromOffsets source: IndexSet, toOffset destination: Int, leaving unseen: Set<HomePart> = []) {
        let now = shown.filter { !unseen.contains($0) }
        let lifted = source.filter { now.indices.contains($0) }.map { now[$0] }
        guard !lifted.isEmpty else { return }
        let to = min(max(destination, 0), now.count)
        var next = now[..<to].filter { !lifted.contains($0) } + lifted + now[to...].filter { !lifted.contains($0) }
        let places = Set(now.map(\.rawValue))
        keep(Self.complete(order).map { places.contains($0) ? next.removeFirst().rawValue : $0 })
    }

    /// Moves a part on home to a place, from 0 at the top.
    public mutating func move(_ part: HomePart, to place: Int, leaving unseen: Set<HomePart> = []) {
        guard let from = shown.filter({ !unseen.contains($0) }).firstIndex(of: part) else { return }
        move(fromOffsets: IndexSet(integer: from), toOffset: place > from ? place + 1 : place, leaving: unseen)
    }

    /// Takes a part off home. It keeps its place, and whether it was kept when empty.
    public mutating func hide(_ part: HomePart) { hidden.insert(part.rawValue) }

    /// Puts it back where it was.
    public mutating func show(_ part: HomePart) { hidden.remove(part.rawValue) }

    /// Puts it back from More to add. An empty tile is kept on home, or adding it would show nothing.
    public mutating func add(_ part: HomePart, isEmpty: Bool) {
        show(part)
        if isEmpty, part.isTile { pin(part, true) }
    }

    /// Keeps a part on home.
    public mutating func pin(_ part: HomePart, _ on: Bool) {
        guard part.canBePinned else { return }
        if on { pinned.insert(part.rawValue) } else { pinned.remove(part.rawValue) }
    }

    // MARK: Drawing

    /// The parts home draws now: those on it with something to show, the tiles kept there, and while no
    /// tile has anything in it, four to start with.
    /// - Parameters:
    ///   - something: every part with something to show, on home or not.
    ///   - use: what this person has a hand with. The rest is out of sight, but for what they pinned themselves.
    public func drawn(with something: Set<HomePart>, using use: WhatIUse = .everything) -> Set<HomePart> {
        let isNew = !something.contains(where: \.isTile)
        // Whoever has said what they want starts with a tile for each of those, and nobody else's four.
        let usual: [HomePart] = use.chosen == nil ? [.meals, .shopping, .bills, .chores] : HomePart.allCases.filter(\.isTile)
        let starters = isNew ? usual : []
        return Set(shown.filter { something.contains($0) || ($0.isTile && isPinned($0)) || starters.contains($0) }
            .filter { isPinned($0) || use.uses(anyOf: $0.areas) })
    }

    /// The to-dos with a row on home. A change waiting on any other goes to the top, never out of sight.
    public func toDoRows(_ toDos: [FamilyReminder]) -> [FamilyReminder] {
        isShown(.toDos) ? Array(toDos.prefix(Self.mostToDos)) : []
    }

    /// Home in one column.
    /// - Parameter drawn: from `drawn(with:)`.
    public func blocks(drawn: Set<HomePart>) -> [HomeBlock] { Self.blocks(of: parts, on: shown, drawn: drawn) }

    /// Home in two. The week and check-ins go across while they are first. Below them the calendar's parts are
    /// one column and everything else is the other, each in the order chosen, and the column of whichever part
    /// comes first is on the left. So a part never changes column because another came or went.
    /// With only one of the two on home, it is one column.
    public func columns(drawn: Set<HomePart>) -> HomeColumns {
        let across = Array(shown.prefix(while: \.goesAcross))
        let below = shown.dropFirst(across.count)
        let rest = parts.filter { !across.contains($0) }
        func blocks(_ parts: [HomePart]) -> [HomeBlock] { Self.blocks(of: parts, on: shown, drawn: drawn) }
        let top = across.map(HomeBlock.part)
        guard below.contains(where: \.isOfTheDay), below.contains(where: { !$0.isOfTheDay }) else {
            return HomeColumns(across: top, left: blocks(rest), right: [])
        }
        let day = blocks(rest.filter(\.isOfTheDay)), others = blocks(rest.filter { !$0.isOfTheDay })
        let dayFirst = below.first?.isOfTheDay == true
        return HomeColumns(across: top, left: dayFirst ? day : others, right: dayFirst ? others : day)
    }

    /// - Parameter parts: a column's parts in order, the hidden ones too: a heading or a question may be placed by one.
    private static func blocks(of parts: [HomePart], on shown: [HomePart], drawn: Set<HomePart>) -> [HomeBlock] {
        let shown = Set(shown)
        var out: [HomeBlock] = [], run: [HomePart] = [], after: [HomeBlock] = []
        var runs: [(place: Int, tiles: [HomePart])] = []
        var firstTile: Int?

        func endRun() {
            if !run.isEmpty {
                runs.append((out.count, run))
                out.append(.tiles(runs.count - 1, run, headed: false))
            }
            out += after
            run = []
            after = []
        }
        for part in parts {
            if part.isTile {
                if firstTile == nil { firstTile = out.count }
                if drawn.contains(part) { run.append(part) }
                continue
            }
            if shown.contains(part) {
                // One with nothing to show doesn't part two tiles.
                if drawn.contains(part) { endRun() }
                if run.isEmpty { out.append(.part(part)) } else { after.append(.part(part)) }
            }
            if part == .toDos {
                if run.isEmpty { out.append(.asides) } else { after.append(.asides) }
            }
        }
        endRun()

        guard let firstTile else { return out }
        // Over the biggest group, or the lower of two the same: a tile moved up by itself leaves the
        // heading with the rest.
        if let headed = runs.indices.max(by: { (runs[$0].tiles.count, $0) < (runs[$1].tiles.count, $1) }) {
            out[runs[headed].place] = .tiles(headed, runs[headed].tiles, headed: true)
        } else {
            out.insert(.tiles(0, [], headed: true), at: firstTile)
        }
        return out
    }

    /// What Settings, What Inglenook knows says of it. Empty for home as it starts.
    public var listings: [String] {
        var lines: [String] = []
        func names(_ parts: [HomePart]) -> String { parts.map(\.title).joined(separator: ", ") }
        if !order.isEmpty { lines.append("The order: \(names(shown))") }
        if !removed.isEmpty { lines.append("Not on home: \(names(removed))") }
        let kept = shown.filter(isPinned)
        if !kept.isEmpty { lines.append("Always on home: \(names(kept))") }
        return lines
    }
}

// MARK: What shows whatever is hidden

extension CheckInLog {
    /// Whether a check-in is asking now: its first ask has come, its last hasn't gone, and it has had no
    /// answer or the time it was put off to has passed.
    /// - Parameter lastEventEnd: when today's last timed event ends, for one that waits for it.
    public func isAsking(_ checkIn: CheckIn, lastEventEnd: Date?, now: Date, calendar: Calendar) -> Bool {
        guard case .waiting(let later) = state(of: checkIn, on: now, now: now, calendar: calendar),
              let first = checkIn.firstAsk(on: now, lastEventEnd: lastEventEnd, calendar: calendar) else { return false }
        return now >= first && later.map { now >= $0 } ?? true
    }
}

extension VisitPlan {
    /// They have an allergy, or a dish planned while they are here may hold what they can't have.
    public var hasAllergyWarning: Bool { visitor.allergyLine != nil || !serious.isEmpty }
}
