import Foundation

// What a day asks of a family, read from words someone handed over: what to wear, bring, pay and sign, when
// to be there and where. Plain code (rule 12), on what Capture and Mail already read. Nothing here is kept:
// it goes on the event as short lines in its own notes (`EventLines`), on the person's Save, so everyone who
// has the calendar has it, and it is read back live from there (rule 6).

public struct DayDetails: Codable, Sendable, Hashable {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        case wear, bring, pay, sign

        /// The label its line in an event's notes starts with.
        public var label: String {
            switch self {
            case .wear: "Wear"
            case .bring: "Bring"
            case .pay: "Pay"
            case .sign: "Sign"
            }
        }
    }

    /// The most things of one kind, and the longest one: a line, not the letter over again.
    public static let mostItems = 8
    public static let longestItem = 48

    public var wear: [String]
    public var bring: [String]
    public var pay: [String]
    public var sign: [String]
    /// When to be there, when that is before it starts.
    public var beThereBy: Date?
    /// Where it is, when the words say so plainly.
    public var place: String?

    public init(wear: [String] = [], bring: [String] = [], pay: [String] = [], sign: [String] = [],
                beThereBy: Date? = nil, place: String? = nil) {
        self.wear = wear
        self.bring = bring
        self.pay = pay
        self.sign = sign
        self.beThereBy = beThereBy
        self.place = place
    }

    public static let none = DayDetails()
    public var isEmpty: Bool { self == .none }

    enum CodingKeys: String, CodingKey { case wear, bring, pay, sign, beThereBy, place }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        wear = (try? c.decodeIfPresent([String].self, forKey: .wear)) ?? []
        bring = (try? c.decodeIfPresent([String].self, forKey: .bring)) ?? []
        pay = (try? c.decodeIfPresent([String].self, forKey: .pay)) ?? []
        sign = (try? c.decodeIfPresent([String].self, forKey: .sign)) ?? []
        beThereBy = try? c.decodeIfPresent(Date.self, forKey: .beThereBy)
        place = try? c.decodeIfPresent(String.self, forKey: .place)
    }

    public func items(_ kind: Kind) -> [String] {
        switch kind {
        case .wear: wear
        case .bring: bring
        case .pay: pay
        case .sign: sign
        }
    }

    /// Adds things of a kind, each once, up to the most.
    public mutating func add(_ items: [String], to kind: Kind) {
        var kept = self.items(kind)
        for item in items where !item.isEmpty && kept.count < Self.mostItems {
            guard !kept.contains(where: { $0.caseInsensitiveCompare(item) == .orderedSame }) else { continue }
            kept.append(item)
        }
        switch kind {
        case .wear: wear = kept
        case .bring: bring = kept
        case .pay: pay = kept
        case .sign: sign = kept
        }
    }

    /// Everything to get ready, in the order it is said: "fairy outfit, a drink, £2, the trip form to sign".
    public var things: [String] {
        wear + bring + pay.map { "\($0) to pay" } + sign.map { "\($0) to sign" }
    }

    /// The line on a card: "Wear: fairy outfit. Bring: a drink, a towel." Nil with nothing to get ready.
    public var line: String? {
        let parts = Kind.allCases.compactMap { kind -> String? in
            let items = self.items(kind)
            return items.isEmpty ? nil : "\(kind.label): \(items.joined(separator: ", "))."
        }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }
}

/// Reads `DayDetails` from a letter, a message or a screenshot's text.
public enum DayDetailsReader {
    /// - Parameter start: when the day it is about starts, for "15 minutes before". Nil, or an all-day start,
    ///   gives no time to be there by.
    public static func read(_ text: String, start: Date? = nil, isAllDay: Bool = false, calendar: Calendar) -> DayDetails {
        var details = DayDetails.none
        for line in CaptureReader.lines(in: String(text.prefix(CaptureReader.maxCharacters))) {
            guard !SecurityCodes.isSecurityLine(line) else { continue }
            let plain = line.replacingOccurrences(of: "\u{2019}", with: "'")
            for (kind, items) in things(in: plain) { details.add(items, to: kind) }
            if details.place == nil { details.place = place(in: plain) }
            if details.beThereBy == nil, let start, !isAllDay {
                details.beThereBy = ArriveBy.time(in: plain, start: start, calendar: calendar)
            }
        }
        return details
    }

    /// The drafts one capture gave, each with what the words around it ask for. A draft's words are its own line
    /// and those after it, up to the next dated one. With one draft they are all of it, so "Please wear yellow"
    /// above the date counts too.
    public static func adding(to drafts: [CaptureDraft], from text: String, calendar: Calendar) -> [CaptureDraft] {
        guard !drafts.isEmpty else { return drafts }
        let lines = CaptureReader.lines(in: text)
        let places = drafts.map { draft in lines.firstIndex(of: draft.line) }
        return drafts.enumerated().map { index, draft in
            var draft = draft
            let words: String
            if drafts.count == 1 {
                words = text
            } else if let from = places[index] {
                // Two drafts can come from lines in any order, such as a brain's: the next line after this one.
                let until = places.compactMap { $0 }.filter { $0 > from }.min() ?? lines.count
                words = lines[from..<until].joined(separator: "\n")
            } else {
                words = draft.line
            }
            let found = read(words, start: draft.start, isAllDay: draft.isAllDay, calendar: calendar)
            draft.details = found.isEmpty ? nil : found
            return draft
        }
    }

