import Foundation

// My books, said or typed in the conversation (30 Dec 2026), read by plain code on the device before any brain is
// asked: "I've finished The Quiet Harbour, loved it", "What did I read last summer?", "What should I read next?".
// It is only read once they have started My books, and what it reads goes to no brain and isn't kept with the
// conversation. What they thought is kept as they said it, word for word. Stars are only ever the ones they gave:
// "loved it" is never turned into a number.

/// A stretch of days: "last summer", from the first of June to the first of September.
public struct BookSpan: Sendable, Hashable {
    /// Stamps, as `MealDay` writes them. The first counts and the last doesn't.
    public var from: String
    public var to: String
    /// "last summer", "in 2025".
    public var label: String

    public init(from: String, to: String, label: String) {
        self.from = from
        self.to = to
        self.label = label
    }

    private static let months = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"]
    /// The month each season starts in.
    private static let seasons: [String: Int] = ["spring": 3, "summer": 6, "autumn": 9, "winter": 12]

    public static func year(_ year: Int, label: String? = nil) -> BookSpan {
        BookSpan(from: "\(year)-01-01", to: "\(year + 1)-01-01", label: label ?? "in \(year)")
    }

    /// Reads "last summer", "this year", "in June", "in 2025" or "in June 2025". Nothing at all is this year.
    public static func read(_ words: String, now: Date, calendar: Calendar) -> BookSpan? {
        let today = calendar.dateComponents([.year, .month], from: now)
        guard let thisYear = today.year, let thisMonth = today.month else { return nil }
        var words = words.split(separator: " ").map(String.init)
        words.removeAll { ["in", "during", "over", "the", "so", "far"].contains($0) }
        func span(_ year: Int, _ month: Int, months count: Int, _ label: String) -> BookSpan {
            let last = month - 1 + count
            func stamp(_ year: Int, _ month: Int) -> String { "\(year)-" + (month < 10 ? "0" : "") + "\(month)-01" }
            return BookSpan(from: stamp(year, month), to: stamp(year + last / 12, last % 12 + 1), label: label)
        }
        if words.isEmpty || words == ["this", "year"] { return year(thisYear, label: "this year") }
        if words == ["last", "year"] { return year(thisYear - 1, label: "last year") }
        if words == ["this", "month"] { return span(thisYear, thisMonth, months: 1, "this month") }
        if words == ["last", "month"] {
            return thisMonth == 1 ? span(thisYear - 1, 12, months: 1, "last month") : span(thisYear, thisMonth - 1, months: 1, "last month")
        }
        if words.count == 1, let given = Int(words[0]), (1900...2200).contains(given) { return year(given) }
        if words.count == 2, words[0] == "this" || words[0] == "last", let month = seasons[words[1]] {
            // The latest one that has started, and for "last" one that is over too.
            var start = thisYear
            if month > thisMonth { start -= 1 }
            if words[0] == "last", (thisYear - start) * 12 + thisMonth < month + 3 { start -= 1 }
            return span(start, month, months: 3, words.joined(separator: " "))
        }
        guard let first = words.first, let month = months.firstIndex(of: first).map({ $0 + 1 }) else { return nil }
        let name = SearchShield.capitalisedFirst(first)
        if words.count == 1 { return span(month > thisMonth ? thisYear - 1 : thisYear, month, months: 1, "in \(name)") }
        if words.count == 2, let given = Int(words[1]), (1900...2200).contains(given) { return span(given, month, months: 1, "in \(name) \(given)") }
        return nil
    }
}

public enum BookAsk: Sendable, Hashable {
    /// Read, being read, wanted or given up, as it was said. Not sure: it may not be a book, so it is asked about.
    case log(Book, sure: Bool)
    /// What they thought of one that is here, word for word, or stars, or both.
    case thought(Book.ID, words: String?, halfStars: Int?)
    /// "What did I think of The Quiet Harbour?"
    case whatIThought(Book.ID)
    /// The same, for one that isn't here.
    case notHere(String)
    case span(BookSpan)
    case by(String)
    case stars(atLeast: Int)
    case mentioning(String)
    case next, reading, wanted
    /// "My books": the way in, whether or not they have started.
    case open
    /// "Not now", to "How was it?".
    case leaveIt

    /// "My books", which works before they have started it as well.
    public static func opens(_ text: String) -> Bool { openings.contains(plain(text)) }

