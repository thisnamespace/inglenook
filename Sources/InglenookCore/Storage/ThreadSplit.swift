import Foundation

// One long conversation, made of questions from different days, as separate ones (Michael, 30 Dec 2026).
// Before then a question carried on in whatever was open, so an old thread can hold weeks of them. Offered
// once, never done by itself: every turn is kept, each part is a past conversation of its own, and they can
// be joined again.

/// Which conversation a part was split from, and its place in it.
public struct SplitMark: Codable, Sendable, Equatable {
    /// The conversation it was, whose id comes back when they are joined.
    public var whole: UUID
    public var place: Int
    /// When it was split.
    public var at: Date

    public init(whole: UUID, place: Int, at: Date) {
        self.whole = whole
        self.place = place
        self.at = at
    }
}

public enum ThreadSplit {
    /// Longer than this between two questions, and they are two conversations.
    public static let gap: TimeInterval = 3 * 60 * 60

    /// When each turn was asked, or nil where that can't be told. A turn kept before turns had a time of their
    /// own is given its line's in the Sent log: the newest turns take the newest lines, for the same brain
    /// and the same kind of question. One answered on the device sent nothing, so it has none.
    static func times(of turns: [KeptExchange], touchedAt: Date, sends: [EgressRecord]) -> [Date?] {
        let lines = sends.filter { $0.outcome == .answered && $0.tallies == nil }.sorted { $0.date > $1.date }
        var times = turns.map(\.at)
        var latest = touchedAt.addingTimeInterval(60)
        var next = 0
        for index in turns.indices.reversed() {
            if let at = times[index] {
                latest = min(latest, at)
                continue
            }
            let turn = turns[index]
            guard let host = turn.sentTo, !turn.pasted else { continue }
            guard let found = lines.indices.first(where: { place in
                let line = lines[place]
                return place >= next && line.date <= latest && line.host == host
                    && (line.purpose == turn.feature.purpose || line.purpose.hasPrefix(WebSearch.purpose))
            }) else { continue }
            times[index] = lines[found].date
            latest = lines[found].date
            next = found + 1
            // One question may search the web more than once.
            while next < lines.count, lines[found].purpose.hasPrefix(WebSearch.purpose),
                  lines[next].purpose.hasPrefix(WebSearch.purpose), latest.timeIntervalSince(lines[next].date) < 60 { next += 1 }
        }
        return times
    }

    /// Where each part after the first begins. A turn with no time of its own goes with the one after it.
    static func cuts(_ times: [Date?]) -> [Int] {
        var cuts: [Int] = []
        var last: (place: Int, at: Date)?
        for (place, time) in times.enumerated() {
            guard let time else { continue }
            if let last, time.timeIntervalSince(last.at) > gap { cuts.append(last.place + 1) }
            last = (place, time)
        }
        return cuts
    }

    /// The parts, oldest first, each as a thread of its own with the time of its last question. One, the
    /// thread as it is, when there is nothing to split.
    public static func parts(of thread: KeptThread, sends: [EgressRecord]) -> [KeptThread] {
        let times = times(of: thread.exchanges, touchedAt: thread.touchedAt, sends: sends)
        let cuts = cuts(times)
        guard !cuts.isEmpty else { return [thread] }
        let starts = [0] + cuts
        let ends = cuts + [thread.exchanges.count]
        let said = turns(of: thread, in: starts)
        return starts.indices.map { index in
            let range = starts[index]..<ends[index]
            var part = thread
            part.exchanges = range.map { place in
                var turn = thread.exchanges[place]
                turn.at = times[place]
                return turn
            }
            part.conversation = thread.conversation.taking(said[index])
            part.pending = []
            part.handedOver = nil
            // The last part was touched when the whole was.
            if index < starts.count - 1 { part.touchedAt = times[range].compactMap { $0 }.max() ?? thread.touchedAt }
            return part
        }
    }

