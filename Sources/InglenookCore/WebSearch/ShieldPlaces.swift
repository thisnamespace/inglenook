import Foundation

// Step 1 of web search's shield, for named places that say where the family goes (Michael's
// decision of 26 Dec 2026). Plain code turns a named school, nursery, college, club, hospital,
// surgery or council into a general one: "Headingley swimming club" is "a swimming club",
// "Hillside Primary" is "a primary school". A capitalised name after "works at" and the like goes.

extension SearchShield {
    /// One kind of named place: the words that end its name, and what it becomes.
    struct PlaceKind {
        var nouns: [[String]]
        var general: String
        var detail: ShieldDetail
    }

    static let placeKinds: [PlaceKind] = [
        PlaceKind(nouns: [["primary", "school"], ["primary"]], general: "primary school", detail: .school),
        PlaceKind(nouns: [["school"], ["academy"]], general: "school", detail: .school),
        PlaceKind(nouns: [["nursery"], ["pre-school"], ["preschool"]], general: "nursery", detail: .school),
        PlaceKind(nouns: [["college"]], general: "college", detail: .school),
        PlaceKind(nouns: [["university"]], general: "university", detail: .school),
        PlaceKind(nouns: [["club"], ["harriers"]], general: "club", detail: .club),
        PlaceKind(nouns: [["hospital"], ["infirmary"]], general: "hospital", detail: .medicalPlace),
        PlaceKind(nouns: [["health", "centre"], ["medical", "centre"], ["medical", "practice"], ["surgery"]],
                  general: "surgery", detail: .medicalPlace),
        PlaceKind(nouns: [["council"]], general: "council", detail: .other)
    ]

    /// Words that may sit between a place's name and its kind, and stay: the "swimming" in
    /// "Headingley swimming club", the "grammar" in "Leeds Grammar School".
    static let placeTypeWords: Set<String> = [
        "swimming", "football", "rugby", "cricket", "tennis", "netball", "hockey", "golf", "running", "athletics",
        "cycling", "gymnastics", "gym", "dance", "ballet", "drama", "chess", "sailing", "rowing", "boxing", "judo",
        "karate", "taekwondo", "martial", "arts", "youth", "sports", "sport", "social", "book", "art", "music",
        "squash", "badminton", "bowls", "bowling", "climbing", "triathlon", "riding", "pony", "baby", "toddler",
        "grammar", "high", "secondary", "infant", "infants", "junior", "juniors", "prep", "preparatory", "community",
        "catholic", "church", "village", "sixth", "form", "girls", "boys", "day", "dental", "children's", "city",
        "after", "after-school", "breakfast", "holiday", "summer", "sunday", "forest", "driving", "boarding", "swim",
        "surf", "ski", "cookery", "coding", "language", "scout", "scouts", "brownie", "brownies", "guides"
    ]

    /// Capitalised words that open a question or describe, and so are never a place's name.
    static let notPlaceNames: Set<String> = [
        "a", "an", "the", "my", "our", "your", "his", "her", "their", "any", "some", "find", "search", "look", "where",
        "what", "which", "how", "when", "who", "is", "are", "does", "do", "can", "best", "good", "cheap", "cheapest",
        "new", "local", "nearest", "near", "nearby", "kids", "kids'", "children", "private", "state", "public", "free",
        "open", "uniform", "for", "and", "or", "of", "in", "at", "to", "on", "i", "we", "buy", "get", "price", "prices",
        "school", "primary", "nursery", "club", "hospital", "ingle", "inglenook", "hey", "please", "list", "top", "all"
    ]

    /// Words after which a capitalised name is where someone works.
    static let workContexts = ["works at", "works for", "work at", "work for", "working at", "working for", "worked at",
                               "worked for", "office at", "job at", "employed by", "employer is", "works in", "work in"]