    /// - Parameter asked: the book "How was it?" has just been asked of, when that was the last thing said.
    public static func read(_ text: String, shelf: MyBooks, asked: Book.ID? = nil, now: Date, calendar: Calendar) -> BookAsk? {
        guard text.count <= Book.maxOpinion else { return nil }
        let said = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Each letter for a letter, so a place in this is the same place in what was said.
        let line = String(said.map { character -> Character in
            if character == "\u{2019}" || character == "\u{2018}" { return "'" }
            return character.isWhitespace ? " " : character
        })
        guard !line.isEmpty, line.count == said.count else { return nil }
        if opens(line) { return .open }
        if let question = readQuestion(line, shelf: shelf, now: now, calendar: calendar) { return question }
        if let logged = readLog(line, said: said, shelf: shelf, now: now, calendar: calendar) { return logged }
        if let thought = readThought(line, said: said, shelf: shelf) { return thought }
        guard let asked, shelf.book(asked) != nil else { return nil }
        return readAnswer(line, said: said, about: asked)
    }

    // MARK: Questions

    private static let openings: Set<String> = ["my books", "open my books", "show my books", "show me my books", "log my books", "start my books",
                                                "keep track of my books", "i want to keep track of my books", "i d like to keep track of my books"]
    private static let nexts: Set<String> = ["what should i read next", "what shall i read next", "what can i read next", "what do i read next", "what to read next",
                                             "what should i read", "what shall i read", "what s next to read", "what book should i read next", "which book should i read next",
                                             "what book next", "pick me a book", "pick a book for me", "choose me a book", "choose a book for me", "find me a book from my list"]
    private static let readings: Set<String> = ["what am i reading", "what am i reading now", "what am i reading at the moment", "what book am i reading",
                                                "what books am i reading", "which book am i reading", "what book am i on"]
    private static let wants: Set<String> = ["what do i want to read", "what s on my reading list", "what s on my want to read list", "my reading list",
                                             "show me my reading list", "show my reading list", "read me my reading list", "what s on my to read list"]

    /// Small letters, one space between words and nothing else.
    static func plain(_ text: String) -> String {
        var words = ProfileText.folded(text).replacingOccurrences(of: "\u{2019}", with: "'").split { !$0.isLetter && !$0.isNumber }.map(String.init)
        while let last = words.last, ["please", "inglenook", "ingle"].contains(last) { words.removeLast() }
        while let first = words.first, ["hey", "inglenook", "ingle", "please", "so", "and"].contains(first) { words.removeFirst() }
        return words.joined(separator: " ")
    }

