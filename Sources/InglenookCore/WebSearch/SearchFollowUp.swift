import Foundation

/// Words that only make sense with what came before them: "just do it", "I don't mind where", "the
/// cheapest one" (Michael, 30 Dec 2026). Plain code, so they are never searched for word for word.
/// `WebSearchIntent` uses it after a search, and `CollectionAsk` after a request about a collection.
public enum SearchFollowUp: Sendable, Hashable {
    /// "Just do it", "go on": what was asked for before, with nothing new.
    case goAhead
    /// "Look again".
    case again
    /// "I don't mind where you get them from, just get the images": what was asked for before, with less
    /// to be fussy about. `words` are what goes with the last search, such as "images, any shop or site".
    case anyWillDo(words: String)
    /// "The cheapest one", "are any of those in stock": the last search, narrowed by these words.
    case narrows

    static let goAheads: Set<String> = [
        "do it", "do that", "do them", "do this", "get it", "get that", "get them", "get those", "get on with it", "go on", "go for it",
        "go ahead", "carry on", "do it anyway", "do your best", "find them", "find it", "make it happen", "do it for me", "get them for me", "i said do it"
    ]
    static let agains: Set<String> = ["again", "try again", "look again", "search again", "have another look", "look harder", "try harder", "keep looking"]
    static let anywheres: Set<String> = ["anywhere", "anywhere is fine", "anywhere will do", "wherever", "wherever you like", "any shop", "any site", "any website"]
    static let anyOnes: Set<String> = ["any", "any will do", "any of them", "any one", "whichever", "whatever", "either", "you choose", "you pick", "up to you"]

    /// "I don't mind where you get them from", up to the next thing said.
    static let indifferent = #"\b(?:(?:i|we) (?:really )?(?:don't|dont|do not) (?:really )?(?:mind|care)|(?:it )?(?:doesn't|doesnt|does not) (?:really )?matter|(?:i'm|im|we're) not (?:bothered|fussed))\b(?: (?:where|which|what|who|how|about|if|it|its|it's|that|you|we|they|them|those|these|get|gets|got|find|buy|comes?|is|are|from|one|ones|to|the|shop|site|website|brand|colou?r))*"#

    /// Words a question uses to narrow what came before it.
    static let narrowing: Set<String> = [
        "cheap", "cheaper", "cheapest", "dearer", "dearest", "nearer", "nearest", "closer", "closest", "small", "smaller", "smallest", "big", "bigger",
        "biggest", "large", "larger", "largest", "longer", "shorter", "newer", "newest", "older", "oldest", "best", "better", "different", "similar", "size",
        "sizes", "colour", "colours", "red", "blue", "green", "yellow", "black", "white", "pink", "purple", "grey", "brown", "navy", "stock", "review",
        "reviews", "rated", "price", "prices", "cost", "much", "delivery", "deliver", "open", "opening", "close", "one", "ones", "those", "these", "others",
        "another", "picture", "pictures", "photo", "photos", "image", "images", "link", "links", "under", "over", "below", "online"
    ]
    /// Softeners at the front that change nothing: "OK, just do it".
    private static let softeners: Set<String> = ["ok", "okay", "yes", "yeah", "yep", "right", "well", "so", "oh", "please", "then", "just", "no", "now", "and", "but"]
    /// What is left beside the point once "I don't mind where" is taken out.
    private static let carrying: Set<String> = ["get", "find", "show", "give", "me", "us", "the", "them", "it", "those", "some", "a", "do", "for", "as", "long", "of"]

    /// Nil when the words say what they are about, so they stand alone.
    /// - Parameter said: lower case, with no punctuation at the ends.
    public static func read(_ said: String) -> SearchFollowUp? {
        let words = softened(said)
        let rest = words.joined(separator: " ")
        guard !rest.isEmpty, words.count <= 20 else { return nil }
        if goAheads.contains(rest) { return .goAhead }
        if agains.contains(rest) { return .again }
        if anywheres.contains(rest) { return .anyWillDo(words: "any shop or site") }
        if anyOnes.contains(rest) { return .goAhead }
        guard !SearchSubject.isNamed(in: rest) else { return nil }
        if let range = rest.range(of: indifferent, options: .regularExpression) {
            let clause = rest[range]
            let left = softened("\(rest[..<range.lowerBound]) \(rest[range.upperBound...])").filter { !carrying.contains($0) }
            let wide = ["where", "shop", "site", "website"].contains { clause.contains($0) } ? ["any shop or site"] : []
            let kept = (left.isEmpty ? [] : [left.joined(separator: " ")]) + wide
            return kept.isEmpty ? .goAhead : .anyWillDo(words: kept.joined(separator: ", "))
        }
        guard words.count <= 12, !Set(words).isDisjoint(with: narrowing) else { return nil }
        return .narrows
    }

    private static func softened(_ text: some StringProtocol) -> [String] {
        Array(SearchShield.words(in: String(text).lowercased().replacingOccurrences(of: "\u{2019}", with: "'")).drop { softeners.contains($0) })
    }
}
