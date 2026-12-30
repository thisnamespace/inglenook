import Foundation

// Reading a gift idea from a sentence, such as "Mum said she'd like a blue scarf", or from a
// message you shared. Plain code, on this device. It keeps who, what, when they said it, and any
// size, colour, price or occasion, and asks when it isn't clear who or what. Nothing is added
// until you confirm the draft; one from a shared message is someone else's words, so it always
// waits for your tap (rule 4).

/// A gift idea read from words, waiting for your Add.
public struct GiftDraft: Sendable, Hashable {
    /// What Inglenook still needs to know before it can be added.
    public enum Question: Sendable, Hashable {
        /// "Who is it for?"
        case who
        /// "What would they like?"
        case what
        /// The name fits more than one person here.
        case whichPerson([GiftPerson.ID])

        public var text: String {
            switch self {
            case .who: "Who is it for?"
            case .what: "What would they like?"
            case .whichPerson: "Which one do you mean?"
            }
        }
    }

    public var who: String
    /// Who it is for, when the name matched one person in the gift book.
    public var personID: GiftPerson.ID?
    public var what: String
    public var size: String?
    public var colour: String?
    public var pricePence: Int?
    public var saidAt: Date?
    public var occasion: GiftOccasion?
    public var source: GiftSource
    public var question: Question?

    /// Answers "Who is it for?" or "Which one do you mean?".
    public mutating func answerWho(_ name: String, book: GiftBook) {
        who = ProfileText.oneLine(name)
        let matches = book.people(named: who)
        personID = matches.count == 1 ? matches[0].id : nil
        question = GiftSentence.question(who: who, what: what, matches: matches)
    }

    /// Picks one of the people "Which one do you mean?" offered.
    public mutating func choose(_ person: GiftPerson) {
        who = person.name
        personID = person.id
        question = GiftSentence.question(who: who, what: what, matches: [person])
    }

    /// Answers "What would they like?".
    public mutating func answerWhat(_ words: String, book: GiftBook, now: Date = Date(), calendar: Calendar = .current) {
        let read = GiftSentence.details(of: words, now: now, calendar: calendar)
        what = read.what
        size = read.size ?? size
        colour = read.colour ?? colour
        pricePence = read.pricePence ?? pricePence
        occasion = read.occasion ?? occasion
        question = GiftSentence.question(who: who, what: what, matches: personID == nil ? book.people(named: who) : [])
    }
}

extension GiftDraft {
    /// An empty one, for a form that is filled in again. Out here, so the struct keeps its own initialiser.
    public init() { self.init(who: "", what: "", source: .typed) }
}

public enum GiftSentence {
    /// Reads a gift idea. `sender` is who sent a shared message, so "I'd love a teapot" is theirs.
    public static func read(_ text: String, book: GiftBook, sender: String? = nil, source: GiftSource = .typed,
                            now: Date = Date(), calendar: Calendar = .current) -> GiftDraft {
        let line = ProfileText.oneLine(text.replacingOccurrences(of: "\u{2019}", with: "'"))
            .trimmingCharacters(in: CharacterSet(charactersIn: " .!"))
        // When it was said comes out first, so "Priya said yesterday she'd like" reads as "Priya said she'd like".
        let (said, plain) = whenSaid(in: line, now: now, calendar: calendar)
        var (who, rest) = split(plain)
        if let sender, who == nil || ["i", "me"].contains(who?.lowercased() ?? ""),
           let mine = firstPerson(plain) {
            who = sender
            rest = mine
        }
        var read = details(of: rest ?? "", now: now, calendar: calendar)
        if let said { read.saidAt = said }
        var whoName = who.map(cleanWho) ?? ""
        if pronouns.contains(whoName.lowercased()) { whoName = "" }
        let matches = whoName.isEmpty ? [] : book.people(named: whoName)
        return GiftDraft(who: whoName, personID: matches.count == 1 ? matches[0].id : nil, what: read.what, size: read.size,
                         colour: read.colour, pricePence: read.pricePence, saidAt: read.saidAt ?? now, occasion: read.occasion,
                         source: source, question: question(who: whoName, what: read.what, matches: matches))
    }

    static let pronouns: Set<String> = ["she", "he", "they", "someone", "somebody", "i", "we", "you", "it", "her", "him", "them"]
    static let vague: Set<String> = ["something", "anything", "it", "that", "this", "one", "a present", "a gift", "presents",
                                     "gifts", "stuff", "things", "a thing", "something nice", ""]

    static func question(who: String, what: String, matches: [GiftPerson]) -> GiftDraft.Question? {
        if who.isEmpty { return .who }
        if vague.contains(what.lowercased()) || what.count < 2 { return .what }
        if matches.count > 1 { return .whichPerson(matches.map(\.id)) }
        return nil
    }

    // MARK: Who and what