    /// The text with named places made general, and the kinds found.
    /// - Parameter keepingSchools: an adult tapped to search with the school's name, this once.
    static func generalisingPlaces(in text: String, keepingSchools: Bool = false) -> (text: String, found: [ShieldDetail]) {
        var text = text
        var found: [ShieldDetail] = []
        for (range, general, detail) in namedPlaces(in: text) where !(keepingSchools && detail == .school) {
            text.replaceSubrange(range, with: general)
            found.append(detail)
        }
        // A name where someone works.
        let (worked, foundWork) = removingWorkplaces(text)
        if foundWork { found.append(.workplace) }
        return (worked, found)
    }

    /// Each named place, last first, with the general words for it and its kind.
    static func namedPlaces(in text: String) -> [(Range<String.Index>, String, ShieldDetail)] {
        // Right to left, so earlier ranges stay right as later ones change.
        let tokens = placeTokens(text)
        var consumedFrom = Int.max
        var replacements: [(Range<String.Index>, String, ShieldDetail)] = []
        var i = tokens.count - 1
        while i >= 0 {
            guard i < consumedFrom, let (kind, nounLength) = placeKind(endingAt: i, in: tokens) else { i -= 1; continue }
            let nounStart = i - nounLength + 1
            // Type words, then the capitalised name, going back.
            var j = nounStart - 1
            var types: [String] = []
            while j >= 0, placeTypeWords.contains(folded(tokens[j].text)), singleSpace(tokens, j, text) {
                types.insert(folded(tokens[j].text), at: 0)
                j -= 1
            }
            var nameStart = j + 1
            while j >= 0, singleSpace(tokens, j, text),
                  isPlaceName(tokens[j].text) || isSaintsName(j, tokens) {
                nameStart = j
                j -= 1
            }
            // "University of Leeds": the name after.
            var end = i
            if kind.general == "university" || kind.general == "college", i + 2 < tokens.count, folded(tokens[i + 1].text) == "of",
               isPlaceName(tokens[i + 2].text), singleSpace(tokens, i, text), singleSpace(tokens, i + 1, text) {
                end = i + 2
                while end + 1 < tokens.count, isPlaceName(tokens[end + 1].text), singleSpace(tokens, end, text) { end += 1 }
            }
            let names = tokens[nameStart..<(nounStart - types.count)].map(\.text)
            // "Leeds school term dates" and "Clarks school shoes" aren't a school's name: a lower-case
            // "school" needs a name of two words, as in "St Barnabas school".
            let lowerSchool = kind.general == "school" && tokens[nounStart].text.first?.isLowercase == true
            let named = end > i || (!names.isEmpty && !(lowerSchool && names.count < 2 && types.isEmpty))
            guard named, !names.contains(where: { brands.contains(folded($0)) }) else { i = nounStart - 1; continue }
            let before = j >= 0 ? folded(tokens[j].text) : ""
            let determined = ["a", "an", "the", "my", "our", "your", "his", "her", "their", "this", "that"].contains(before)
                || before.hasSuffix("'s")
            var general = (types + [kind.general]).joined(separator: " ")
            if kind.general == "council" {
                general = determined ? "council" : "the council"
            } else if !determined {
                let vowel = general.first.map { "aeiou".contains($0) } == true && !general.hasPrefix("uni")
                general = (vowel ? "an " : "a ") + general
            }
            let range = tokens[nameStart].range.lowerBound..<tokens[end].range.upperBound
            replacements.append((range, general, kind.detail))
            consumedFrom = nameStart
            i = nameStart - 1
        }
        return replacements
    }

