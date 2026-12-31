import Foundation

/// What Home shows now, and what waits under "more".
public struct HomeDeck: Sendable, Equatable {
    public let moment: HomeMoment
    /// What goes over the day: what must be seen, is for today and is still ahead, such as a clash this afternoon.
    public let first: [HomeCardID]
    /// The few cards under the day. What must be seen on another day is the first of them.
    public let cards: [HomeCardID]
    /// Under "more", the most useful first.
    public let rest: [HomeCardID]
    /// Dealt with while Home was on screen. Each keeps its place, so that what comes of a tap can be said there and
    /// nothing jumps into the gap.
    public let answered: Set<HomeCardID>
    /// Something under "more" could be done, though not now.
    public let somethingWaits: Bool
    /// What is there whatever anyone does, over the day or under it, so there is nothing to learn from its being seen.
    public let must: Set<HomeCardID>

    public var shown: [HomeCardID] { first + cards }

    /// How many things the line at the foot offers.
    public var moreCount: Int { rest.count { !answered.contains($0) } }

    public static func moreLine(_ count: Int) -> String {
        count == 1 ? "1 more when you want it" : "\(count) more when you want them"
    }

    /// The same without what was put away since. That wasn't dealt with, so it keeps no place.
    public func keeping(_ isOnHome: (HomeCardID) -> Bool) -> HomeDeck {
        HomeDeck(moment: moment, first: first.filter(isOnHome), cards: cards.filter(isOnHome), rest: rest.filter(isOnHome),
                 answered: answered.filter(isOnHome), somethingWaits: somethingWaits, must: must.filter(isOnHome))
    }
}

/// Which way a card leans at one part of the week, learned from what is opened (`HomeHabits`).
public enum HomeLean: String, Codable, Sendable, CaseIterable, Hashable {
    case forward, back
}

/// Judges what is worth a place on Home. The one place that decides it.
///
/// The day comes first. Only what must be seen, is for today and is still ahead goes over it. Under it the order is
/// fixed: anything else that must be seen, then what was done while the person was away, then what they chose always to
/// show, then what to act on before leaving, today, tomorrow and any time, and in each of those what is due, then what
/// needs a decision, then what is only useful now. What was chosen for a card, and what Home has learned about it, only choose between cards that are
/// the same in all of that. So nothing learned can go over something due, and nothing that must be seen can be pushed
/// down. A few at most come forward, and nothing that can wait does unless it was asked for, so a quiet day is a short
/// screen. Once the phone has gone quiet only what must be seen about today or tomorrow is there.
public enum HomeJudge {
    /// Something waiting longer than this goes behind anything newer.
    static let staleAfter: TimeInterval = 48 * 3_600

    /// - Parameters:
    ///   - all: everything Home could say, in Home's own order.
    ///   - choices: what the person chose for each.
    ///   - leans: what Home has learned for this part of the week.
    ///   - said: what the day itself says already.
    ///   - taken: places used by what isn't a card: a save that failed, or a change waiting for a tap.
    ///   - last: how Home stood a moment ago, while it is on screen.
    public static func choose(_ all: [HomeCard], choices: HomeLayout = .standard, leans: [HomeCardID: HomeLean] = [:], said: Set<String> = [],
                              taken: Int = 0, moment: HomeMoment, now: Date, after last: HomeDeck? = nil) -> HomeDeck {
        let live = all.filter { card in
            (card.until.map { $0 > now } ?? true) && (card.mustShow || choices.choice(for: card.id) != .never)
        }
        func weight(_ card: HomeCard) -> Int { Self.weight(choices.choice(for: card.id), leans[card.id]) }
        let ranked = live.enumerated().sorted { one, other in
            rank(one.element, weight(one.element), one.offset, now) < rank(other.element, weight(other.element), other.offset, now)
        }.map(\.element)
        func isKept(_ card: HomeCard) -> Bool { !card.mustShow && choices.choice(for: card.id) == .always }

        // Each thing once: what must be seen says it first, then what was asked for, then the most useful.
        // Once it is quiet, only what is about today or tomorrow has to be seen. The rest is there in the morning.
        let must = ranked.filter { $0.mustShow && (moment != .quiet || $0.when != .anytime) }, kept = ranked.filter(isKept)
        let others = ranked.filter { !$0.mustShow && !isKept($0) }
        var said = said, repeated = Set<HomeCardID>()
        for card in must + kept + others {
            if !card.mustShow, !card.says.isEmpty, card.says.isSubset(of: said) { repeated.insert(card.id) } else { said.formUnion(card.says) }
        }

        let last = last?.moment == moment ? last : nil
        let here = Set(live.map(\.id))
        func gone(_ ids: [HomeCardID]) -> [HomeCardID] { ids.filter { !here.contains($0) } }
        let dealtWith = gone(last?.shown ?? [])

        let keptNow = moment == .quiet ? [] : kept.filter { !repeated.contains($0.id) }
        let room = max(0, moment.most - taken - must.count - keptNow.count - dealtWith.count)
        let chosen = others.filter { card in
            !repeated.contains(card.id) && isWorthAPlace(card, choices.choice(for: card.id), leans[card.id], moment)
        }.prefix(room)

        let over = must.filter { $0.goesOverTheDay(now: now) }, under = must.filter { !$0.goesOverTheDay(now: now) }
        let leading = chosen.filter(\.leads), following = chosen.filter { !$0.leads }
        let first = putBack(dealtWith, from: last?.first ?? [], into: over.map(\.id))
        let cards = putBack(dealtWith, from: last?.cards ?? [], into: (under + leading + keptNow + following).map(\.id))
        let shown = Set(first + cards)
        let waiting = ranked.filter { !shown.contains($0.id) && !repeated.contains($0.id) }
        let goneFromRest = gone(last?.rest ?? []).filter { !shown.contains($0) }
        return HomeDeck(moment: moment, first: first, cards: cards, rest: putBack(goneFromRest, from: last?.rest ?? [], into: waiting.map(\.id)),
                        answered: Set(dealtWith + goneFromRest),
                        somethingWaits: waiting.contains { $0.kind == .due || $0.kind == .decision || ($0.id == .part(.toDos) && $0.since != nil) },
                        must: Set(must.map(\.id)))
    }

