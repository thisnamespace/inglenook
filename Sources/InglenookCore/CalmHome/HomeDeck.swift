import Foundation

/// What Home shows now, and what waits under "more". The one place that decides it.
///
/// The day itself is always there. Beside it go two things at most, or one in the evening: first anything that always
/// shows (`HomeCard.mustShow`), then what was pinned in Edit home, then whatever helps most. That is something to act on
/// before leaving, then today, then tomorrow. What always shows and what was pinned take up places, and are never
/// left out for want of one. Nothing that can wait is ever put forward, so a quiet day is a short screen.
public struct HomeDeck: Sendable, Equatable {
    public let moment: HomeMoment
    /// The calendar's parts, in the person's own order.
    public let day: [HomePart]
    /// What goes over the day: what always shows, what to do before leaving, and what was pinned above today.
    public let above: [HomeCardID]
    public let below: [HomeCardID]
    /// Under "more", in Home's own order.
    public let rest: [HomeCardID]
    /// What another card says already. A tile is still a way in, so it stays under "more" with nothing beside its name.
    public let repeated: Set<HomeCardID>
    /// Dealt with while Home was on screen. Each keeps its place, so that what comes of a tap can be said there and
    /// nothing jumps into the gap.
    public let answered: Set<HomeCardID>
    /// Something under "more" could be done, though not now.
    public let somethingWaits: Bool
    /// Around the house is under "more" too, with its tiles or with only its way to all of them.
    public let hasTiles: Bool

    public var shown: [HomeCardID] { above + below }

    /// How many things the line at the foot offers. The tiles are one: Around the house.
    public var moreCount: Int { rest.count { !$0.isTile && !answered.contains($0) } + (hasTiles ? 1 : 0) }

    public static func moreLine(_ count: Int, moment: HomeMoment) -> String {
        if moment == .quiet { return "The rest of Home" }
        return count == 1 ? "1 more when you want it" : "\(count) more when you want them"
    }

    /// Something waiting longer than this goes behind anything newer.
    static let staleAfter: TimeInterval = 48 * 3_600

    /// - Parameters:
    ///   - cards: everything Home could say, in Home's own order, without the calendar's parts.
    ///   - day: the calendar's parts that are on Home, in order.
    ///   - pinned: the parts kept on Home whatever else there is.
    ///   - pinnedAbove: the ones the person moved over today.
    ///   - said: what the day itself says already.
    ///   - taken: places used by what isn't a card: a save that failed, or a change waiting for a tap.
    ///   - hasTiles: this person has a hand with something Around the house.
    ///   - last: how Home stood a moment ago, while it is on screen.
    public static func arrange(_ cards: [HomeCard], day: [HomePart], pinned: Set<HomePart> = [], pinnedAbove: Set<HomePart> = [],
                               said: Set<String> = [], taken: Int = 0, hasTiles: Bool = true, moment: HomeMoment, now: Date,
                               after last: HomeDeck? = nil) -> HomeDeck {
        let live = cards.filter { card in card.until.map { $0 > now } ?? true }
        let ranked = live.enumerated().sorted { one, other in
            rank(one.element, one.offset, now) < rank(other.element, other.offset, now)
        }.map(\.element)
        func isPinned(_ card: HomeCard) -> Bool { card.id.homePart.map { pinned.contains($0) } ?? false }

        // Each thing once: what always shows says it first, then what was pinned, then the most useful.
        let must = ranked.filter(\.mustShow)
        let kept = live.filter { !$0.mustShow && isPinned($0) }
        let others = ranked.filter { !$0.mustShow && !isPinned($0) }
        var said = said, repeated = Set<HomeCardID>()
        for card in must + kept + others {
            if !card.mustShow, !card.says.isEmpty, card.says.isSubset(of: said) { repeated.insert(card.id) } else { said.formUnion(card.says) }
        }

        let last = last?.moment == moment ? last : nil
        let here = Set(cards.map(\.id))
        // A tile has nothing to say once it is empty, so it goes.
        func gone(_ ids: [HomeCardID]) -> [HomeCardID] { ids.filter { !here.contains($0) && !isOfTheDay($0) && !$0.isTile } }
        let dealtWith = gone(last?.shown ?? [])

        let keptNow = moment == .quiet ? [] : kept
        let room = max(0, moment.most - taken - must.count - keptNow.count - dealtWith.count)
        let chosen = others.filter { !repeated.contains($0.id) && isWorthAPlace($0, moment) }.prefix(room)

        var above = must.map(\.id) + chosen.filter { $0.when == .beforeLeaving }.map(\.id)
        var below = chosen.filter { $0.when != .beforeLeaving }.map(\.id)
        for card in keptNow {
            if let part = card.id.homePart, pinnedAbove.contains(part) { above.append(card.id) } else { below.append(card.id) }
        }
        above = putBack(dealtWith, from: last?.above ?? [], into: above)
        below = putBack(dealtWith, from: last?.below ?? [], into: below)

        let inPlace = moment == .quiet ? [] : day.filter { moment == .day || $0 != .week }
        let shown = Set(above + below)
        let waiting = live.filter { !shown.contains($0.id) && (!repeated.contains($0.id) || $0.id.isTile) }
        let goneFromRest = gone(last?.rest ?? []).filter { !shown.contains($0) }
        let outOfPlace = day.filter { !inPlace.contains($0) }.map { HomeCardID.part($0) }
        let rest = putBack(goneFromRest, from: last?.rest ?? [], into: outOfPlace + waiting.map(\.id))
        return HomeDeck(moment: moment, day: inPlace, above: above, below: below, rest: rest, repeated: repeated,
                        answered: Set(dealtWith + goneFromRest),
                        somethingWaits: waiting.contains { $0.kind == .needsYouToday || ($0.id == .part(.toDos) && $0.since != nil) }, hasTiles: hasTiles)
    }

