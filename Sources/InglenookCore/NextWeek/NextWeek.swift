import Foundation

// One question a week, to each adult who switches it on (agreed by Michael, 30 Dec 2026): "What would make next
// week easier?" It is asked on the evening they choose, on Home when they next open it, and once the week after
// whether what they said helped. Plain code, and it works with no AI.
//
// It keeps one answer at a time, for as long as it takes to ask that, and nothing of whether it did: no score, no
// chart, no mood, no run of weeks, and nothing about the other adult.

public struct NextWeekAnswer: Codable, Sendable, Hashable {
    public static let maxLength = 200

    /// The evening it was the answer for, "yyyy-MM-dd".
    public internal(set) var evening: String
    public internal(set) var words: String

    init(evening: String, words: String) {
        self.evening = evening
        self.words = words
    }
}

/// What to ask now.
public enum NextWeekAsking: Sendable, Hashable {
    /// Whether last week's answer helped, first and once.
    case helped(NextWeekAnswer)
    case question
}

/// This adult's own choices and their one answer, in the vault, on this device only. Off on a fresh install.
public struct NextWeekBook: Codable, Sendable, Equatable {
    public static let question = "What would make next week easier?"
    /// The evening it is asked, and the two days after, for whoever doesn't open Inglenook that evening. Then it
    /// is let go until next week.
    static let openDays = 3
    /// An answer nobody was asked about, because Inglenook wasn't opened, goes after this many days.
    static let keptDays = 14
    /// At least this long between an answer and asking whether it helped.
    static let helpedAfterDays = 5
    static let earliest = 17 * 60, latest = 22 * 60

    public private(set) var isOn: Bool
    /// 1 is Sunday, as `Calendar` counts.
    public private(set) var weekday: Int
    /// Minutes after midnight.
    public private(set) var minutes: Int
    /// A notification that evening too. Off until it is asked for.
    public var notifies: Bool
    /// The day it was switched on, so it doesn't ask about an evening before that.
    private(set) var since: String?
    /// The evening last answered or skipped.
    private(set) var settled: String?
    public private(set) var answer: NextWeekAnswer?

    public init() {
        isOn = false
        weekday = 1
        minutes = 19 * 60
        notifies = false
        since = nil
        settled = nil
        answer = nil
    }

    public static let off = NextWeekBook()

    enum CodingKeys: String, CodingKey { case isOn, weekday, minutes, notifies, since, settled, answer }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        isOn = (try? c.decodeIfPresent(Bool.self, forKey: .isOn)) ?? false
        weekday = (try? c.decodeIfPresent(Int.self, forKey: .weekday)).flatMap { (1...7).contains($0) ? $0 : nil } ?? 1
        minutes = (try? c.decodeIfPresent(Int.self, forKey: .minutes)).map { min(max($0, Self.earliest), Self.latest) } ?? 19 * 60
        notifies = (try? c.decodeIfPresent(Bool.self, forKey: .notifies)) ?? false
        since = try? c.decodeIfPresent(String.self, forKey: .since)
        settled = try? c.decodeIfPresent(String.self, forKey: .settled)
        answer = try? c.decodeIfPresent(NextWeekAnswer.self, forKey: .answer)
    }

    // MARK: Choosing

    /// Off deletes the answer with it.
    public mutating func turn(on: Bool, now: Date, calendar: Calendar) {
        guard on != isOn else { return }
        isOn = on
        since = on ? MealDay.stamp(now, calendar: calendar) : nil
        settled = nil
        answer = nil
        if !on { notifies = false }
    }

    public mutating func choose(weekday: Int, minutes: Int) {
        if (1...7).contains(weekday) { self.weekday = weekday }
        self.minutes = min(max(minutes, Self.earliest), Self.latest)
    }

    // MARK: Asking

    /// The last chosen evening that has come, while it is still open. Its moment, and its day.
    private func openEvening(now: Date, calendar: Calendar) -> String? {
        guard isOn else { return nil }
        let today = calendar.startOfDay(for: now)
        for back in 0..<Self.openDays {
            guard let day = calendar.date(byAdding: .day, value: -back, to: today), calendar.component(.weekday, from: day) == weekday,
                  let from = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day), from <= now else { continue }
            let stamp = MealDay.stamp(day, calendar: calendar)
            return stamp >= (since ?? "") ? stamp : nil
        }
        return nil
    }

    /// What to ask now, or nil: off, not that evening, or answered or skipped already.
    public func asking(now: Date, calendar: Calendar) -> NextWeekAsking? {
        guard let evening = openEvening(now: now, calendar: calendar), evening != settled else { return nil }
        guard let answer else { return .question }
        // Said a day or two ago, by itself: that was this week's, so there is nothing to ask yet.
        return Self.days(from: answer.evening, to: evening, calendar: calendar) >= Self.helpedAfterDays ? .helped(answer) : nil
    }

    static func days(from: String, to: String, calendar: Calendar) -> Int {
        guard let start = MealDay.date(from, calendar: calendar), let end = MealDay.date(to, calendar: calendar) else { return .max }
        return calendar.dateComponents([.day], from: start, to: end).day ?? .max
    }

    /// Keeps the answer, in the place of any before it. Said at another time, it is for the week it was said in.
    public mutating func keep(_ words: String, now: Date, calendar: Calendar) throws {
        let line = ProfileText.oneLine(words)
        guard isOn else { throw NextWeekProblem.off }
        guard line.contains(where: { $0.isLetter || $0.isNumber }) else { throw NextWeekProblem.noWords }
        guard line.count <= NextWeekAnswer.maxLength else { throw NextWeekProblem.tooLong }
        let evening = openEvening(now: now, calendar: calendar)
        answer = NextWeekAnswer(evening: evening ?? MealDay.stamp(now, calendar: calendar), words: line)
        if let evening { settled = evening }
    }

    /// Not this week. Nothing is said of it later.
    public mutating func skip(now: Date, calendar: Calendar) {
        if let evening = openEvening(now: now, calendar: calendar) { settled = evening }
    }

    /// Whether it helped has been asked, whatever was said to it: the answer goes, and what was said isn't kept.
    /// This week's question follows.
    public mutating func forgetAnswer() { answer = nil }

    /// This book without an answer that has waited too long to be asked about.
    public func tidied(now: Date, calendar: Calendar) -> NextWeekBook {
        guard let answer, Self.days(from: answer.evening, to: MealDay.stamp(now, calendar: calendar), calendar: calendar) > Self.keptDays else { return self }
        var copy = self
        copy.answer = nil
        return copy
    }

    // MARK: The notification, for whoever asked for one

    /// Fixed words, the same at every level: never what was said last week.
    static let notice = (title: "One question about next week", body: "Only if now suits you. It's on Home when you open Inglenook.")

    /// The next evening's, and only that one, so that nobody who has stopped opening Inglenook goes on being asked.
    public func nudge(level: BriefingLevel, room: Int, now: Date, calendar: Calendar) -> MovementNudge? {
        guard isOn, notifies, level != .off, room > 0 else { return nil }
        let today = calendar.startOfDay(for: now)
        for ahead in 0...7 {
            guard let day = calendar.date(byAdding: .day, value: ahead, to: today), calendar.component(.weekday, from: day) == weekday,
                  let fire = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day), fire > now else { continue }
            return MovementNudge(kind: .nextWeek, fire: fire, title: Self.notice.title, body: Self.notice.body)
        }
        return nil
    }
}