    // MARK: Things

    /// What a sentence tells people to do, and what follows. Checked in this order, and each kind's words are
    /// cut at the next one's.
    private static let asks: [(kind: DayDetails.Kind, pattern: String)] = [
        (.wear, "\\b(?:dress(?:ed)?(?:\\s+up)?\\s+(?:as|in)|come\\s+(?:as|in)|wear|dress\\s+code(?:\\s+is)?)\\b\\s*:?\\s*(.+)$"),
        (.bring, "\\b(?:bring(?:\\s+(?:along|in|with\\s+(?:you|them)))?\\s*:?|pack(?=\\s+(?:a|an|your|their|some)\\b)|(?:you|they|children|everyone|each\\s+child)(?:'ll|\\s+will)\\s+need|remember\\s+(?:your|their)|send\\s+(?:in|them\\s+with|your\\s+child\\s+with))\\s+(.+)$"),
        (.sign, "\\b(?:sign(?:\\s+and\\s+return)?|fill\\s+in|complete(?:\\s+and\\s+return)?|return)\\s*:?\\s+((?:the\\s+|your\\s+|a\\s+|an\\s+|this\\s+|their\\s+)?(?:\\w+\\s+){0,3}(?:form|slip|consent|permission|waiver)s?)\\b")
    ]

    /// Said about a day where everyone wears something, with nothing after it to read.
    private static let outfitDays: [(pattern: String, item: String)] = [
        ("\\b(?:non[- ]uniform|own[- ]clothes|home[- ]clothes|mufti)\\s+day\\b", "own clothes"),
        ("\\bfancy[- ]dress\\b", "fancy dress"),
        ("\\bpyjama\\s+day\\b", "pyjamas"),
        ("\\bchristmas\\s+jumper\\s+day\\b", "Christmas jumper")
    ]

    static func things(in line: String) -> [(kind: DayDetails.Kind, items: [String])] {
        var found: [(kind: DayDetails.Kind, items: [String])] = []
        for ask in asks {
            guard let m = CaptureReader.match(ask.pattern, in: line), let rest = m.string(1),
                  !isRefused(before: m.range.lowerBound, in: line) else { continue }
            var items = list(rest, kind: ask.kind)
            // "Bring £2 and a drink": the money is to pay, the rest to bring.
            let money = items.filter(isAmount)
            if ask.kind == .bring, !money.isEmpty {
                items.removeAll(where: isAmount)
                found.append((.pay, money))
            }
            if !items.isEmpty { found.append((ask.kind, items)) }
        }
        if !found.contains(where: { $0.kind == .wear }) {
            for day in outfitDays {
                guard let m = CaptureReader.match(day.pattern, in: line),
                      !isRefused(before: m.range.lowerBound, in: line) else { continue }
                found.append((.wear, [day.item]))
                break
            }
        }
        if !found.contains(where: { $0.kind == .pay }), let price = Self.price(in: line) { found.append((.pay, [price])) }
        return found
    }