    /// Nothing that can wait, unless it was asked for or is opened at this time most weeks. In the evening, only what is
    /// about tonight or tomorrow, or needs a decision: there is time for one then.
    private static func isWorthAPlace(_ card: HomeCard, _ choice: HomeChoice?, _ lean: HomeLean?, _ moment: HomeMoment) -> Bool {
        switch choice {
        case .more: return true
        case .less: return card.kind == .due
        case .always, .never, nil: break
        }
        switch lean {
        case .forward: return true
        case .back: return card.kind == .due
        case nil: break
        }
        guard card.kind != .canWait else { return false }
        return moment != .evening || card.when != .anytime || card.kind == .decision
    }

    /// What was dealt with, where it was.
    private static func putBack(_ ids: [HomeCardID], from before: [HomeCardID], into now: [HomeCardID]) -> [HomeCardID] {
        var out = now
        for (place, id) in before.enumerated() where ids.contains(id) && !out.contains(id) { out.insert(id, at: min(place, out.count)) }
        return out
    }

    /// The person's own choice counts for more than anything learned.
    private static func weight(_ choice: HomeChoice?, _ lean: HomeLean?) -> Int {
        switch choice {
        case .more: return -2
        case .less: return 2
        case .always, .never: return 0
        case nil: break
        }
        switch lean {
        case .forward: return -1
        case .back: return 1
        case nil: return 0
        }
    }

    private struct Rank: Comparable {
        let parts: [Double]
        static func < (one: Rank, other: Rank) -> Bool { one.parts.lexicographicallyPrecedes(other.parts) }
    }

    /// What leads, then when it helps, then its kind, then what was chosen or learned. Something that has waited for days goes
    /// behind, and a time already past counts for nothing. Last, Home's own order.
    private static func rank(_ card: HomeCard, _ weight: Int, _ place: Int, _ now: Date) -> Rank {
        let isStale = card.since.map { now.timeIntervalSince($0) > staleAfter } ?? false
        let left = card.by.map { $0.timeIntervalSince(now) } ?? 0
        let by = left > 0 ? left : Double.greatestFiniteMagnitude
        return Rank(parts: [card.leads ? 0 : 1, Double(card.when.rawValue), Double(card.kind.rawValue), Double(weight), isStale ? 1 : 0, by, Double(place)])
    }

    // MARK: Why

    /// Why a card is there, in a sentence or two: what it is about, and what was chosen or learned.
    /// - Parameter learned: from `HomeHabits.why`, where something was.
    public static func why(_ card: HomeCard, choice: HomeChoice?, learned: String? = nil) -> String {
        if card.mustShow { return card.reason + " Things like this always come first." }
        switch choice {
        case .always: return "You chose always to show it."
        case .more: return card.reason + " You asked for more of this."
        case .less: return card.reason + " You asked for less of this, so it only comes forward when something is due."
        case .never, nil: return [card.reason, learned].compactMap { $0 }.joined(separator: " ")
        }
    }
}