    /// Ways a sentence says someone wants something, with who before and what after.
    static let wants: [String] = [
        #"\s+(?:said|says|mentioned|told me|was saying|hinted)(?:\s+that)?\s+(?:she|he|they|she's|he's|they're)\s*(?:'d|would|'s|is|was|were)?\s*(?:really\s+|quite\s+)?(?:like|love|want|wants|fancy|fancies|need|needs|after|keen on|wanting|hoping for)\s+"#,
        #"\s+(?:said|says|mentioned|told me|hinted)(?:\s+that)?\s+"#,
        #"\s*(?:'d|would)\s+(?:really\s+|quite\s+)?(?:like|love)\s+"#,
        #"\s+(?:wants|needs|fancies|is after|is keen on|is hoping for|has asked for|asked for|wished for|wishes for|is into|likes the look of|has her eye on|has his eye on|has their eye on)\s+"#
    ]

    /// Who wants it, and what they want, when the sentence says both.
    static func split(_ line: String) -> (who: String?, what: String?) {
        // "Gift idea for Gran: a teapot", "For Sam: Lego".
        if let match = groups(#"^(?i:(?:a\s+)?(?:gift|present)?\s*(?:idea\s+)?for)\s+(.+?)\s*[:,-]\s+(.+)$"#, line) {
            return (match[0], match[1])
        }
        for pattern in wants {
            if let match = groups("^(.+?)" + "(?i:" + pattern + ")(.+)$", line) { return (match[0], match[1]) }
        }
        // "A blue scarf for Mum", "Lego for Sam's birthday".
        if let match = groups(#"^(.+?)\s+(?i:for)\s+(\p{Lu}[\p{L}'-]*(?:\s+\p{Lu}[\p{L}'-]*)?)(?:'s?\s+(.+))?$"#, line) {
            let rest = match.count > 2 && !match[2].isEmpty ? match[0] + " for " + match[2] : match[0]
            return (match[1], rest)
        }
        return (nil, line)
    }

