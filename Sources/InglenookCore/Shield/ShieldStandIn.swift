import Foundation
#if canImport(NaturalLanguage)
import NaturalLanguage
#endif

// The check plain code makes by itself where Apple's on-device model can't finish. It comes after everything `CloudShield`
// always takes out: contact details, addresses, accounts, the family's names and their own words. This looks for
// what is left that only a reader could know, which is mostly other people's names. Apple's Natural Language framework
// marks names on the device and refuses no words; a capital in the middle of a sentence counts as a name too, unless
// that framework calls it a place or an organisation. It hides too much rather than too little, and still misses a name
// written small, one that starts a sentence, and a health matter or a story that says who someone is without naming them. So the person sees the
// cleaned words each time and taps Send (agreed 2 Jan 2027).

public enum ShieldStandIn {
    /// Said with the cleaned words, before they go.
    public static let why = "Apple's on-device model couldn't check these words, so Inglenook checked them itself."
    public static let misses = "Read them first. Inglenook's own check can miss a name without a capital or at the start of a sentence, a small school or workplace, "
        + "a health matter in unusual words, and a story that shows who someone is without naming them."

    public enum Name: Sendable { case person, place, organisation }
    /// What a platform's own reader calls the names in some words.
    public typealias Marks = @Sendable (String) -> [(words: String, name: Name)]

    /// Reads some words with what this platform has.
    public static func read(_ text: String) -> ShieldModelResult { read(text, marks: marks) }

    /// For a web search the person typed: only what reads as somebody's name. A capital alone is mostly a brand there.
    static func readSearch(_ text: String, marks: Marks = ShieldStandIn.marks) -> ShieldModelResult {
        let found = marks(text).filter { $0.name == .person }.map(\.words) + introduced(in: text)
        return ShieldModelResult(found: found.map { ShieldFinding($0, .otherName) })
    }

    static func read(_ text: String, marks: Marks) -> ShieldModelResult {
        let marked = marks(text)
        var found = marked.filter { $0.name == .person }.map(\.words)
        let others = Set(marked.filter { $0.name != .person }.flatMap { SearchShield.words(in: $0.words) }.map(SearchShield.folded))
        found += capitals(in: text, leaving: others)
        found += introduced(in: text)
        var seen = Set<String>()
        return ShieldModelResult(found: found.filter { !$0.isEmpty && seen.insert(SearchShield.folded($0)).inserted }.map { ShieldFinding($0, .otherName) })
    }

    /// Words with a capital in the middle of a sentence, side by side ones together.
    private static func capitals(in text: String, leaving others: Set<String>) -> [String] {
        let pieces = SearchShield.tokens(text.replacingOccurrences(of: "\u{2019}", with: "'"))
        var found: [String] = [], run: [String] = []
        func close() {
            if !run.isEmpty { found.append(run.joined(separator: " ")) }
            run = []
        }
        for (index, piece) in pieces.enumerated() {
            guard piece.isWord else {
                if piece.text != " " { close() }
                continue
            }
            let word = SearchShield.stripPossessive(piece.text, allowBareS: false).0, plain = SearchShield.folded(word)
            let isName = word.first?.isUppercase == true && word.count >= 2 && !plain.hasPrefix("i'") && !others.contains(plain)
                && !never.contains(plain) && !SearchShield.everydayWords.contains(plain)
                && !SearchShield.isSentenceStart(pieces, before: index)
            if isName { run.append(word) } else { close() }
            if word != piece.text { close() }
        }
        close()
        return found
    }

    /// A name after words that bring one in, even where it starts a sentence or is written small: "Mrs patel", "called karen".
    private static func introduced(in text: String) -> [String] {
        let pattern = #"(?i)\b(?:mr|mrs|ms|miss|mx|dr|doctor|nurse|auntie|aunty|aunt|uncle|called|named)\.? (\p{L}[\p{L}'\u2019-]+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            Range(match.range(at: 1), in: text).map { String(text[$0]) }
        }.filter { !small.contains(SearchShield.folded($0)) }
    }

    /// Days, months and the like, which have a capital and name nobody.
    private static let never = Set("""
    monday tuesday wednesday thursday friday saturday sunday january february march april may june july august september october november december \
    christmas easter halloween diwali eid ramadan hanukkah british english scottish welsh irish french spanish german italian american european \
    uk gb eu usa nhs gcse pe it tv dvd pdf am pm ok claude chatgpt gemini inglenook apple google
    """.split(whereSeparator: \.isWhitespace).map(String.init))

    private static let small: Set<String> = ["a", "an", "the", "in", "on", "at", "for", "to", "it", "them", "him", "her", "me", "us", "and", "or", "about", "off", "round", "after", "who",
                                             "says", "said", "is", "was"]

    private static let marks: Marks = { text in
        #if canImport(NaturalLanguage)
        let tagger = NLTagger(tagSchemes: [.nameType])
        tagger.string = text
        tagger.setLanguage(.english, range: text.startIndex..<text.endIndex)
        var found: [(words: String, name: Name)] = []
        tagger.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .nameType,
                             options: [.omitWhitespace, .omitPunctuation, .joinNames]) { tag, range in
            switch tag {
            case .personalName?: found.append((String(text[range]), .person))
            case .placeName?: found.append((String(text[range]), .place))
            case .organizationName?: found.append((String(text[range]), .organisation))
            default: break
            }
            return true
        }
        return found
        #else
        return []
        #endif
    }
}