public enum NextWeekProblem: Error, Equatable, Sendable, LocalizedError {
    case off, noWords, tooLong

    public var errorDescription: String? {
        switch self {
        case .off: "Switch it on in Notifications, under your face on Home, first."
        case .noWords: "Say it in a few words, or skip it."
        case .tooLong: "Keep it to one line, up to \(NextWeekAnswer.maxLength) letters."
        }
    }
}

/// What is said, on screen and aloud.
public enum NextWeekWords {
    public static func helped(_ answer: NextWeekAnswer) -> String { "Last week you said \u{201C}\(answer.words)\u{201D}. Did it help?" }
    /// Under an answer that something could come of, and one that nothing need.
    public static let offers = "It could become one of the things on the screen. Each is only done when you tap it."
    public static let noted = "Noted. I'll ask once next week whether it helped."
    public static let nothing = "That's fine. Nothing to do."
    public static let skipped = "Skipped. I'll leave it until next week."
    public static let handedOver = "Those words were pasted, or came from Siri or a Shortcut, so I haven't kept them. Say it here and I will."
    /// When the words are about how someone is, and not about the week.
    public static let hard = "That sounds like a lot to carry. We can leave next week for now."
    public static let someoneToTalkTo = "Samaritans are there day or night, free, on 116 123."
}

// MARK: Not a planning matter

/// Spots words that say someone is struggling, short of what `DistressCheck` spots, so that Extra support and
/// someone to talk to are offered and not a to-do. Plain code on the device: nothing about it is kept or sent.
public enum NextWeekStrain {
    static let phrases: [String] = [
        "cant cope", "cannot cope", "not coping", "struggling to cope", "overwhelmed", "falling apart", "breaking point", "burnt out", "burned out", "burnout",
        "cant go on", "cant do this any more", "cant do this anymore", "cant do it any more", "cant do it anymore", "cant keep going", "im struggling", "i am struggling",
        "really struggling", "drowning", "cant stop crying", "crying all the time", "keep crying", "so alone", "so lonely", "hopeless", "no hope", "depressed",
        "panic attacks", "panic attack", "want to run away", "want to give up", "had enough of everything", "too much for me", "at the end of my tether"
    ]

    public static func spots(_ text: String) -> Bool {
        let words = " " + DistressCheck.normalise(text) + " "
        return phrases.contains { words.contains(" " + $0 + " ") }
    }
}
