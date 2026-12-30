import Foundation

// Picking up an earlier conversation (Michael, 26 Dec 2026): ask about something you talked about
// before and Ask offers to carry on from there. It used to carry on by itself when it was sure, and one
// long thread, with nearly every word in it, matched nearly every question: that is one way everything went
// into the same conversation. A new question starts a new one, and going back is a tap (30 Dec 2026).
//
// Plain code on the device, over the words of past conversations. No brain is asked, and what was said
// before still goes only to the brain it was said to (`Conversation.history`).

extension ConversationShelf {
    /// Words that say nothing about the subject. Days and diary words are here because "what's on this
    /// week?" is a fresh question every time, and an old answer to it would be wrong.
    static let everyday: Set<String> = [
        "the", "and", "for", "are", "was", "were", "what", "whats", "when", "where", "which", "who", "whos", "why", "how", "hows", "can", "could",
        "you", "your", "our", "ours", "his", "her", "hers", "its", "they", "them", "their", "this", "that", "these", "those", "there", "here", "with", "from",
        "have", "has", "had", "does", "did", "done", "doing", "will", "would", "should", "shall", "about", "into", "than", "then", "some", "any", "all", "not",
        "get", "got", "give", "make", "let", "lets", "need", "want", "like", "know", "tell", "show", "find", "look", "looking", "please", "thanks", "again",
        "still", "back", "more", "most", "much", "many", "good", "best", "better", "new", "old", "one", "ones", "two", "other", "another", "thing", "things",
        "add", "put", "set", "move", "change", "cancel", "delete", "remind", "reminder", "reminders", "calendar", "event", "events", "list", "today", "tonight",
        "tomorrow", "yesterday", "morning", "afternoon", "evening", "night", "day", "days", "week", "weeks", "weekend", "month", "year", "time", "now", "next",
        "last", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "going", "busy", "free", "plan", "plans", "happening", "said", "say",
        "talked", "talking", "discussed", "conversation", "earlier", "before", "else", "just", "also", "okay", "yes"
    ]

    /// Words that say the person is going back to something: "what about the cordless one?", "that hoover".
    static let goingBack = ["what about", "how about", "going back", "back to", "that ", "those ", "did we", "we said", "you said", "we talked", "carry on", "still ", "again", "the one", "which one"]

    static func subject(_ text: String, ignoring names: Set<String>) -> Set<String> {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "'s", with: "").replacingOccurrences(of: "'", with: "")
        return Set(folded.split { !$0.isLetter && !$0.isNumber }.map(String.init)
            .filter { $0.count > 2 && !everyday.contains($0) && !names.contains($0) && !$0.allSatisfy(\.isNumber) }.map(stem))
    }

    /// "hoovers" and "hoover" are one word. Only a plain plural: anything cleverer joins words that aren't the same.
    private static func stem(_ word: String) -> String {
        if word.count > 5, word.hasSuffix("ies") { return word.dropLast(3) + "y" }
        return word.count > 3 && word.hasSuffix("s") && !word.hasSuffix("ss") ? String(word.dropLast()) : word
    }

    /// A conversation a question seems to go back to, and the word that says so, as it was asked: "boiler".
    public struct Match: Sendable, Equatable {
        public var id: PastConversation.ID
        public var about: String?
    }

    /// The conversation on the list a new question seems to go back to, to offer under its answer.
    /// - Parameter names: the family's names. They are in many conversations, so they say little about which.
    public func pickUp(_ question: String, names: [String]) -> PastConversation.ID? { pickUps(question, names: names).first?.id }

    /// The same, with any others that match nearly as well, the likeliest first.
    public func pickUps(_ question: String, names: [String], most: Int = 3) -> [Match] {
        let ignored = Set(names.flatMap { $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).split(separator: " ").map(String.init) })
        let wanted = Self.subject(question, ignoring: ignored)
        guard !wanted.isEmpty else { return [] }
        let past = listed.map { conversation in
            (conversation, Self.subject(conversation.thread.named().exchanges.map { $0.question + " " + $0.reply }.joined(separator: " "), ignoring: ignored))
        }
        guard !past.isEmpty else { return [] }
        // A word in few conversations says more about which one is meant than a word in most of them.
        var weight: [String: Double] = [:]
        for word in wanted {
            let holding = past.filter { $0.1.contains(word) }.count
            weight[word] = holding == 0 ? 1 : 1 + log(Double(past.count + 1) / Double(holding))
        }
        let whole = weight.values.reduce(0, +)
        let ranked = past.map { conversation, words -> (conversation: PastConversation, shared: Set<String>, share: Double) in
            let shared = wanted.intersection(words)
            return (conversation, shared, shared.reduce(0) { $0 + (weight[$1] ?? 0) } / whole)
        }
        .filter { !$0.shared.isEmpty }
        // `listed` is newest first, and a stable order keeps the newer of two that match alike.
        .enumerated().sorted { ($1.element.share, $0.offset) < ($0.element.share, $1.offset) }.map(\.element)
        guard let best = ranked.first else { return [] }

        let text = " " + question.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        let returning = Self.goingBack.contains { text.contains(" " + $0) }
        let likely = best.share >= 0.5 && (best.shared.count >= 2 || returning || best.share >= 0.99)
        guard likely else { return [] }
        let asked = question.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        return ranked.filter { $0.share >= best.share * 0.8 }.prefix(most).map { match in
            // A word its title has says best what it was about, then the rarest.
            let inTitle = Self.subject(match.conversation.title, ignoring: ignored)
            let word = match.shared.max { a, b in
                (inTitle.contains(a) ? 1 : 0, weight[a] ?? 0, b) < (inTitle.contains(b) ? 1 : 0, weight[b] ?? 0, a)
            }
            return Match(id: match.conversation.id, about: word.flatMap { word in asked.first { Self.stem($0) == word } })
        }
    }
}
