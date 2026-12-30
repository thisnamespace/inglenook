import Foundation

/// The headlines for one telling: how many were asked for, less any left out while children are up.
public struct HeadlineRound: Sendable, Equatable {
    public let headlines: [Headline]
    /// How many were passed over on the way to those.
    public let leftOut: Int

    public init(headlines: [Headline], leftOut: Int = 0) {
        self.headlines = headlines
        self.leftOut = leftOut
    }

    /// The first ones, in the BBC's own order.
    public static func choose(from all: [Headline], count: Int, gentle: Bool) -> HeadlineRound {
        var kept: [Headline] = [], leftOut = 0
        for headline in all where kept.count < count {
            if gentle, UpsettingWords.isIn(headline.title) { leftOut += 1 } else { kept.append(headline) }
        }
        return HeadlineRound(headlines: kept, leftOut: leftOut)
    }

    /// Said before the first one, so it is clear whose words these are.
    public static let from = "From the BBC."
    public static let didNotCome = "The BBC's headlines didn't come."

    /// Each thing to say, one at a time, so that a word stops them and "Tell me more" is about the one being said.
    public var spoken: [String] { [Self.from] + headlines.map(\.title) + [leftOutWords].compactMap { $0 } }

    /// Which headline one of `spoken` is.
    public func headline(at spokenIndex: Int) -> Int? { headlines.indices.contains(spokenIndex - 1) ? spokenIndex - 1 : nil }

    public var leftOutWords: String? {
        guard leftOut > 0 else { return nil }
        if headlines.isEmpty { return leftOut == 1 ? "The only one may upset children, so I left it out." : "All \(leftOut) may upset children, so I left them out." }
        return "I left out \(leftOut) that may upset children."
    }

    /// What the conversation keeps in place of them: how many, never one of them.
    public var line: String {
        let many = headlines.count == 1 ? "1 headline from the BBC." : "\(headlines.count) headlines from the BBC."
        return [headlines.isEmpty ? nil : many, leftOutWords].compactMap { $0 }.joined(separator: " ")
    }
}

/// Words that make a headline one to leave out while children are up. A plain list, read by nobody's AI: it leaves out
/// some it needn't and will miss some, which is why it says how many it left out.
public enum UpsettingWords {
    /// "bomb" is in "bombing" and "bombs".
    static let beginnings = [
        "abduct", "abus", "assassin", "assault", "attack", "behead", "bomb", "casualt", "corpse", "crash", "drown", "earthquak", "explod", "explosi",
        "famine", "fatal", "funeral", "genocid", "gruesom", "horrif", "hostag", "injur", "kidnap", "kill", "manslaughter", "massacr", "missil", "molest",
        "mourn", "murder", "overdos", "paedophil", "porn", "rapist", "riot", "shoot", "sexual", "stabb", "starv", "strangl", "suicid", "terror", "tortur",
        "traged", "tragic", "traffick", "victim", "violen"
    ]
    static let whole: Set<String> = [
        "bodies", "cancer", "dead", "deadly", "death", "deaths", "die", "died", "dies", "dying", "execution", "executions", "grooming", "gun", "gunman", "gunmen",
        "guns", "hanged", "invasion", "knife", "rape", "raped", "rapes", "sex", "shot", "stab", "stabs", "war", "warfare", "wars"
    ]

    public static func isIn(_ title: String) -> Bool {
        title.lowercased().split { !$0.isLetter }.contains { word in
            whole.contains(String(word)) || beginnings.contains { word.hasPrefix($0) }
        }
    }
}

/// What someone says about the news. Plain code (rule 12), and only when that is all that was said.
public enum NewsAsk {
    private static let ways: Set<String> = [
        "news", "the news", "headlines", "the headlines", "news headlines", "bbc news", "bbc headlines", "the bbc news", "the bbc headlines", "todays news",
        "todays headlines", "whats the news", "what is the news", "whats the news today", "whats in the news", "whats in the news today", "what are the headlines",
        "what are todays headlines", "any news today", "tell me the news", "tell me the headlines", "read me the news", "read me the headlines", "read the news",
        "read the headlines", "give me the news", "give me the headlines", "read me the bbc headlines", "read me todays headlines"
    ]

    static func words(_ text: String, name: String? = nil) -> [String] {
        var words = text.lowercased().replacingOccurrences(of: "\u{2019}", with: "").replacingOccurrences(of: "'", with: "")
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
        let called = ["inglenook", "ingle", name?.lowercased() ?? ""]
        if words.count > 1, let last = words.last, called.contains(last) { words.removeLast() }
        if words.count > 1, words.last == "please" { words.removeLast() }
        if words.count > 1, words.first == "please" { words.removeFirst() }
        return words
    }

    /// "What's the news?"
    public static func isForHeadlines(_ text: String, name: String? = nil) -> Bool {
        ways.contains(words(text, name: name).joined(separator: " "))
    }

    public enum Story: Equatable, Sendable {
        case open(Int)
        /// "Tell me more", with nothing to say which.
        case which
    }

    /// "Tell me more", said over a headline: worth stopping the rest for. "Open the back door" isn't.
    public static func isForMore(_ text: String) -> Bool {
        let all = words(text)
        guard let left = afterOpening(all) else { return false }
        return all.first != "open" || thatOne.contains(left.joined(separator: " "))
    }

    private static let openings = [["tell", "me", "more", "about"], ["tell", "me", "more"], ["more", "about"], ["open"]]
    private static let thatOne: Set<String> = ["", "it", "that", "this", "that one", "this one", "that story", "the story", "that headline"]
    private static let counts = ["first": 1, "second": 2, "third": 3, "fourth": 4, "fifth": 5, "sixth": 6, "seventh": 7, "eighth": 8]
    private static let numbers = ["one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8]
    private static let small: Set<String> = ["the", "and", "about", "one", "for", "with", "that", "this", "story", "headline", "news", "its", "has", "have", "was", "are"]

    private static func afterOpening(_ all: [String]) -> [String]? {
        guard let opening = openings.first(where: { all.starts(with: $0) }) else { return nil }
        let left = Array(all.dropFirst(opening.count))
        // "Open" on its own opens nothing.
        return opening == ["open"] && left.isEmpty ? nil : left
    }

    /// Which story is meant, of the headlines just read. Nil when it isn't about them.
    /// - Parameter said: the one being read out, or the last that was.
    public static func story(_ text: String, among headlines: [Headline], said: Int?, name: String? = nil) -> Story? {
        guard !headlines.isEmpty, let left = afterOpening(words(text, name: name)) else { return nil }
        if thatOne.contains(left.joined(separator: " ")) {
            if let said, headlines.indices.contains(said) { return .open(said) }
            return headlines.count == 1 ? .open(0) : .which
        }
        // "The second one", "number two", "the last".
        let kept = left.filter { !small.contains($0) }
        var place: Int?
        if left.count == 2, left[0] == "number" {
            place = numbers[left[1]] ?? Int(left[1])
        } else if kept.count == 1, kept[0] == "last" {
            place = headlines.count
        } else if kept.count == 1 {
            place = counts[kept[0]]
        }
        if let place { return headlines.indices.contains(place - 1) ? .open(place - 1) : .which }
        // Words from the headline itself.
        let asked = Set(kept.filter { $0.count >= 3 })
        guard !asked.isEmpty else { return nil }
        let matches = headlines.indices.filter { asked.isSubset(of: Set(words(headlines[$0].title))) }
        if matches.isEmpty { return nil }
        return matches.count == 1 ? .open(matches[0]) : .which
    }
}