    /// "works at Sample Bank": the words before it, then the name.
    static let workplacePattern: String = {
        let contexts = workContexts.map { $0.replacingOccurrences(of: " ", with: #"\s+"#) }.joined(separator: "|")
        let name = #"(?:St\.?\s+)?[A-Z][\p{L}&'-]*(?:\s+(?:&\s+)?[A-Z][\p{L}&'-]*){0,3}"#
        return #"\b(?i:("# + contexts + #"))\s+("# + name + #")"#
    }()

    private static let workplaceRegex = try? NSRegularExpression(pattern: workplacePattern)
    private static let placeTokenRegex = try? NSRegularExpression(pattern: #"[\p{L}\p{N}][\p{L}\p{N}'.-]*"#)

    static func removingWorkplaces(_ text: String) -> (String, Bool) {
        guard let regex = workplaceRegex else { return (text, false) }
        var result = text
        var found = false
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let whole = Range(match.range, in: text), let context = Range(match.range(at: 1), in: text),
                  let named = Range(match.range(at: 2), in: text) else { continue }
            let words = text[named].split(separator: " ").map { folded(String($0)) }
            guard let first = words.first, !notPlaceNames.contains(first) else { continue }
            // "works at" stays as "works"; the name and its "at" go.
            let verb = text[context].split(whereSeparator: \.isWhitespace).first.map(String.init) ?? ""
            result.replaceSubrange(whole, with: verb + " " + removedMark)
            found = true
        }
        return (result, found)
    }

    struct PlaceToken {
        var text: String
        var range: Range<String.Index>
    }

    static func placeTokens(_ text: String) -> [PlaceToken] {
        guard let regex = placeTokenRegex else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            guard let range = Range(match.range, in: text) else { return nil }
            var word = String(text[range])
            var upper = range.upperBound
            // "St." keeps its dot, a word at the end of a sentence doesn't.
            while word.hasSuffix(".") && word != "St." {
                word.removeLast()
                upper = text.index(before: upper)
            }
            return PlaceToken(text: word, range: range.lowerBound..<upper)
        }
    }

    /// The kind whose name ends at token `index`, and how many tokens its noun takes.
    static func placeKind(endingAt index: Int, in tokens: [PlaceToken]) -> (PlaceKind, Int)? {
        // Each kind's nouns are written longest first.
        let ending = folded(tokens[index].text)
        for kind in placeKinds {
            for noun in kind.nouns where noun.last == ending {
                let start = index - noun.count + 1
                guard start >= 0 else { continue }
                let words = tokens[start...index].map { folded($0.text) }
                guard words == noun else { continue }
                // "Hillside Primary School" is one place: let "school" take it.
                if noun == ["primary"], index + 1 < tokens.count, folded(tokens[index + 1].text) == "school" { return nil }
                return (kind, noun.count)
            }
        }
        return nil
    }

    static func isPlaceName(_ word: String) -> Bool {
        guard let first = word.first, first.isUppercase else { return false }
        let lower = folded(word)
        if lower == "st" || lower == "st." { return true }
        // "Isla's school" is whose school, not its name.
        return !notPlaceNames.contains(lower) && !brands.contains(lower) && !lower.hasSuffix("'s") && !lower.hasSuffix("s'")
    }

    /// "Chad's" in "St Chad's": a possessive that is part of a name.
    static func isSaintsName(_ index: Int, _ tokens: [PlaceToken]) -> Bool {
        guard index > 0, tokens[index].text.first?.isUppercase == true, folded(tokens[index].text).hasSuffix("'s") else { return false }
        return ["st", "st."].contains(folded(tokens[index - 1].text))
    }

    /// Shops and brands that come before "school" or "club" in a product, not a place's name.
    static let brands: Set<String> = [
        "clarks", "start-rite", "startrite", "geox", "kickers", "skechers", "nike", "adidas", "puma", "m&s", "marks",
        "spencer", "next", "asda", "george", "tesco", "f&f", "sainsbury's", "sainsburys", "tu", "john", "lewis", "primark",
        "hunter", "lego", "pokemon", "disney", "marvel", "frozen", "smiggle", "boden", "trutex", "aldi", "lidl",
        "morrisons", "argos", "amazon", "ebay", "vinted", "decathlon", "matalan", "tkmaxx", "tk", "maxx", "jojo",
        "costco", "boots", "superdrug", "currys", "ikea", "dunelm", "hobbycraft", "smyths", "waterstones", "whsmith"
    ]

    /// True when the gap after token `index` is one space: "Hillside, Primary" isn't one name.
    static func singleSpace(_ tokens: [PlaceToken], _ index: Int, _ text: String) -> Bool {
        guard index + 1 < tokens.count else { return false }
        return text[tokens[index].range.upperBound..<tokens[index + 1].range.lowerBound] == " "
    }
}
