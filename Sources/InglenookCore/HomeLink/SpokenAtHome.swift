import Foundation

// What was asked aloud at home, for the adults to look back on (Michael's decision, 26 Dec 2026). Words only, never sound.
// The home decides what may be kept at all, only from rooms an administrator picked and never a child's, and seals each to
// each adult's phone as it is asked. This phone collects them, keeps them in the vault for as long as was chosen, and only
// then tells the home it has them.
//
// It is off until switched on. It is listed in Settings, Privacy, What Inglenook knows, with Clear, and goes with the link. No brain
// is told a word of it and nothing is learned from it.

/// How long what was asked aloud is kept.
public enum SpokenKeep: String, Codable, Sendable, CaseIterable, Identifiable {
    case day, week, month

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .day: "1 day"
        case .week: "1 week"
        case .month: "30 days"
        }
    }

    var seconds: TimeInterval {
        switch self {
        case .day: 86_400
        case .week: 7 * 86_400
        case .month: 30 * 86_400
        }
    }
}

public struct SpokenAtHome: Codable, Sendable, Equatable {
    public struct Line: Codable, Sendable, Equatable, Identifiable {
        public var id: String
        public var at: Date
        public var room: String
        public var question: String
        public var answer: String
    }

    static let most = 1_000, mostOwed = 600

    public private(set) var isOn = false
    public private(set) var keep = SpokenKeep.month
    /// Oldest first.
    public private(set) var lines: [Line] = []
    /// Collected and written down here, and the home not told yet. Kept across a lock, or an answer lost on the way would
    /// lose the words or bring them twice.
    private(set) var got: [String] = []
    /// Dropped here because someone at home said to forget it, and the home not told yet.
    private(set) var forgot: [String] = []

    public init() {}

    enum CodingKeys: String, CodingKey { case isOn, keep, lines, got, forgot }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        isOn = (try? c.decodeIfPresent(Bool.self, forKey: .isOn)) ?? false
        // A time this build can't read is taken as the shortest.
        keep = c.contains(.keep) ? (try? c.decode(SpokenKeep.self, forKey: .keep)) ?? .day : .month
        lines = ((try? c.decodeIfPresent([Lenient<Line>].self, forKey: .lines)) ?? []).compactMap(\.value)
        got = (try? c.decodeIfPresent([String].self, forKey: .got)) ?? []
        forgot = (try? c.decodeIfPresent([String].self, forKey: .forgot)) ?? []
    }

    // MARK: Choosing

    /// Switched off, nothing more is collected and what was kept is deleted.
    public mutating func setOn(_ on: Bool) {
        isOn = on
        if !on { lines = [] }
    }

    public mutating func setKeep(_ keep: SpokenKeep, now: Date) {
        self.keep = keep
        purge(now: now)
    }

    public mutating func delete(_ id: Line.ID) { lines.removeAll { $0.id == id } }

    public mutating func clear() { lines = [] }

    /// Drops what has had its time.
    public mutating func purge(now: Date) { lines = left(now: now) }

    private func left(now: Date) -> [Line] { lines.filter { now.timeIntervalSince($0.at) < keep.seconds } }

    /// How many a shorter time would delete, to say before it is chosen.
    public func wouldGo(keeping keep: SpokenKeep, now: Date) -> Int { lines.filter { now.timeIntervalSince($0.at) >= keep.seconds }.count }

    // MARK: Looking back

    public var rooms: [String] { Array(Set(lines.map(\.room))).sorted() }

    /// One day's, newest first, for a screen by time. Nil for every room.
    public struct Day: Sendable, Equatable, Identifiable {
        public var day: Date
        public var lines: [Line]
        public var id: Date { day }
    }

    public func days(in room: String?, now: Date, calendar: Calendar) -> [Day] {
        let shown = left(now: now).filter { room == nil || $0.room == room }
        return Dictionary(grouping: shown) { calendar.startOfDay(for: $0.at) }
            .map { Day(day: $0.key, lines: $0.value.sorted { ($0.at, $0.id) > ($1.at, $1.id) }) }
            .sorted { $0.day > $1.day }
    }

    // MARK: Collecting

    struct Ask: Codable, Sendable, Equatable {
        var got: [String]
        var forgot: [String]
    }

    struct Sealed: Decodable, Sendable {
        var id: String
        var at: String
        var box: String
    }

    struct Answer: Decodable, Sendable {
        var spoken: [Sealed]
        var more: Bool
        var forget: [String]

        enum CodingKeys: String, CodingKey { case spoken, more, forget }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            spoken = try c.decode([Lenient<Sealed>].self, forKey: .spoken).compactMap(\.value)
            more = (try? c.decodeIfPresent(Bool.self, forKey: .more)) ?? false
            forget = (try? c.decodeIfPresent([String].self, forKey: .forget)) ?? []
        }
    }

    private struct Words: Decodable {
        var room: String
        var question: String
        var answer: String
    }

    /// The next message, saying what has been written down since the last. Whoever sends it saves the vault first: the home
    /// deletes its copies on the strength of it.
    public func next() -> SpokenErrand { SpokenErrand(ask: Ask(got: Array(got.prefix(Self.mostOwed)), forgot: Array(forgot.prefix(Self.mostOwed)))) }

    /// Takes in the home's answer. True when there is more to ask for, or something to tell it.
    public mutating func take(_ plain: Data, to errand: SpokenErrand, phone: String, keys: HomeLinkKeys, now: Date) throws -> Bool {
        let answer = try HomeLinkAnswer.read(Answer.self, from: plain)
        // It has heard about these.
        got.removeAll { errand.ask.got.contains($0) }
        forgot.removeAll { errand.ask.forgot.contains($0) }
        for one in answer.spoken where !got.contains(one.id) {
            if lines.contains(where: { $0.id == one.id }) {
                got.append(one.id)
                continue
            }
            // One that can't be opened isn't said to have been got.
            guard let at = HomeLink.date(one.at), let opened = try? HomeLinkSeal.openSaid(one.box, id: one.id, at: one.at, phone: phone, with: keys),
                  let words = try? JSONDecoder().decode(Words.self, from: opened) else { continue }
            got.append(one.id)
            let question = HomeLinkText.line(words.question, most: 300)
            // A clock at home that is ahead mustn't keep one for longer.
            let line = Line(id: one.id, at: min(at, now), room: HomeLinkText.line(words.room, most: 40), question: question, answer: Self.tidy(words.answer))
            if isOn, !question.isEmpty, now.timeIntervalSince(line.at) < keep.seconds { lines.append(line) }
        }
        for id in answer.forget {
            lines.removeAll { $0.id == id }
            if !forgot.contains(id) { forgot.append(id) }
        }
        lines.sort { ($0.at, $0.id) < ($1.at, $1.id) }
        lines = Array(left(now: now).suffix(Self.most))
        return !got.isEmpty || !forgot.isEmpty || (answer.more && !errand.ask.got.isEmpty)
    }

    private static func tidy(_ answer: String) -> String {
        String(answer.trimmingCharacters(in: .whitespacesAndNewlines).prefix(2_000))
    }
}

/// One `spoken` message on its way.
public struct SpokenErrand: Sendable, Equatable {
    let ask: SpokenAtHome.Ask

    public func plain() throws -> Data { try HomeLink.json().encode(ask) }
}