    private static func readQuestion(_ line: String, shelf: MyBooks, now: Date, calendar: Calendar) -> BookAsk? {
        let words = plain(line)
        if nexts.contains(words) { return .next }
        if readings.contains(words) { return .reading }
        if wants.contains(words) { return .wanted }
        if let found = groups(#"^(?:hey |so |and )?what did i (?:think|say|make|write) (?:of|about) (.+?)[?.! ]*$"#, line)?[0] {
            let title = unquoted(found)
            if let book = shelf.find(title: title) { return .whatIThought(book.id) }
            if let split = titleAndAuthor(title), let book = shelf.find(title: split.title, author: split.author) { return .whatIThought(book.id) }
            return looksLikeATitle(title) && title.contains(" ") ? .notHere(title) : nil
        }
        if let found = groups(#"^(?:hey |so |and )?(?:did i (?:like|enjoy|love|finish|read)|have i (?:read|finished)) (.+?)[?.! ]*$"#, line)?[0],
           let book = shelf.find(title: unquoted(found)) { return .whatIThought(book.id) }
        let read = groups(#"^(?:what|which|how many) books? (?:did i (?:read|finish)|have i (?:read|finished))(?: (.+))?$"#, words)
            ?? groups(#"^what (?:did i|have i) read(?: (.+))?$"#, words)
        if let rest = read?[0] {
            if let span = BookSpan.read(rest, now: now, calendar: calendar) { return .span(span) }
            if let author = groups(#"^by (.+)$"#, rest)?[0] { return .by(author) }
            return nil
        }
        if let author = groups(#"^(?:which|what|how many) (?:of )?(.+?)(?: s)? books have i read$"#, words)?[0], author != "my" { return .by(author) }
        if ["what are my favourite books", "my favourite books", "show me my favourite books", "which books did i like best"].contains(words) { return .stars(atLeast: 9) }
        if let count = groups(#"^(?:what|which|show me)(?: are)?(?: my)?(?: books?)? (?:did i give |have i given |i gave )?(three|four|five|3|4|5) stars?(?: books?)?(?: to)?$"#, words)?[0],
           let whole = numbers[count] { return .stars(atLeast: whole * 2) }
        if let found = groups(#"^(?:which|what)(?: of my)? books? (?:did i say (?:was |were |is )?(?:about )?|mentions? |has |have |was about |were about )(.+)$"#, words)?[0] {
            return .mentioning(found)
        }
        if let found = groups(#"^(?:search|look in|look through) my books for (.+)$"#, words)?[0] ?? groups(#"^(?:find|search for|look for) (.+) in my books$"#, words)?[0] {
            return .mentioning(found)
        }
        return nil
    }

    // MARK: Logging

    /// How surely words such as "I'm reading" are about a book.
    private enum Clarity {
        /// They name reading or books themselves.
        case clear
        /// Written as a title, what follows is one: "I've finished".
        case likely
        /// It could as well be a class or a diet: "I've started". Asked about, unless it is here or says who wrote it.
        case weak
    }

    private struct Opening {
        let pattern: String
        let state: BookState
        let clarity: Clarity
    }

    private static let lead = #"^(?:(?:so|well|oh|right|and|ok|okay),? )?"#
    private static let have = lead + #"(?:i've|i have|ive|i) (?:just |finally |now |also )*"#
    private static let am = lead + #"(?:i'm|i am|im) (?:just |now |currently |still |also )*"#

    private static let opening: [Opening] = [
        Opening(pattern: have + #"(?:finished|got to the end of) (?:reading|listening to) (.+)$"#, state: .finished, clarity: .clear),
        Opening(pattern: have + #"(?:finished|got to the end of|read|listened to) (.+)$"#, state: .finished, clarity: .likely),
        Opening(pattern: lead + #"(?:just |finally )*finished (?:reading )?(.+)$"#, state: .finished, clarity: .likely),
        Opening(pattern: am + #"(?:reading|re-?reading) (.+)$"#, state: .reading, clarity: .clear),
        Opening(pattern: am + #"(?:listening to|(?:half ?way|part ?way) through) (.+)$"#, state: .reading, clarity: .weak),
        Opening(pattern: have + #"(?:started|begun|picked up) (?:reading|listening to) (.+)$"#, state: .reading, clarity: .clear),
        Opening(pattern: have + #"(?:started|begun) (.+)$"#, state: .reading, clarity: .weak),
        Opening(pattern: lead + #"(?:i want|i'd like|i would like|i'd love|i would love) to read (.+)$"#, state: .wantToRead, clarity: .clear),
        Opening(pattern: lead + #"(?:please )?(?:add|put) (.+?) (?:to|on|onto|in) my (?:reading list|reading pile|to[- ]read list|want to read list|book list|books to read|books)[.!]?$"#,
                state: .wantToRead, clarity: .clear),
        Opening(pattern: have + #"(?:stopped|gave up|given up) (?:on )?reading (.+)$"#, state: .gaveUp, clarity: .clear),
        Opening(pattern: have + #"(?:(?:gave|given) up on|abandoned|couldn't finish|didn't finish) (.+)$"#, state: .gaveUp, clarity: .weak)
    ]

    private static func readLog(_ line: String, said: String, shelf: MyBooks, now: Date, calendar: Calendar) -> BookAsk? {
        // "I've finished The Quiet Harbour?" is a question. One at the end of what they thought isn't.
        guard !line.hasSuffix("?") || line.dropLast().contains(where: { ".!,;".contains($0) }) else { return nil }
        for opening in Self.opening {
            guard let range = ranges(opening.pattern, line)?.first ?? nil else { continue }
            let start = line.distance(from: line.startIndex, to: range.lowerBound), length = line.distance(from: range.lowerBound, to: range.upperBound)
            let rest = String(line[range]), restSaid = String(said.dropFirst(start).prefix(length))
            guard let draft = Said(rest, said: restSaid, shelf: shelf, now: now, calendar: calendar) else { continue }
            guard let sure = draft.isSure(opening.clarity) else { continue }
            var book = Book(title: draft.title, author: draft.author, state: opening.state, halfStars: draft.halfStars, opinion: draft.opinion,
                            format: draft.format, lentBy: draft.lentBy, recommendedBy: draft.recommendedBy)
            switch opening.state {
            case .reading: book.startedOn = draft.day
            case .finished, .gaveUp: book.finishedOn = draft.day
            case .wantToRead: break
            }
            return .log(book, sure: sure)
        }
        return nil
    }

    /// What came after "I've finished": the title, who wrote it, and whatever else was said with it.
    private struct Said {
        var title = ""
        var author: String?
        var opinion: String?
        var halfStars: Int?
        var format: BookFormat?
        var lentBy: String?
        var recommendedBy: String?
        var day: String?
        /// One already here.
        var isKnown = false

        /// - Parameters: the words, and the same as they were said, a letter for a letter.
        init?(_ words: String, said: String, shelf: MyBooks, now: Date, calendar: Calendar) {
            var lead = words.prefix { " \"'\u{201C}".contains($0) }.count
            for start in ["the audiobook of ", "a book called ", "the book called ", "the book "] where words.dropFirst(lead).lowercased().hasPrefix(start) {
                if start.contains("audio") { format = .audio }
                lead += start.count
                break
            }
            let text = String(words.dropFirst(lead)), original = String(said.dropFirst(lead))
            guard !text.isEmpty else { return nil }
            var known = BookAsk.known(text, shelf: shelf)
            let from = known?.count ?? 0
            let end = Self.endOfTitle(text, from: from)
            var head = String(text.prefix(end)).trimmingCharacters(in: Self.edges)
            readWhole(&head, now: now, calendar: calendar)
            // A title of one word could be a person: "I've started Emma on solids" is about no book.
            if let one = known, !one.book.title.contains(" "), head.count > one.count, !head.dropFirst(one.count).lowercased().hasPrefix(" by ") { known = nil }
            let tail = Self.words(String(original.dropFirst(end)))
            readTail(tail, now: now, calendar: calendar)
            if let known {
                isKnown = true
                title = known.book.title
                let more = head.dropFirst(known.count)
                author = known.book.author ?? (more.lowercased().hasPrefix(" by ") ? BookAsk.titleAndAuthor(head)?.author.map(BookWords.tidied) : nil)
            } else {
                if let split = BookAsk.titleAndAuthor(head) {
                    head = split.title
                    author = split.author.map(BookWords.tidied)
                }
                let bare = BookAsk.unquoted(head)
                title = BookWords.tidied(bare)
                wasTidied = title != bare
            }
            guard title.contains(where: { $0.isLetter || $0.isNumber }), title.count <= Book.maxTitle else { return nil }
            if !isKnown, author == nil, Self.isNoBook(head) { return nil }
        }

        /// True when it is surely a book, false when it should be asked about, and nil when it is likely something else.
        func isSure(_ clarity: Clarity) -> Bool? {
            if isKnown || author != nil { return true }
            let titled = BookAsk.looksLikeATitle(title) && !wasTidied
            let saysHow = opinion.map(BookAsk.isAnOpinion) == true
            if titled, clarity == .clear || (clarity == .likely && (saysHow || title.contains(" "))) { return true }
            let saysMore = saysHow || halfStars != nil || format != nil || lentBy != nil || recommendedBy != nil
            return titled || saysMore || clarity == .clear ? false : nil
        }

        /// Said with no capitals, so nothing says it is a title.
        private var wasTidied = false

        private static let edges = CharacterSet(charactersIn: " ,.;:!-\u{2013}\u{2014}")

        /// Where the title, and what goes with it, stops and what they thought starts.
        private static let ends = [
            // A sentence of its own. "Mr. Fell" and "J. Reed" aren't the end of one.
            #"(?<!\bMr)(?<!\bMrs)(?<!\bDr)(?<!\bSt)(?<!\b\p{Lu})[.!;] +"#,
            #" [\x{2013}\x{2014}-] (?=[a-z])"#,
            #", *(?=(?:(?:and|but) )?(?:[Ii]|[Ii]'\w+|[Ii]t|[Ii]t's|so|too|far too|very|really|absolutely|not|loved|liked|hated|enjoyed|adored|didn't|couldn't|wasn't|what an?|such an?|a bit|bit|brilliant|great|good|ok|okay|boring|slow|wonderful|amazing|beautiful|terrible|awful|fantastic|lovely|funny|sad|moving|gripping|dull|disappointing|best|worst|my favourite|made|would|wouldn't|\d[\d.\x{00BD}]*|one|two|three|four|five|half) ?\b)"#,
            #", *(?=\p{Lu}[\p{L}']*(?: \p{Lu}[\p{L}']*)? (?:lent|recommended) )"#,
            #", *(?=[Mm]y \p{L}+ (?:lent|recommended) )"#,
            #", *(?=(?:lent|recommended|borrowed) )"#,
            #" (?:and|but) (?=(?:[Ii]|it|it's) )"#,
            #" (?=(?:I |i |I've |i've )?(?:(?:really|absolutely|just|quite) )*(?:loved|liked|hated|enjoyed|adored|didn't like|couldn't put) it\b)"#,
            #" (?=it (?:was|wasn't) )"#,
            #" (?=(?:[0-5](?:\.\d+)?|one|two|three|four|five)(?: and a half)? (?:stars?|out of (?:five|5))\b)"#,
            #" (?=[0-5](?:\.\d+)? ?/ ?5\b)"#
        ]

        private static func endOfTitle(_ text: String, from count: Int) -> Int {
            let start = text.index(text.startIndex, offsetBy: min(count, text.count))
            var end = text.count
            for pattern in ends {
                guard let regex = try? NSRegularExpression(pattern: pattern),
                      let match = regex.firstMatch(in: text, options: [.withTransparentBounds], range: NSRange(start..., in: text)),
                      let range = Range(match.range, in: text) else { continue }
                end = min(end, text.distance(from: text.startIndex, to: range.lowerBound))
            }
            return end
        }

        /// What they thought, without the comma or the "and" that joined it on. Nothing else is touched.
        private static func words(_ text: String) -> String {
            var words = text.trimmingCharacters(in: .whitespacesAndNewlines)
            words = String(words.drop { " ,.;!-\u{2013}\u{2014}".contains($0) })
            if words.hasPrefix("and ") { words = String(words.dropFirst(4)) }
            return words
        }

        /// What is said with a title and isn't part of it: "on my Kindle", "yesterday", "which Gran lent me".
        private mutating func readWhole(_ head: inout String, now: Date, calendar: Calendar) {
            var isChanged = true
            while isChanged {
                isChanged = false
                func cut(_ pattern: String) -> [String]? {
                    guard let found = BookAsk.ranges(pattern, head), let whole = BookAsk.ranges("(" + pattern + ")", head)?.first ?? nil else { return nil }
                    let parts = found.map { $0.map { String(head[$0]) } ?? "" }
                    let left = String(head[..<whole.lowerBound]).trimmingCharacters(in: Self.edges)
                    guard !left.isEmpty else { return nil }
                    head = left
                    return parts
                }
                if let parts = cut(#",? (today|yesterday|last night|this morning|this afternoon|this evening|tonight|(?:on |last )(?:monday|tuesday|wednesday|thursday|friday|saturday|sunday))$"#),
                   let when = parts.first {
                    day = day ?? Self.day(when, now: now, calendar: calendar)
                    isChanged = true
                } else if let parts = cut(#",? (?:on|as an?) (?:my |the )?(kindle|audio ?book|audible|audio|paperback|hardback|e-?book|e-?reader)$"#), let kind = parts.first {
                    format = format ?? Self.format(kind)
                    isChanged = true
                } else if let parts = cut(#",? (?:which |that )((?:my )?[\p{L}'-]+(?: [\p{L}'-]+)?) (lent|recommended|told)(?: (?:it|me|to|about))*$"#), parts.count == 2 {
                    from(parts[0], how: parts[1])
                    isChanged = true
                } else if let parts = cut(#",? (lent|recommended|borrowed)(?: to me)? (?:by|from) ((?:my )?[\p{L}'-]+(?: [\p{L}'-]+)?)$"#), parts.count == 2 {
                    from(parts[1], how: parts[0])
                    isChanged = true
                }
            }
        }

        private mutating func readTail(_ tail: String, now: Date, calendar: Calendar) {
            guard tail.contains(where: { $0.isLetter || $0.isNumber }) else { return }
            let plain = tail.replacingOccurrences(of: "\u{2019}", with: "'")
            halfStars = BookStars.read(plain)
            var left = BookStars.removed(from: plain)
            // A name with a capital, or "my sister", so "it lent me hope" is nobody.
            let someone = #"((?:[Mm]y [\p{L}']+|\p{Lu}[\p{L}']+(?: \p{Lu}[\p{L}']+)?))"#
            if let parts = BookAsk.groups(someone + #" (lent|recommended) (?:it|me)(?: it)?(?: to me)?"#, plain, matchesCase: true), parts.count == 2, parts[0] != "It" {
                from(parts[0], how: parts[1])
                left = left.replacingOccurrences(of: parts[0], with: "")
            } else if let parts = BookAsk.groups(#"\b(lent|[Rr]ecommended|borrowed|Lent|Borrowed)(?: to me)? (?:by|from) "# + someone, plain, matchesCase: true), parts.count == 2 {
                from(parts[1], how: parts[0].lowercased())
                left = left.replacingOccurrences(of: parts[1], with: "")
            }
            if let kind = BookAsk.groups(#"^(?:on|as an?) (?:my |the )?(kindle|audio ?book|audible|audio|paperback|hardback|e-?book)[.!]?$"#, plain)?[0] {
                format = format ?? Self.format(kind)
                return
            }
            if let when = Self.day(BookAsk.plain(plain), now: now, calendar: calendar) {
                day = day ?? when
                return
            }
            // Only stars, or only who it came from, isn't something they thought.
            let empty: Set<String> = ["i", "d", "ve", "gave", "give", "it", "a", "an", "and", "to", "me", "by", "from", "lent", "recommended", "borrowed", "it's", "s", "out", "of"]
            guard !Set(BookAsk.plain(left).split(separator: " ").map(String.init)).isSubset(of: empty) else { return }
            opinion = tail
        }

        private mutating func from(_ who: String, how: String) {
            let name = SearchShield.capitalisedFirst(who.hasPrefix("my ") || who.hasPrefix("My ") ? String(who.dropFirst(3)) : who)
            if how == "lent" || how == "borrowed" { lentBy = lentBy ?? name } else { recommendedBy = recommendedBy ?? name }
        }

        private static func format(_ word: String) -> BookFormat {
            let word = word.lowercased()
            if word.hasPrefix("audi") { return .audio }
            return ["paperback", "hardback"].contains(word) ? .paper : .kindle
        }

        private static func day(_ words: String, now: Date, calendar: Calendar) -> String? {
            func ago(_ days: Int) -> String? { calendar.date(byAdding: .day, value: -days, to: now).map { MealDay.stamp($0, calendar: calendar) } }
            let words = words.lowercased()
            if ["today", "this morning", "this afternoon", "this evening", "tonight"].contains(words) { return ago(0) }
            if ["yesterday", "last night"].contains(words) { return ago(1) }
            let names = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
            guard words.hasPrefix("on ") || words.hasPrefix("last "), let name = words.split(separator: " ").last.map(String.init),
                  let weekday = names.firstIndex(of: name) else { return nil }
            // The last one there was: said on a Tuesday, "on Tuesday" is a week ago.
            let back = (calendar.component(.weekday, from: now) - 1 - weekday + 7) % 7
            return ago(back == 0 ? 7 : back)
        }

        private static let never: Set<String> = [
            "it", "this", "that", "them", "these", "those", "more", "less", "a lot", "lots", "everything", "nothing", "something", "anything", "one", "another",
            "another one", "a book", "my book", "the book", "books", "more books", "a good book", "a great book", "the news", "the paper", "the papers", "the newspaper",
            "a newspaper", "a magazine", "the instructions", "the menu", "the recipe", "the post", "the letter", "the letters", "the meter", "the gas meter", "the email",
            "the emails", "emails", "a letter", "work", "dinner", "lunch", "breakfast", "tea", "here", "now", "both", "all of them", "the whole thing", "the message",
            "the messages", "the news today", "music", "the radio", "a podcast", "the washing", "the ironing", "the shopping", "the dishes", "the washing up", "at last"
        ]
        private static let neverStarts = ["to ", "about ", "up ", "too ", "more ", "less ", "your ", "my ", "our ", "their ", "through ", "in ", "out ", "and ", "with ",
                                          "for ", "some ", "at ", "on ", "off ", "all ", "it ", "that ", "a story to ", "stories", "a book ", "an article", "articles", "work ", "doing ", "making ", "cooking "]

        private static func isNoBook(_ head: String) -> Bool {
            let folded = ProfileText.folded(head)
            if never.contains(folded) { return true }
            return !BookAsk.looksLikeATitle(head) && neverStarts.contains { folded.hasPrefix($0) }
        }
    }

    // MARK: What they thought

    /// "I loved The Quiet Harbour", "The Quiet Harbour was slow to start", "Four stars for The Quiet Harbour".
    /// Only for one that is here, and only with a title of two words or more: Emma could be anybody.
    private static func readThought(_ line: String, said: String, shelf: MyBooks) -> BookAsk? {
        guard !line.hasSuffix("?"), !shelf.books.isEmpty else { return nil }
        func known(_ words: String) -> (book: Book, count: Int)? { Self.known(unquoted(words), shelf: shelf, twoWords: true) }
        if let rest = groups(#"^(?:i |i've )?(?:(?:really|absolutely|quite|just) )*(?:loved|liked|hated|enjoyed|adored|didn't like|didn't enjoy) (.+)$"#, line)?[0], let book = known(rest)?.book {
            return .thought(book.id, words: said, halfStars: BookStars.read(line))
        }
        if let stars = BookStars.read(line), let rest = groups(#"^(?:.*\bfor|(?:i'd |i |i would )?(?:give|gave|rate)) (.+)$"#, line)?[0] ?? Optional(line), let book = known(rest)?.book {
            return .thought(book.id, words: nil, halfStars: stars)
        }
        if let (book, count) = known(line) {
            let rest = plain(String(unquoted(line).dropFirst(count)))
            guard ["was ", "is ", "wasn t ", "isn t ", "made me ", "had ", "felt "].contains(where: { rest.hasPrefix($0) }) else { return nil }
            return .thought(book.id, words: said, halfStars: BookStars.read(line))
        }
        return nil
    }

    /// A book here whose title these words start with, the longest first, and how many letters it took.
    static func known(_ words: String, shelf: MyBooks, twoWords: Bool = false) -> (book: Book, count: Int)? {
        guard let start = words.first.map({ ProfileText.folded(String($0)) }) else { return nil }
        var best: (book: Book, count: Int)?
        for book in shelf.books {
            // The first letter first: a list may hold thousands, and this is asked of everything they say.
            guard let first = book.title.first, ProfileText.folded(String(first)) == start else { continue }
            var titles = [book.title]
            if let cut = book.title.firstIndex(where: { $0 == ":" || $0 == "(" }) { titles.append(String(book.title[..<cut]).trimmingCharacters(in: .whitespaces)) }
            for title in titles where title.count > (best?.count ?? 0) && title.count <= words.count && (!twoWords || title.contains(" ")) {
                // "Emma's coat" isn't the book.
                if let next = words.dropFirst(title.count).first, next.isLetter || next.isNumber || next == "'" || next == "\u{2019}" { continue }
                let straight = title.replacingOccurrences(of: "\u{2019}", with: "'")
                if ProfileText.folded(String(words.prefix(title.count))) == ProfileText.folded(straight) { best = (book, title.count) }
            }
        }
        return best
    }

    private static let refusals: Set<String> = ["no", "nope", "not now", "no thanks", "no thank you", "skip", "skip it", "nothing", "never mind", "leave it", "later"]
    /// Words that start a question or something to do, so not an answer to "How was it?".
    private static let commands: Set<String> = [
        "what", "whats", "when", "who", "whos", "where", "which", "how", "why", "can", "could", "will", "shall", "should", "is", "are", "do", "does", "did", "have", "has",
        "add", "remind", "put", "set", "turn", "play", "tell", "show", "open", "call", "text", "email", "start", "stop", "cancel", "read", "buy", "order", "book", "find", "search",
        "delete", "move", "make", "send", "thanks", "thank", "cheers", "good", "hello", "hi", "hey", "yes", "yeah", "ok", "okay"
    ]

    private static func readAnswer(_ line: String, said: String, about book: Book.ID) -> BookAsk? {
        let words = plain(line)
        if refusals.contains(words) { return .leaveIt }
        guard !line.hasSuffix("?"), let first = words.split(separator: " ").first.map(String.init) else { return nil }
        let stars = BookStars.read(line)
        // "Good, but too long" and "OK in the end" are answers; "Good morning" and "OK" aren't.
        let opens = commands.contains(first) && !(["good", "ok", "okay", "yes", "yeah"].contains(first) && words.contains(" ") && !words.hasPrefix("good morning") && !words.hasPrefix("good night"))
        guard stars != nil || !opens else { return nil }
        let left = plain(BookStars.removed(from: line)).split(separator: " ").map(String.init)
        let isOnlyStars = stars != nil && Set(left).isSubset(of: ["i", "d", "gave", "give", "it", "a", "would", "about", "maybe", "probably"])
        return .thought(book, words: isOnlyStars ? nil : said, halfStars: stars)
    }

    // MARK: Reading words

    static func isAnOpinion(_ words: String) -> Bool {
        let line = " " + plain(words) + " "
        return [" loved ", " liked ", " hated ", " enjoyed ", " adored ", " like it ", " enjoy it ", " put it down ", " it was ", " wasn t ", " brilliant ", " boring ", " slow ",
                " wonderful ", " amazing ", " beautiful ", " terrible ", " awful ", " fantastic ", " lovely ", " gripping ", " dull ", " disappointing ", " ending ", " favourite "]
            .contains { line.contains($0) }
    }

    private static let small: Set<String> = ["a", "an", "the", "and", "or", "but", "of", "in", "on", "to", "for", "at", "by", "with", "from", "is", "as", "who", "de", "la"]

    /// Written as titles are, with capitals: "The Quiet Harbour", and not "the washing".
    static func looksLikeATitle(_ text: String) -> Bool {
        let words = text.split { !$0.isLetter && !$0.isNumber && $0 != "'" && $0 != "\u{2019}" }.map(String.init)
        guard let first = words.first, words.contains(where: { $0.first?.isUppercase == true }) else { return false }
        return first.first?.isLowercase != true && words.dropFirst().allSatisfy { $0.first?.isLowercase != true || small.contains($0) }
    }

    /// What follows "by" when it isn't a person: "by the sea", "by candlelight".
    private static let nobody: Set<String> = ["the", "a", "an", "my", "me", "you", "us", "this", "that", "now", "then", "myself", "himself", "herself", "tomorrow", "tonight", "heart",
                                              "accident", "chance", "night", "day", "sea", "candlelight", "moonlight"]

    /// "The Quiet Harbour by Nora Fell". Nil when what follows "by" doesn't look like a person.
    static func titleAndAuthor(_ text: String) -> (title: String, author: String?)? {
        guard let by = text.range(of: " by ", options: [.backwards, .caseInsensitive]) else { return nil }
        let title = unquoted(String(text[..<by.lowerBound])), author = String(text[by.upperBound...]).trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:!"))
        let words = author.split(separator: " ").map(String.init)
        guard !title.isEmpty, let first = words.first, (1...6).contains(words.count), !author.contains(where: \.isNumber),
              !nobody.contains(first.lowercased()) else { return nil }
        // "The House by Water" said with capitals names nobody; "by nora fell" said without is likely one.
        guard words.count > 1 || !looksLikeATitle(title) || first.first?.isUppercase == true else { return nil }
        return (title, author)
    }

    static func unquoted(_ text: String) -> String {
        text.trimmingCharacters(in: CharacterSet(charactersIn: " \"\u{201C}\u{201D}'\u{2018}\u{2019},.;:!"))
    }

    static let numbers = ["one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "1": 1, "2": 2, "3": 3, "4": 4, "5": 5]

    static func ranges(_ pattern: String, _ text: String, matchesCase: Bool = false) -> [Range<String.Index>?]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: matchesCase ? [] : [.caseInsensitive]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (1..<max(match.numberOfRanges, 1)).map { Range(match.range(at: $0), in: text) }
    }

    /// What each bracket of a pattern found, empty for one that found nothing.
    static func groups(_ pattern: String, _ text: String, matchesCase: Bool = false) -> [String]? {
        ranges(pattern, text, matchesCase: matchesCase).map { found in found.map { $0.map { String(text[$0]) } ?? "" } }
    }
}

/// Stars as people say them: "four and a half stars", "4/5", "five out of five". In halves, from 1 to 10.
public enum BookStars {
    private static let pattern = #"\b(half a|[0-5](?:\.\d{1,2})?|one|two|three|four|five)( ?\x{00BD}| and a half)?[ -]?(?:stars?\b|out of (?:five|5)\b|/ ?5\b)"#

    public static func read(_ text: String) -> Int? {
        if let drawn = drawn(text) { return drawn }
        guard let parts = BookAsk.groups(pattern, text), let first = parts.first?.lowercased() else { return nil }
        if first == "half a" { return 1 }
        guard let whole = BookAsk.numbers[first].map(Double.init) ?? Double(first) else { return nil }
        return halves(whole + (parts.count > 1 && !parts[1].isEmpty ? 0.5 : 0))
    }

    /// 9 for 4.5, and for 4.25, which some apps allow. Nil for none.
    public static func halves(_ stars: Double) -> Int? {
        guard stars.isFinite, stars > 0, stars <= 5 else { return nil }
        return min(max(Int((stars * 2).rounded()), 1), 10)
    }

    /// "★★★★½".
    private static func drawn(_ text: String) -> Int? {
        let full = text.filter { $0 == "\u{2605}" || $0 == "\u{2B50}" }.count
        guard (1...5).contains(full) else { return nil }
        let half = text.contains("\u{2605}\u{00BD}") || text.contains("\u{2605}\u{2BE8}")
        return min(full * 2 + (half ? 1 : 0), 10)
    }

    static func removed(from text: String) -> String {
        text.replacingOccurrences(of: pattern, with: " ", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "[\\x{2605}\\x{2606}\\x{2B50}\\x{00BD}]", with: " ", options: .regularExpression)
    }
}

extension BookWords {
    private static let small: Set<String> = ["a", "an", "the", "and", "or", "but", "of", "in", "on", "to", "for", "at", "by", "with", "from"]

    /// A title or a name said with no capitals, as dictation often writes one: "the quiet harbour" becomes "The Quiet
    /// Harbour". One with a capital in it, or all in capitals as on a spine, keeps to what it says.
    static func tidied(_ text: String) -> String {
        let text = ProfileText.oneLine(text)
        let isShouted = text.count > 4 && !text.contains(where: \.isLowercase)
        guard isShouted || !text.contains(where: \.isUppercase) else { return text }
        let words = text.lowercased().split(separator: " ").map(String.init)
        return words.enumerated().map { place, word in
            place > 0 && small.contains(word) ? word : SearchShield.capitalisedFirst(word)
        }.joined(separator: " ")
    }
}