    /// Which of the turns a brain may be sent belong to each part, matched by the answer, from the newest.
    /// One that matches none stays with the turn after it, so none is lost.
    private static func turns(of thread: KeptThread, in starts: [Int]) -> [[Int]] {
        let said = thread.conversation.turns
        var parts = Array(repeating: [Int](), count: starts.count)
        var before = thread.exchanges.count
        var part = starts.count - 1
        var place = said.count - 1
        while place >= 0 {
            let isAnswer = said[place].role == .assistant
            if isAnswer, let turn = thread.exchanges.indices.prefix(before).last(where: { thread.exchanges[$0].reply == said[place].text }) {
                before = turn
                part = starts.lastIndex { $0 <= turn } ?? 0
            }
            parts[part].insert(place, at: 0)
            // Its question goes with it.
            if isAnswer, place > 0, said[place - 1].role == .user {
                place -= 1
                parts[part].insert(place, at: 0)
            }
            place -= 1
        }
        return parts
    }

    /// How many conversations a thread would make. One for a thread whose turns all have a time of their own:
    /// it was made since a new conversation starts by itself, so its gaps were somebody's choice.
    public static func count(_ thread: KeptThread, sends: [EgressRecord]) -> Int {
        guard thread.exchanges.contains(where: { $0.at == nil }) else { return 1 }
        return cuts(times(of: thread.exchanges, touchedAt: thread.touchedAt, sends: sends)).count + 1
    }
}

extension ConversationShelf {
    /// The past conversation worth offering to split, and into how many. Nil once it has been offered.
    public func worthSplitting(sends: [EgressRecord]) -> (id: UUID, parts: Int)? {
        guard !splitAsked else { return nil }
        return listed(on: .mine).map { (id: $0.id, parts: ThreadSplit.count($0.thread, sends: sends)) }
            .filter { $0.parts > 1 }.max { $0.parts < $1.parts }
    }

    /// Puts a past conversation's parts on the list in its place. Every turn is kept. Returns how many there are,
    /// or nil when there was nothing to split.
    @discardableResult
    public mutating func split(_ id: UUID, sends: [EgressRecord], now: Date) -> Int? {
        guard let index = all.firstIndex(where: { $0.id == id && $0.deletedAt == nil && $0.family == nil }), id != openID else { return nil }
        let whole = all[index]
        let parts = ThreadSplit.parts(of: whole.thread, sends: sends)
        guard parts.count > 1 else { return nil }
        all.remove(at: index)
        for (place, thread) in parts.enumerated() {
            var part = PastConversation(thread: thread, pinned: whole.pinned)
            part.keepAsked = whole.keepAsked
            part.split = SplitMark(whole: id, place: place, at: now)
            all.append(part)
        }
        return parts.count
    }

    /// How many parts of the same conversation as this one are still on the list, itself included.
    public func partsLeft(with id: UUID) -> Int {
        guard let whole = conversation(id)?.split?.whole else { return 0 }
        return all.filter { $0.split?.whole == whole && $0.deletedAt == nil && $0.family == nil }.count
    }

    /// Undoes a split: the parts still on the list, with anything said in them since, as one conversation again.
    /// - Parameter mask: the family's names now, for the labels it is kept with.
    @discardableResult
    public mutating func joinAgain(_ whole: UUID, mask: NameMask, now: Date) -> Bool {
        let parts = all.filter { $0.split?.whole == whole && $0.deletedAt == nil && $0.family == nil }
            .sorted { ($0.split?.place ?? 0) < ($1.split?.place ?? 0) }
        guard parts.count > 1, !parts.contains(where: { $0.id == openID }) else { return false }
        // Each part's labels were set when it was kept, so the names go back first.
        let named = parts.map { $0.thread.named() }
        let thread = KeptThread(touchedAt: named.map(\.touchedAt).max() ?? now,
                                conversation: Conversation.joining(named.map(\.conversation)),
                                exchanges: named.flatMap(\.exchanges), sawOthers: named.contains(where: \.sawOthers))
        var joined = PastConversation(id: whole, thread: thread.labelled(with: mask), pinned: parts.contains(where: \.pinned))
        joined.keepAsked = parts.contains(where: \.keepAsked)
        // Used now, so its time doesn't run out as the parts become one.
        joined.openedAt = now
        let ids = Set(parts.map(\.id))
        all.removeAll { ids.contains($0.id) }
        all.append(joined)
        return true
    }
}