    /// The same without what was taken off Home or put out of sight since. That wasn't dealt with, so it keeps no place.
    public func keeping(_ isOnHome: (HomeCardID) -> Bool) -> HomeDeck {
        HomeDeck(moment: moment, day: day, above: above.filter(isOnHome), below: below.filter(isOnHome), rest: rest.filter(isOnHome),
                 repeated: repeated, answered: answered.filter(isOnHome), somethingWaits: somethingWaits, hasTiles: hasTiles)
    }

    /// Nothing that can wait. In the evening, only what is about tonight or tomorrow.
    private static func isWorthAPlace(_ card: HomeCard, _ moment: HomeMoment) -> Bool {
        guard card.kind != .canWait else { return false }
        return moment != .evening || card.when != .anytime
    }

    private static func isOfTheDay(_ id: HomeCardID) -> Bool { id.homePart?.isOfTheDay ?? false }

    /// What was dealt with, where it was.
    private static func putBack(_ ids: [HomeCardID], from before: [HomeCardID], into now: [HomeCardID]) -> [HomeCardID] {
        var out = now
        for (place, id) in before.enumerated() where ids.contains(id) && !out.contains(id) { out.insert(id, at: min(place, out.count)) }
        return out
    }

    /// First what to act on before leaving, then today, then tomorrow, then the rest. Then by kind. Something that has
    /// waited for days goes behind, and a time already past counts for nothing. Last, Home's own order.
    private static func rank(_ card: HomeCard, _ place: Int, _ now: Date) -> (Int, Int, Int, Double, Int) {
        let isStale = card.since.map { now.timeIntervalSince($0) > staleAfter } ?? false
        let by = card.by.map { $0 > now ? $0.timeIntervalSince(now) : .greatestFiniteMagnitude } ?? .greatestFiniteMagnitude
        return (card.when.rawValue, card.kind.rawValue, isStale ? 1 : 0, by, place)
    }
}

extension TodaySummary {
    /// The line under the date, less what a card on show says already.
    public static func unsaid(_ parts: [Part], beside shown: Set<HomeCardID>) -> [Part] {
        parts.filter { part in
            switch part.target {
            case .meals: !shown.contains(.part(.meals))
            case .bills: !shown.contains(.part(.bills))
            case .overdue, .due: !shown.contains(.part(.toDos))
            case .events, .event: true
            }
        }
    }
}
