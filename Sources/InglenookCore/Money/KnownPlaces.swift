import Foundation

// Well-known UK places (Michael, 30 Dec 2026: "make sure we have logos etc to make it easier to visually identify").
// A fixed list, the same in every copy of Inglenook: a statement's words are matched to it by plain code on the
// device, for a better name, a first category and the web address a logo is known by. Nothing is sent to match one.

public struct KnownPlace: Sendable, Hashable, Identifiable {
    public let name: String
    /// Its web address, which is what a logo is asked for by (`CompanyLogos`).
    public let domain: String
    /// Nil where the name says too little to choose one.
    public let category: MoneyCategory?
    public var id: String { domain }
}

public enum KnownPlaces {
    /// Every one, in the list's own order.
    public static let all: [KnownPlace] = entries.map(\.place)

    /// The place a statement's words, or a bill's name, are for. Nil unless it is plain: no logo is better than the
    /// wrong one, so "SHELL 1234 SEATON" is the fuel station and "SHELL SHOP SEATON" is nobody.
    public static func find(_ text: String) -> KnownPlace? {
        var said = words(text)[...]
        while let first = said.first {
            let hit = match(said)
            if carriers.contains(first) {
                // "PAYPAL *SPOTIFY" is Spotify. PayPal itself is only the answer when what follows isn't known.
                return match(said.dropFirst()) ?? hit
            }
            if let hit { return hit }
            // "CARD PAYMENT TO TESCO": how it was paid comes before who.
            guard PaymentKey.noise.contains(first) || isNumber(first) else { return nil }
            said = said.dropFirst()
        }
        return nil
    }

    /// Lower case, with no accents or apostrophes and "&" as a word, so "Sainsbury's" and "M&S" are as a statement has them.
    static func words(_ text: String) -> [String] {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
            .filter { $0 != "'" && $0 != "\u{2019}" }
            .replacingOccurrences(of: "&", with: " and ")
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
    }

    /// Firms that take money for someone else, whose name comes first.
    private static let carriers: Set<String> = ["paypal", "klarna", "google", "sumup", "sq", "square", "zettle", "izettle", "iz", "stripe", "worldpay", "dojo"]

    struct Entry: Sendable {
        let place: KnownPlace
        let patterns: [Pattern]
    }

    struct Pattern: Sendable, Hashable {
        let words: [String]
        /// Only as the whole name, or with a branch number after it.
        let isWhole: Bool
    }

    static let entries: [Entry] = table.split(separator: "\n").compactMap { line in
        let parts = line.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 4 else { return nil }
        let patterns = parts[3].split(separator: ",").map { Pattern(words: words(String($0)), isWhole: $0.hasSuffix("!")) }
        return Entry(place: KnownPlace(name: parts[0], domain: parts[1], category: MoneyCategory(rawValue: parts[2])), patterns: patterns)
    }

    /// By a pattern's first word, the longest first, so "tesco mobile" is tried before "tesco".
    private static let index: [String: [(pattern: Pattern, place: KnownPlace)]] = {
        var index: [String: [(pattern: Pattern, place: KnownPlace)]] = [:]
        for entry in entries {
            for pattern in entry.patterns {
                guard let first = pattern.words.first else { continue }
                index[first, default: []].append((pattern, entry.place))
            }
        }
        return index.mapValues { $0.sorted { $0.pattern.words.count > $1.pattern.words.count } }
    }()

    private static func match(_ words: ArraySlice<String>) -> KnownPlace? {
        guard let first = words.first, let those = index[first] else { return nil }
        return those.first { fits($0.pattern, words) }?.place
    }

    private static func fits(_ pattern: Pattern, _ words: ArraySlice<String>) -> Bool {
        guard words.starts(with: pattern.words) else { return false }
        let rest = words.dropFirst(pattern.words.count)
        guard pattern.isWhole, let next = rest.first else { return true }
        return isNumber(next) && next.count >= 3 || rest.allSatisfy { PaymentKey.noise.contains($0) || isNumber($0) }
    }

    private static func isNumber(_ word: String) -> Bool { word.allSatisfy(\.isNumber) }
}