    /// "I'd love a teapot" in a message: what the sender wants.
    static func firstPerson(_ line: String) -> String? {
        groups(#"^(?i:(?:oh,?\s+)?(?:i'd|i would|i'd really|i would really|i really)\s+(?:like|love)|i\s+(?:want|need|fancy)|i'm\s+(?:after|hoping for)|would love|could do with)\s+(.+)$"#, line)?.first
    }

    static func cleanWho(_ text: String) -> String {
        var who = text.trimmingCharacters(in: .whitespaces)
        // "My mum" is Mum, "my friend Priya" is Priya.
        if let match = groups(#"^(?i:my|our)\s+(?:friend|neighbour|colleague|cousin)\s+(.+)$"#, who) { who = match[0] }
        if let match = groups(#"^(?i:my|our)\s+(.+)$"#, who) { who = match[0].prefix(1).uppercased() + match[0].dropFirst() }
        // "Mum, at lunch," and "Sam yesterday".
        who = who.replacingOccurrences(of: #"(?i)\s*,.*$|\s+(?:yesterday|today|last\s+\w+|earlier|at\s+\w+)$"#, with: "",
                                       options: .regularExpression)
        return who.trimmingCharacters(in: .whitespaces)
    }

    // MARK: Details

    struct Details {
        var what: String
        var size: String?
        var colour: String?
        var pricePence: Int?
        var saidAt: Date?
        var occasion: GiftOccasion?
    }

    /// What it is, with its size, colour, price, occasion and when it was said taken out of the words.
    static func details(of text: String, now: Date, calendar: Calendar) -> Details {
        var what = text
        var details = Details(what: "")
        let (said, rest) = whenSaid(in: what, now: now, calendar: calendar)
        details.saidAt = said
        what = rest
        // What it's for.
        let occasions: [(String, GiftOccasion)] = [
            (#"(?i)[,\s]+for\s+(?:her|his|their|my|our|your|the)?\s*birthday\b"#, .birthday),
            (#"(?i)[,\s]+for\s+(?:christmas|xmas)\b"#, .christmas),
            (#"(?i)[,\s]+for\s+(?:her|his|their|my|our|the)?\s*(anniversary|retirement|graduation|wedding|christening|mother's day|father's day|valentine's day|eid|diwali|hanukkah)\b"#, .other(""))
        ]
        for (pattern, occasion) in occasions {
            guard let range = what.range(of: pattern, options: .regularExpression) else { continue }
            if case .other = occasion, let name = groups(pattern, String(what[range]))?.first {
                details.occasion = .other(name.prefix(1).uppercased() + name.dropFirst())
            } else {
                details.occasion = occasion
            }
            what.removeSubrange(range)
            break
        }
        // A price: "about £30", "for £24.99".
        let pricePattern = #"(?i)[,\s]*(?:\(|-\s*)?(?:which\s+is\s+|it's\s+|costs?\s+|about\s+|around\s+|roughly\s+|for\s+|at\s+|under\s+|less\s+than\s+|up\s+to\s+)?(?:£\s?\d{1,5}(?:\.\d{2})?|\b\d{1,5}(?:\.\d{2})?\s?(?:pounds|quid)\b)\)?"#
        if let range = what.range(of: pricePattern, options: .regularExpression) {
            details.pricePence = GiftPrice.pence(in: String(what[range]))
            what.removeSubrange(range)
        }
        // A size: "size 12", "in a medium", "age 7-8".
        let sizePattern = #"(?i)[,\s]*(?:in\s+)?(?:a\s+)?(?:size\s+(\d{1,2}(?:\.5)?|xxs|xs|s|m|l|xl|xxl|xxxl|small|medium|large|extra\s+large)|(?:age|ages|aged)\s+(\d{1,2}\s?-\s?\d{1,2}(?:\s*(?:years|yrs))?|\d{1,2})|\bin\s+(?:a\s+)?(small|medium|large|xs|xl|xxl))\b"#
        if let range = what.range(of: sizePattern, options: .regularExpression),
           let size = groups(sizePattern, String(what[range]))?.first(where: { !$0.isEmpty }) {
            let upper = ["xxs", "xs", "s", "m", "l", "xl", "xxl", "xxxl"].contains(size.lowercased())
            details.size = upper ? size.uppercased() : size.lowercased().replacingOccurrences(of: " ", with: "")
            if (try? NSRegularExpression(pattern: #"^\d"#))?.firstMatch(in: size, range: NSRange(size.startIndex..., in: size)) != nil,
               String(what[range]).lowercased().contains("age") {
                details.size = "age " + details.size!
            }
            what.removeSubrange(range)
        }
        // "for her", "if you're stuck", "again".
        what = what.replacingOccurrences(of: #"(?i)[,\s]+(?:for\s+(?:her|him|them|me)|if\s+you're\s+stuck|at\s+some\s+point|one\s+day|please)\b.*$"#,
                                         with: "", options: .regularExpression)
        what = what.trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:!?-"))
        // Not "a", "some" or "one of those" at the front.
        what = what.replacingOccurrences(of: #"(?i)^(?:a\s+new|an\s+new|some\s+new|one\s+of\s+those|one\s+of\s+the|a|an|some|another|new)\s+"#, with: "",
                                         options: .regularExpression)
        details.what = what.trimmingCharacters(in: .whitespaces)
        details.colour = ProfileText.folded(details.what).split { !$0.isLetter }.map(String.init).first(where: GiftWords.colours.contains)
        return details
    }

    /// When it was said, "yesterday" or "last week", and the words without it.
    static func whenSaid(in text: String, now: Date, calendar: Calendar) -> (Date?, String) {
        let today = calendar.startOfDay(for: now)
        let times: [(String, Int)] = [(#"\byesterday\b"#, -1), (#"\blast\s+week\b"#, -7), (#"\blast\s+month\b"#, -30),
                                      (#"\bthe\s+other\s+day\b"#, -3), (#"\btoday\b"#, 0)]
        for (pattern, days) in times where text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil {
            let rest = text.replacingOccurrences(of: #"(?i),?\s*"# + pattern + #",?"#, with: "", options: .regularExpression)
            return (calendar.date(byAdding: .day, value: days, to: today), rest.trimmingCharacters(in: .whitespaces))
        }
        return (nil, text)
    }

    /// The capture groups of the first match, in order, "" for one that didn't take part.
    static func groups(_ pattern: String, _ text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (1..<match.numberOfRanges).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
    }
}

extension GiftSentence {
    /// A gift idea in something shared, such as "I'd love a teapot" in a message, or nil when nothing
    /// in it says someone would like something. Offered, and kept only when you add it (rule 4). At
    /// most one: the first line that says so in so many words.
    public static func found(in text: String, book: GiftBook, now: Date = Date(), calendar: Calendar = .current) -> GiftDraft? {
        for line in text.split(whereSeparator: \.isNewline).prefix(40) {
            // "Priya: I'd love a teapot", as a chat is copied.
            var words = ProfileText.oneLine(String(line).replacingOccurrences(of: "\u{2019}", with: "'"))
            var sender: String?
            if let match = groups(#"^(?:\[[^\]]{1,40}\]\s*)?(\p{Lu}[\p{L}' -]{0,40}):\s+(.+)$"#, words) {
                sender = match[0]
                words = match[1]
            }
            guard words.count <= 200 else { continue }
            let trimmed = words.trimmingCharacters(in: CharacterSet(charactersIn: " .!"))
            let says = firstPerson(trimmed) != nil || saysTheyWant(trimmed)
            guard says else { continue }
            let draft = read(words, book: book, sender: sender, source: .sharedMessage, now: now, calendar: calendar)
            // Something to give, not "I'd like to go" or "I want you to ring me".
            guard !vague.contains(draft.what.lowercased()), draft.what.count >= 2,
                  draft.what.range(of: #"^(?i:to|you|that|it)\b"#, options: .regularExpression) == nil else { continue }
            return draft
        }
        return nil
    }

    /// "Mum said she'd like a blue scarf", "Sam wants a scooter": not every "said" is a wish.
    static func saysTheyWant(_ line: String) -> Bool {
        [wants[0], wants[2], wants[3]].contains { groups("^(.+?)(?i:" + $0 + ")(.+)$", line) != nil }
    }
}