    /// "Please don't bring nuts", "no need to wear uniform": the words just before turn it round.
    private static func isRefused(before index: String.Index, in line: String) -> Bool {
        let before = String(line[..<index].suffix(40))
        return before.range(of: "(?:\\bdon't|\\bdo not|\\bno need(?: for \\w+)?(?: to)?|\\bneedn't|\\bneed not|\\bnot|\\bnever|\\bwithout|\\bnor)\\s+(?:need\\s+to\\s+|have\\s+to\\s+)?$",
                            options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// "The trip costs £12", "please pay £4.50", "a £1 donation". Never a prize or a sum raised.
    private static func price(in line: String) -> String? {
        let amount = "(£\\s?\\d{1,4}(?:\\.\\d{2})?)"
        let patterns = ["\\b(?:pay|costs?|cost\\s+is|price(?:\\s+is)?|payment\\s+of|charge\\s+of|donation\\s+of|contribution\\s+of|send)\\b[^£.]{0,30}" + amount,
                        amount + "\\s+(?:donation|contribution|each|per\\s+child|a\\s+child|per\\s+person|entry)\\b"]
        for pattern in patterns {
            guard let m = CaptureReader.match(pattern, in: line), !isRefused(before: m.range.lowerBound, in: line) else { continue }
            return m.string(1)?.replacingOccurrences(of: " ", with: "")
        }
        return nil
    }

    static func isAmount(_ item: String) -> Bool {
        item.range(of: "^£\\s?\\d+(?:\\.\\d{2})?$", options: .regularExpression) != nil
    }

    /// Where a list of things stops: a day or a time, why, or the next thing asked.
    private static let ends: String = "(?:\\s+(?:on|by|from|until|before|at|this|next)\\s+(?:\\d|(?:mon|tues?|wednes|thurs?|fri|satur|sun)(?:day)?\\b|the\\s+(?:day|morning|night)\\b|today|tomorrow|noon|week)"
        + "|\\s+(?:so|because|as|if|when|which|unless|while|since)\\b"
        // "A fairy outfit to ballet", but "something to share" and "a snack for lunch".
        + "|\\s+(?:to|for)\\s+(?!(?:share|eat|drink|wear|use|play|show|swap|sit|change|spare|lunch|snack|break)\\b)"
        + "|\\s*(?:,|and|,\\s*and)?\\s*(?:please\\s+)?\\b(?:wear|bring|pay|sign|return|arrive|come|be\\s+there|meet|we|they|you|there)\\b"
        + "|\\s*(?:[!?;(\u{2013}\u{2014}]|\\.(?!\\d))|\\s+-\\s)"

    /// Words that show it isn't a thing at all: "come in through the side gate", "wear to school".
    private static let notThings: Set<String> = ["at", "through", "via", "by", "to", "from", "before", "after", "for", "on", "until", "it", "them", "that",
                                                 "this", "what", "whatever", "soon", "early", "when", "if", "someone", "with", "back", "part", "more"]

    /// "a fairy outfit and wings, please" as ["fairy outfit", "wings"].
    static func list(_ text: String, kind: DayDetails.Kind) -> [String] {
        var text = text
        if let end = text.range(of: ends, options: [.regularExpression, .caseInsensitive]) { text = String(text[..<end.lowerBound]) }
        return text
            .replacingOccurrences(of: "\\s+(?:and|&|plus)\\s+", with: ", ", options: [.regularExpression, .caseInsensitive])
            .split(separator: ",")
            .compactMap { clean(String($0)) }
            .prefix(DayDetails.mostItems)
            .map { $0 }
    }

    /// One thing, without "your" or "please". Nil when what is left isn't one.
    static func clean(_ text: String) -> String? {
        var words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        let openings: Set<String> = ["a", "an", "the", "your", "their", "his", "her", "some", "any", "in", "as", "please"]
        while words.count > 1, let first = words.first?.lowercased(), openings.contains(first) { words.removeFirst() }
        while let last = words.last?.lowercased(), ["please", "too", "also", "in", "along"].contains(last) { words.removeLast() }
        // "Return the signed slip": the form, which is what is there to sign.
        while words.count > 1, let first = words.first?.lowercased(), ["signed", "completed"].contains(first) { words.removeFirst() }
        guard let first = words.first?.lowercased(), !notThings.contains(first) else { return nil }
        let item = words.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:!?\"'"))
        guard item.count > 1, item.count <= DayDetails.longestItem, words.count <= 7,
              item.rangeOfCharacter(from: .letters) != nil || isAmount(item),
              item.range(of: "https?:|www\\.|@", options: [.regularExpression, .caseInsensitive]) == nil else { return nil }
        return item
    }

    // MARK: Where

    /// "Venue: Town Hall", "now at the Leisure Centre", "will be held in the Main Hall". Nil when a day, a time or
    /// anything else follows.
    static func place(in line: String) -> String? {
        let labelled = "^\\s*(?:where|venue|location|place|meeting\\s+point|address)(?:\\s*:|\\s+[\u{2013}-])\\s*(.+)$"
        let said = "\\b(?:moved\\s+to|(?:is|are)\\s+now\\s+(?:at|in)|now\\s+(?:be\\s+)?(?:held\\s+)?(?:at|in)|(?:will\\s+be|be|is|are)\\s+held\\s+(?:at|in)|tak(?:es|ing)\\s+place\\s+(?:at|in))\\s+(?:the\\s+)?((?-i:[A-Z])[^.;!?]*)"
        if let m = CaptureReader.match(labelled, in: line), let found = m.string(1) { return cleanPlace(found) }
        if let m = CaptureReader.match(said, in: line), let found = m.string(1) { return cleanPlace(found) }
        return nil
    }

    private static func cleanPlace(_ text: String) -> String? {
        var text = text
        let end = "\\s*(?:,\\s*)?\\b(?:on|from|at|until|instead|because|as|so|and|with)\\b.*$"
        if let range = text.range(of: end, options: [.regularExpression, .caseInsensitive]), range.lowerBound > text.startIndex {
            text = String(text[..<range.lowerBound])
        }
        let place = text.trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:"))
        // A day or a time after "moved to" is when, not where.
        let when = "^(?:\\d|(?:mon|tues|wednes|thurs|fri|satur|sun)day|january|february|march|april|may|june|july|august|september|october|november|december|noon|next|tomorrow)\\b"
        guard place.count > 2, place.count <= 80, place.range(of: when, options: [.regularExpression, .caseInsensitive]) == nil,
              place.range(of: "https?:|www\\.|@", options: [.regularExpression, .caseInsensitive]) == nil else { return nil }
        return place
    }
}
