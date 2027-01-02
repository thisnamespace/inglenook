import Foundation

// Web search's privacy shield (Michael's decisions of 25 Dec 2026). A search sends only the words
// that are searched for, cleaned on the device in three steps, and nothing else from the vault:
//   1. Plain code (this file) replaces every known name and nickname with a description that
//      Profiles' cloud setting allows ("a 9-year-old who likes swimming"), and removes addresses,
//      postcodes, phone numbers, emails, dates of birth and account numbers. An amount of money
//      goes too, unless it is in words the user typed or said in Ask (`ownWords`): a price you
//      search for stays, and one from anywhere else doesn't (Michael's answer 96, 27 Dec 2026).
//      It also makes named schools, clubs, hospitals and workplaces general (`ShieldPlaces.swift`)
//      and takes out health words unless they describe a place or a product (`ShieldHealth.swift`).
//   2. Apple's on-device model points at anything left: other names, schools, workplaces, health
//      details. Plain code takes those words out, so it can never add one.
//   3. Plain code checks the result again (`SearchShield.check`). If any step fails, nothing goes.
// Wording rule: say "names and contact details removed", never "anonymous".

/// A kind of detail the shield took out. The Sent log keeps these with the text that was sent.
public enum ShieldDetail: String, Codable, Sendable, CaseIterable, Comparable {
    case name, address, postcode, phone, email, birthDate, accountNumber
    /// A password, a PIN, a security code or a sign-in link. It is taken out, and never put back (rule 13).
    case secret
    /// An amount of money. Only Apple's on-device model may see one (Michael, 27 Dec 2026), so the
    /// cloud shield always takes it out. Web search's shield leaves a typed search's price alone.
    case amount
    // Found by plain code when it knows the words, and by Apple's on-device model, step 2.
    case otherName, school, club, medicalPlace, workplace, health, other

    public static func < (lhs: ShieldDetail, rhs: ShieldDetail) -> Bool {
        (allCases.firstIndex(of: lhs) ?? 0) < (allCases.firstIndex(of: rhs) ?? 0)
    }

    /// "a name", for "Removed: a name and a postcode".
    public var phrase: String {
        switch self {
        case .name: "a family name"
        case .address: "an address"
        case .postcode: "a postcode"
        case .phone: "a phone number"
        case .email: "an email address"
        case .birthDate: "a date of birth"
        case .accountNumber: "an account number"
        case .secret: "a password or a code"
        case .amount: "an amount of money"
        case .otherName: "another name"
        case .school: "a school"
        case .club: "a club"
        case .medicalPlace: "a hospital or surgery"
        case .workplace: "a workplace"
        case .health: "a health detail"
        case .other: "another personal detail"
        }
    }

    /// True for the kinds plain code always finds, and checks for again before anything is sent.
    /// Schools, clubs, hospitals, workplaces and health words it finds when it knows the words.
    public var plainCode: Bool {
        switch self {
        case .name, .address, .postcode, .phone, .email, .birthDate, .accountNumber, .secret, .amount: true
        case .otherName, .school, .club, .medicalPlace, .workplace, .health, .other: false
        }
    }

    /// "a family name, a postcode and a school", or nil for none.
    public static func sentence(_ details: [ShieldDetail]) -> String? {
        let phrases = Array(Set(details)).sorted().map(\.phrase)
        guard let last = phrases.last else { return nil }
        return phrases.count == 1 ? last : phrases.dropLast().joined(separator: ", ") + " and " + last
    }
}

/// Someone the family knows by name, and what a search may say about them instead.
public struct ShieldPerson: Sendable, Hashable {
    /// Every name and nickname, as typed: "Isla Okafor", "Izzy".
    public var names: [String]
    /// The first mention: "a 9-year-old who likes swimming", or "a child" when ages may not be shown.
    public var description: String
    /// Later mentions, and the possessive: "the 9-year-old".
    public var shortDescription: String
    /// What Apple's on-device model sees instead, in step 2: "my child", "a relative" or "someone".
    /// Plain, so the model can't reword a description, and no age, so a child's age beside
    /// "someone" doesn't trip its safety checks.
    public var mask: String

    public init(names: [String], description: String, shortDescription: String? = nil, mask: String = "someone") {
        self.names = names
        self.description = description
        self.shortDescription = shortDescription ?? description
        self.mask = mask
    }

    /// The words a mask may be, which step 2's findings never take out.
    public static let maskWords: Set<String> = ["someone", "child", "relative"]
}

/// What a step of the shield made of the text.
public struct ShieldedText: Sendable, Hashable {
    public var text: String
    public var removed: [ShieldDetail]

    public init(text: String, removed: [ShieldDetail]) {
        self.text = text
        self.removed = Array(Set(removed)).sorted()
    }
}

public enum SearchShield {
    /// The longest search the shield passes. A spoken question is far shorter.
    public static let maxLength = 300

    // MARK: Step 1

    /// Replaces known names, then removes contact details. `places` are the home area and any saved
    /// home address, which are removed wherever they appear.
    /// - Parameter omitPeople: leave out who the search is for, because a health word stays in it.
    ///   Set by itself when plain code keeps a health word such as "autism friendly".
    /// - Parameter ownWords: the user typed or said these words themselves in Ask, so a price in
    ///   them is theirs to search for and stays. False for anything else, such as words from Siri
    ///   or a Shortcut, and then every amount of money goes.
    /// - Parameter placeWords: words the user marked as places, which are never misheard names.
    public static func scrub(_ text: String, people: [ShieldPerson], places: [String] = [],
                             now: Date = Date(), calendar: Calendar = .current, omitPeople: Bool = false,
                             ownWords: Bool = false, placeWords: PlaceWords = .none, keepingSchools: Bool = false) -> ShieldedText {
        // Contact details first, so a name inside an email address doesn't break the address up.
        let (cleaned, details) = removingDetails(from: normalised(text), places: places, now: now, calendar: calendar,
                                                 ownWords: ownWords)
        var removed = details
        // Named places before names, so "St James's Hospital" is "a hospital", not someone's.
        let (placed, kinds) = generalisingPlaces(in: cleaned, keepingSchools: keepingSchools)
        removed += kinds
        var health = removingHealth(from: placed)
        // The person's own search keeps its health words, and loses whoever it names.
        let staysAsAsked = ownWords && !health.keptDescribing && (health.removed || omitPeople)
        if staysAsAsked { health.text = placed } else if health.removed { removed.append(.health) }
        let omit = omitPeople || health.keptDescribing || staysAsAsked
        let who = omit ? people.map { ShieldPerson(names: $0.names, description: removedMark) } : people
        var (named, foundName) = replacingNames(in: health.text, people: who, placeWords: placeWords)
        if foundName { removed.append(.name) }
        if omit { named = staysAsAsked ? withoutNames(named) : withoutWhoItsFor(named) }
        return ShieldedText(text: tidied(named), removed: removed)
    }

    // MARK: Step 3

    /// Every kind of plain-code detail still in the text: empty when it may be sent.
    /// - Parameter ownWords: as for `scrub`: an amount of money in the user's own words isn't found.
    /// - Parameter placeWords: as for `scrub`.
    public static func check(_ text: String, people: [ShieldPerson], places: [String] = [],
                             now: Date = Date(), calendar: Calendar = .current, ownWords: Bool = false,
                             placeWords: PlaceWords = .none, keepingSchools: Bool = false) -> [ShieldDetail] {
        var found: [ShieldDetail] = []
        let text = normalised(text)
        if replacingNames(in: text, people: people, placeWords: placeWords).found { found.append(.name) }
        found += removingDetails(from: text, places: places, now: now, calendar: calendar, ownWords: ownWords).found
        found += generalisingPlaces(in: text, keepingSchools: keepingSchools).found
        if !ownWords, hasPersonalHealth(text) { found.append(.health) }
        return Array(Set(found)).sorted()
    }

    /// Words in `output` that weren't in `input`. Apple's model may take words away or swap a detail
    /// for a general word ("a school"), never add anything else, so any other new word stops the send.
    public static func addedWords(from input: String, to output: String) -> [String] {
        let before = Set(words(in: normalised(input)).map(folded))
        var added: [String] = []
        for word in words(in: normalised(output)).map(folded) where !before.contains(word) && !generalWords.contains(word) {
            if !added.contains(word) { added.append(word) }
        }
        return added
    }

    /// The words Apple's model may put in place of a detail it takes out.
    public static let generalWords: Set<String> = [
        "a", "an", "the", "some", "someone", "someone's", "somebody", "person", "people", "local", "nearby", "near", "me", "my",
        "our", "their", "them", "they", "child", "children", "kid", "kids", "adult", "friend", "friends",
        "relative", "family", "school", "primary", "secondary", "nursery", "college", "university",
        "work", "workplace", "office", "employer", "company", "job", "medical", "condition", "health",
        "illness", "doctor", "clinic", "hospital", "area", "town", "place", "in", "at", "for", "of", "with", "and"
    ]

    // MARK: Names

    /// The text with every known name and nickname replaced, and whether any was.
    static func replacingNames(in text: String, people: [ShieldPerson], placeWords: PlaceWords = .none) -> (text: String, found: Bool) {
        let entries = nameEntries(people)
        guard !entries.isEmpty else { return (text, false) }
        let pieces = tokens(text)
        var output = ""
        var found = false
        var mentioned = Set<Int>()
        var index = 0
        let wordIndices = pieces.indices.filter { pieces[$0].isWord }
        var position = 0  // into wordIndices
        while index < pieces.count {
            let piece = pieces[index]
            guard piece.isWord, position < wordIndices.count, wordIndices[position] == index else {
                output += piece.text
                index += 1
                continue
            }
            // "Percy Pig" is a sweet, whoever in the family is called Percy.
            let brand = WellKnownNames.length(at: position, in: wordIndices.map { pieces[$0].text }, entries: entries)
            if brand > 0 {
                let last = wordIndices[position + brand - 1]
                output += pieces[index...last].map(\.text).joined()
                index = last + 1
                position += brand
                continue
            }
            if let match = longestMatch(at: position, words: wordIndices.map { pieces[$0].text }, entries: entries, placeWords: placeWords) {
                found = true
                var match = match
                // A surname straight after a first name: "Isla Okafur" is one person.
                let gapAfter = wordIndices[position + match.length - 1] + 1
                if match.person != nil, position + match.length < wordIndices.count, gapAfter < pieces.count, pieces[gapAfter].text == " ",
                   let next = longestMatch(at: position + match.length, words: wordIndices.map { pieces[$0].text }, entries: entries, placeWords: placeWords),
                   next.length == 1, next.surname, next.person == nil || next.person == match.person {
                    match.length += 1
                    match.possessive = next.possessive
                }
                let lastPiece = wordIndices[position + match.length - 1]
                let before = position > 0 ? folded(pieces[wordIndices[position - 1]].text) : ""
                let afterArticle = ["a", "an", "the", "my", "our", "your", "his", "her", "their", "some"].contains(before)
                var replacement: String
                if let person = match.person {
                    let first = !mentioned.contains(person)
                    mentioned.insert(person)
                    let base = match.possessive || !first ? people[person].shortDescription : people[person].description
                    replacement = match.possessive ? possessive(base) : base
                } else {
                    // A surname the family shares: "the Okafors'" is "the family's", "the Okafors" is "the
                    // family", and "Okafor family" is "family".
                    let owns = match.possessive && match.apostrophe
                    let next = lastPieceIndexAfter(wordIndices, position + match.length).map { folded(pieces[$0].text) }
                    if !owns, next == "family" || next == "family's" {
                        replacement = ""
                    } else {
                        replacement = owns ? (afterArticle ? "family's" : "the family's") : (afterArticle ? "family" : "the family")
                    }
                }
                // "a rose bush" doesn't become "a a 40-year-old bush".
                if afterArticle, match.person != nil {
                    for article in ["a ", "an ", "the "] where replacement.hasPrefix(article) {
                        replacement = String(replacement.dropFirst(article.count))
                        break
                    }
                }
                output += isSentenceStart(pieces, before: index) ? capitalisedFirst(replacement) : replacement
                index = lastPiece + 1
                position += match.length
            } else {
                output += piece.text
                index += 1
                position += 1
            }
        }
        return (output, found)
    }

    static func lastPieceIndexAfter(_ wordIndices: [Int], _ position: Int) -> Int? {
        position < wordIndices.count ? wordIndices[position] : nil
    }

    struct NameEntry {
        /// The name's words, folded.
        var words: [String]
        /// Index into the people, or nil for a surname more than one person has.
        var person: Int?
        /// True when the name is also an ordinary word ("Rose", "Will", "Daisy"), so "roses" isn't
        /// read as "Rose's".
        var ordinary: Bool
        /// A later word of someone's name, such as "Okafor".
        var surname: Bool
    }

    static func nameEntries(_ people: [ShieldPerson]) -> [NameEntry] {
        var phrases: [[String]: Set<Int>] = [:]
        var surnames = Set<String>()
        for (index, person) in people.enumerated() {
            for (order, name) in person.names.enumerated() {
                let parts = words(in: normalised(name)).map(folded).filter { $0.count >= 2 }
                guard !parts.isEmpty else { continue }
                phrases[parts, default: []].insert(index)
                // Each word of the name on its own: "Isla Okafor" is also "Isla" and "Okafor". Not each
                // word of a longer nickname: "Grandad James" makes "James" a name, but not "Grandad".
                if parts.count > 1, order == 0 {
                    for part in parts { phrases[[part], default: []].insert(index) }
                    surnames.formUnion(parts.dropFirst())
                }
            }
        }
        return phrases.map { words, owners in
            NameEntry(words: words, person: owners.count == 1 ? owners.first : nil,
                      ordinary: words.count == 1 && isOrdinaryWord(words[0]),
                      surname: words.count == 1 && surnames.contains(words[0]))
        }
        .sorted { $0.words.count > $1.words.count }
    }

    struct NameMatch {
        var length: Int
        var person: Int?
        var possessive: Bool
        var surname: Bool
        /// Written with an apostrophe, so "Okafors'" is the family's and "Okafors" the family.
        var apostrophe: Bool
    }

    /// The longest known name starting at word `position`: exact in any case, with or without
    /// "'s", or a single word heard slightly wrong. A word marked as a place isn't one heard wrong, but it is
    /// still a name when it is one exactly.
    static func longestMatch(at position: Int, words: [String], entries: [NameEntry], placeWords: PlaceWords = .none) -> NameMatch? {
        // Exact names first, everywhere, so a near match never wins over a real name further on.
        for fuzzy in [false, true] {
            if fuzzy, placeWords.holds(words[position]) { return nil }
            for entry in entries where position + entry.words.count <= words.count {
                if fuzzy && entry.words.count > 1 { continue }
                let slice = Array(words[position..<(position + entry.words.count)])
                guard zip(slice.dropLast(), entry.words.dropLast()).allSatisfy({ folded($0) == $1 }),
                      let heard = slice.last, let wanted = entry.words.last else { continue }
                // The word as heard, then without "'s".
                var forms = [(heard, false)]
                let stripped = stripPossessive(heard, allowBareS: !entry.ordinary)
                if stripped.1 { forms.append(stripped) }
                for (base, owns) in forms {
                    let hit = fuzzy ? isNearName(base, wanted) : folded(base) == wanted
                    if hit {
                        return NameMatch(length: entry.words.count, person: entry.person, possessive: owns,
                                         surname: entry.surname, apostrophe: heard.contains("'"))
                    }
                }
            }
        }
        return nil
    }

    /// "Sam's", "Sams'", "Sam’s" and, for a name that isn't an ordinary word, "Sams".
    static func stripPossessive(_ word: String, allowBareS: Bool) -> (String, Bool) {
        let lower = word.lowercased()
        if lower.hasSuffix("'s") { return (String(word.dropLast(2)), true) }
        if lower.hasSuffix("s'") { return (String(word.dropLast(2)), true) }
        if lower.hasSuffix("'") { return (String(word.dropLast(1)), true) }
        if allowBareS, lower.hasSuffix("s"), lower.count > 3 { return (String(word.dropLast(1)), true) }
        return (word, false)
    }

    /// A word heard slightly wrong for a name: "Isler" for Isla, "Samual" for Samuel. Only a word
    /// written with a capital, as speech writes a name, and never an ordinary word: so "games" is
    /// never James and "Dairy" never Daisy.
    static func isNearName(_ heard: String, _ name: String) -> Bool {
        guard name.count >= 4, heard.count >= 3, let first = heard.first, first.isUppercase else { return false }
        let word = folded(heard)
        guard !isOrdinaryWord(word) else { return false }
        let distance = editDistance(word, name)
        if distance <= (name.count >= 7 ? 2 : 1) { return true }
        return distance <= 2 && soundKey(word) == soundKey(name)
    }

    /// True for an ordinary English word, or one of its plain endings ("games" from "game").
    static func isOrdinaryWord(_ word: String) -> Bool {
        let word = folded(word)
        if ShieldWords.ordinary.contains(word) || everydayWords.contains(word) { return true }
        for ending in ["s", "es", "ed", "ing", "er", "ers", "ly", "y"] where word.hasSuffix(ending) && word.count > ending.count + 2 {
            let stem = String(word.dropLast(ending.count))
            if ShieldWords.ordinary.contains(stem) || everydayWords.contains(stem) { return true }
        }
        return false
    }

    /// Everyday words newer than macOS's word list, that a search may hold with a capital.
    static let everydayWords: Set<String> = [
        "online", "email", "website", "app", "apps", "laptop", "tablet", "iphone", "ipad", "android", "netflix",
        "amazon", "argos", "tesco", "asda", "lidl", "aldi", "boots", "currys", "ikea", "primark", "lego", "nike",
        "adidas", "disney", "pixar", "marvel", "pokemon", "minecraft", "roblox", "fortnite", "nintendo", "xbox",
        "playstation", "trainers", "wellies", "jumper", "hoodie", "onesie", "pushchair", "buggy", "nappies",
        "covid", "satnav", "wifi", "bluetooth", "airpods", "kindle", "spotify", "youtube", "tiktok", "uber",
        "deliveroo", "ocado", "waitrose", "sainsburys", "morrisons", "iceland", "selfridges", "hamleys",
        "smyths", "halfords", "wickes", "screwfix", "dunelm", "matalan", "zara", "uniqlo", "clarks", "schuh"
    ]

    /// Optimal string alignment distance: letters added, taken away, changed or swapped.
    static func editDistance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var d = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in 0...a.count { d[i][0] = i }
        for j in 0...b.count { d[0][j] = j }
        for i in 1...a.count {
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                d[i][j] = min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + cost)
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { d[i][j] = min(d[i][j], d[i - 2][j - 2] + 1) }
            }
        }
        return d[a.count][b.count]
    }

    /// A rough sound of a name, so "Isler" sounds like "Isla" and "Fraya" like "Freya": the first
    /// letter, then the consonants as they are said, doubled ones once.
    static func soundKey(_ word: String) -> String {
        var w = folded(word)
        if w.hasSuffix("er") || w.hasSuffix("ah") { w = String(w.dropLast(2)) + "a" }
        for (from, to) in [("ph", "f"), ("ck", "k"), ("gh", ""), ("ce", "se"), ("ci", "si"), ("cy", "sy"), ("c", "k"),
                           ("q", "k"), ("x", "ks"), ("z", "s"), ("wh", "w"), ("dg", "j"), ("th", "t")] {
            w = w.replacingOccurrences(of: from, with: to)
        }
        guard let first = w.first else { return "" }
        var key = String(first)
        for letter in w.dropFirst() where !"aeiouyhw".contains(letter) {
            if key.last != letter { key.append(letter) }
        }
        return key
    }

    static func possessive(_ phrase: String) -> String {
        phrase.isEmpty ? "" : phrase + "'s"
    }

    // MARK: Contact details

    /// The text with contact details taken out, and the kinds found. Amounts of money go too, with
    /// "under" or "about" before them, unless they are in the user's own words.
    static func removingDetails(from text: String, places: [String], now: Date, calendar: Calendar,
                                ownWords: Bool = false) -> (text: String, found: [ShieldDetail]) {
        var text = spokenDetailsWritten(text)
        var found: [ShieldDetail] = []
        func remove(_ pattern: String, _ detail: ShieldDetail, options: NSRegularExpression.Options = [.caseInsensitive],
                    keep: ((String) -> Bool)? = nil) {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else {
                // One that can't be read can take nothing out, so no words get past it.
                text = removedMark
                found.append(detail)
                return
            }
            let range = NSRange(text.startIndex..., in: text)
            var hits: [NSRange] = []
            for match in regex.matches(in: text, range: range) {
                guard let r = Range(match.range, in: text) else { continue }
                if let keep, keep(String(text[r])) { continue }
                hits.append(match.range)
            }
            guard !hits.isEmpty else { return }
            found.append(detail)
            let mutable = NSMutableString(string: text)
            for hit in hits.reversed() { mutable.replaceCharacters(in: hit, with: " \(removedMark) ") }
            text = mutable as String
        }
        if !ownWords {
            for pattern in amountPatterns { remove(#"(?:\b"# + amountLeadIn + #"\s+)?"# + pattern, .amount) }
        }
        // Emails, written or as said: "sam at example dot com".
        remove(#"[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}"#, .email)
        remove(#"\b[A-Z0-9._-]+\s+at\s+[A-Z0-9-]+(?:\s+dot\s+[A-Z]{2,})+\b"#, .email)
        // Dates of birth: anything said after "born" or "birthday", and any full date already past.
        let datePart = #"(?:\d{1,4}(?:st|nd|rd|th)?|of|the|"# + ordinalWords + "|" + monthPattern + #"|[/.,-])"#
        remove(#"\b(?:born|birthday(?:\s+is|\s+was)?|date\s+of\s+birth(?:\s+is)?|d\.?o\.?b\.?)\s*(?:is|was|on|in)?\s*:?\s*"# + datePart + #"(?:\s*"# + datePart + ")*",
               .birthDate, keep: { phrase in !phrase.contains(where: \.isNumber) && !phrase.containsOrdinal })
        remove(#"\b\d{1,2}[/.-]\d{1,2}[/.-](?:\d{4}|\d{2})\b"#, .birthDate, keep: { !isPast($0, now: now, calendar: calendar) })
        remove(#"\b\d{1,2}(?:st|nd|rd|th)?\s+(?:of\s+)?"# + monthPattern + #",?\s+\d{4}\b"#, .birthDate,
               keep: { !isPast($0, now: now, calendar: calendar) })
        remove(monthPattern + #"\s+\d{1,2}(?:st|nd|rd|th)?,?\s+\d{4}\b"#, .birthDate, keep: { !isPast($0, now: now, calendar: calendar) })
        // National Insurance numbers.
        remove(#"\b[A-CEGHJ-PR-TW-Z]{2}\s?\d{2}\s?\d{2}\s?\d{2}\s?[A-D]\b"#, .accountNumber)
        // Phone numbers: UK and international.
        remove(#"(?:\+|\b00)\s?\d{1,3}[\s().-]*(?:\d[\s().-]*){7,12}\d\b"#, .phone)
        remove(#"\b0(?:[\s().-]*\d){9,10}\b"#, .phone)
        // Sort codes, then any other long run of digits: account, card, NHS or policy numbers.
        remove(#"\bsort\s*code\s*(?:is\s*)?:?\s*\d{2}[\s-]?\d{2}[\s-]?\d{2}\b"#, .accountNumber)
        remove(#"\b\d{2}-\d{2}-\d{2}\b"#, .accountNumber)
        remove(#"\b\d(?:[\s-]?\d){7,}\b"#, .accountNumber)
        // Full postcodes, then a postcode district on its own where it reads as a place.
        remove(#"\b[A-Z]{1,2}[0-9][A-Z0-9]?\s*[0-9][A-Z]{2}\b"#, .postcode, keep: { !isPostcode($0) })
        remove(#"(?<=\b(?:in|near|around|postcode|from|to|at|area|district)\s)[A-Z]{1,2}[0-9][A-Z0-9]?\b"#, .postcode,
               keep: { !isPostcodeArea($0) })
        // A house number and its street, a flat, and the family's own places.
        remove(#"\b(?:flat|apartment|apt|unit)\s+\d+[A-Z]?\b,?"#, .address)
        remove(#"\b\d{1,4}[A-Z]?,?\s+(?:[A-Z][A-Za-z'-]*\s+){1,3}(?i:street|st|road|rd|avenue|ave|lane|ln|close|drive|dr|way|crescent|cres|court|ct|place|pl|grove|gardens|gdns|terrace|hill|park|square|sq|mews|row|walk|view|rise|green|parade|wharf|yard|vale|meadow|meadows|croft|fold|chase)\b"#,
               .address, options: [])
        for place in places {
            var parts = place.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            // "14 Larch Grove" is also "Larch Grove".
            for part in parts {
                let street = part.drop { $0.isNumber || $0 == " " }
                if street.count < part.count, street.count >= 4 { parts.append(String(street)) }
            }
            for part in parts.sorted(by: { $0.count > $1.count }) where part.count >= 3 {
                let pattern = "\\b" + NSRegularExpression.escapedPattern(for: normalised(part)) + "\\b"
                remove(pattern, isPostcode(part) || isPostcodeArea(part) ? .postcode : .address)
            }
        }
        return (text, found)
    }

    /// What of home is private: its street, house and postcode, never its town. The first part of an
    /// address with several is the house or street, whatever it is called ("The Laurels, Leeds"),
    /// unless it is the town the family gave as their home area.
    static func privateParts(area: String, address: String?) -> [String] {
        let area = area.trimmingCharacters(in: .whitespacesAndNewlines)
        var found = !area.isEmpty && isHouseOrCode(area) ? [area] : []
        // "Where I was on 27 December" is Inglenook's own name for a place, not an address.
        guard let address, !address.hasPrefix("Where I was") else { return found }
        let parts = address.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        // "Thornbury, Kent" and "Thornbury, Kent, LS6 1AA" are a town and its county, with no house in them.
        // Taking the town for a house took it out of questions about it (30 Dec 2026).
        let rest = parts.dropFirst()
        let isTownFirst = rest.contains { counties.contains(folded($0)) } && rest.allSatisfy { counties.contains(folded($0)) || isPostcode($0) || isPostcodeArea($0) }
            && parts.first.map { !folded($0).hasPrefix("the ") } == true
        // "Thornbury, Kent" as the home area names the same town as "Thornbury" does.
        let town = area.split(separator: ",").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? area
        for (index, part) in parts.enumerated() where ![area, town].contains(where: { folded($0) == folded(part) }) || isHouseOrCode(part) {
            if (index == 0 && parts.count > 1 && !isTownFirst) || isHouseOrCode(part), !found.contains(part) { found.append(part) }
        }
        return found
    }

    /// True for "14 Larch Grove", "Larch Grove", "Rose Cottage", "LS6" and "LS6 1AA", not for a town.
    static func isHouseOrCode(_ text: String) -> Bool {
        if text.contains(where: \.isNumber) { return true }
        guard let last = words(in: text).last.map(folded), words(in: text).count > 1 else { return false }
        return ["street", "st", "road", "rd", "avenue", "ave", "lane", "ln", "close", "drive", "dr", "way", "crescent", "cres",
                "court", "ct", "place", "grove", "gardens", "gdns", "terrace", "square", "mews", "row", "walk", "view", "rise",
                "parade", "wharf", "yard", "croft", "fold", "chase", "house", "cottage", "lodge", "farm", "barn", "flat", "flats",
                "villa", "bungalow", "apartments"].contains(last)
    }

    /// Number words, for "twenty quid" and "a hundred and fifty pounds".
    private static let numberWords = "a|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety|hundred|thousand|million|and"

    /// Amounts of money, for both shields. "A pound of mince" and "2 pounds of potatoes" are weights
    /// and stay, and so does "12.30", which may be a time.
    static let amountPatterns: [String] = [
        #"[£$€]\s?\d[\d,]*(?:\.\d{1,2})?(?:\s?(?:k|m|bn)\b)?"#,
        #"\b(?:GBP|USD|EUR)\s?\d[\d,]*(?:\.\d{1,2})?"#,
        #"\b\d[\d,]*(?:\.\d{1,2})?\s?(?:pounds?|quid|pence|dollars?|euros?|GBP|USD|EUR)\b(?!\s+of\b)"#,
        #"(?<![\d.,])\d{1,2}p\b"#,
        #"\b(?:"# + numberWords + #")(?:[\s-]+(?:"# + numberWords + #"))*\s+(?:pounds?|quid|pence|dollars?|euros?)\b(?!\s+of\b)"#,
        #"\b(?:fiver|tenner)s?\b"#
    ]

    /// The words that put a price on a search, taken out with it: "wellies under £20" is "wellies".
    static let amountLeadIn = #"(?:under|below|over|above|about|around|roughly|approximately|less than|more than|up to|no more than|at most|costing|priced at|for|at)"#

    /// Where a detail was taken out, until `tidied` closes the gap.
    static let removedMark = "\u{1F}"

    static let ordinalWords = "(?:first|second|third|fourth|fifth|sixth|seventh|eighth|ninth|tenth|eleventh|twelfth|thirteenth|fourteenth|fifteenth|sixteenth|seventeenth|eighteenth|nineteenth|twentieth|thirtieth|twenty[\\s-]?(?:first|second|third|fourth|fifth|sixth|seventh|eighth|ninth)|thirty[\\s-]?first)"

    static let monthPattern = "(?:jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sep(?:t(?:ember)?)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)"

    /// Postcode areas in the UK: the letters a postcode starts with.
    static let postcodeAreas: Set<String> = Set("""
    AB AL B BA BB BD BF BH BL BN BR BS BT BX CA CB CF CH CM CO CR CT CV CW DA DD DE DG DH DL DN DT DY E EC EH EN EX \
    FK FY G GL GU GY HA HD HG HP HR HS HU HX IG IM IP IV JE KA KT KW KY L LA LD LE LL LN LS LU M ME MK ML N NE NG NN \
    NP NR NW OL OX PA PE PH PL PO PR RG RH RM S SA SE SG SK SL SM SN SO SP SR SS ST SW SY TA TD TF TN TQ TR TS TW UB \
    W WA WC WD WF WN WR WS WV YO ZE
    """.split(separator: " ").map(String.init))

    static func isPostcode(_ text: String) -> Bool {
        let compact = text.uppercased().filter { !$0.isWhitespace }
        guard compact.count >= 5, compact.count <= 7 else { return false }
        return isPostcodeArea(String(compact.dropLast(3)))
    }

    static func isPostcodeArea(_ text: String) -> Bool {
        let compact = text.uppercased().filter { !$0.isWhitespace }
        let letters = String(compact.prefix { $0.isLetter })
        let rest = compact.dropFirst(letters.count)
        guard postcodeAreas.contains(letters), let digit = rest.first, digit.isNumber, rest.count <= 2 else { return false }
        return rest.dropFirst().allSatisfy { $0.isNumber || $0.isLetter }
    }

    /// The year as dates are written in English, whatever calendar the device keeps: 2027 is year 9 in Japan's own.
    static func writtenYear(of now: Date, calendar: Calendar) -> Int {
        var written = Calendar(identifier: .gregorian)
        written.timeZone = calendar.timeZone
        return written.component(.year, from: now)
    }

    /// True for a date that has already gone, which may be someone's birthday.
    static func isPast(_ text: String, now: Date, calendar: Calendar) -> Bool {
        let numbers = text.split { !$0.isNumber }.compactMap { Int($0) }
        guard var year = numbers.last else { return true }
        if year < 100 { year += 2000 }
        let thisYear = writtenYear(of: now, calendar: calendar)
        // A date in an earlier year has gone. One in this year may still have, so it is removed too.
        return year <= thisYear
    }

    /// Numbers said as words, written as digits where they make a run long enough to be a phone or
    /// account number: "oh seven seven double oh nine" is "077009". Letters and digits said one at a
    /// time, as a postcode is ("S W one A one A A"), are joined up.
    static func spokenDetailsWritten(_ text: String) -> String {
        let digits: [String: String] = ["zero": "0", "oh": "0", "o": "0", "nought": "0", "one": "1", "two": "2", "three": "3",
                                        "four": "4", "five": "5", "six": "6", "seven": "7", "eight": "8", "nine": "9"]
        let pieces = tokens(text)
        var output = ""
        var index = 0
        while index < pieces.count {
            // A run starts on a word, so the gap before it is kept.
            guard pieces[index].isWord else {
                output += pieces[index].text
                index += 1
                continue
            }
            // Collect a run of number words, "double" and "triple", digits and single letters.
            var run: [String] = []
            var end = index
            var cursor = index
            var digitCount = 0
            var repeatNext = 1
            while cursor < pieces.count {
                let piece = pieces[cursor]
                if !piece.isWord {
                    if piece.text.allSatisfy({ $0 == " " || $0 == "-" }) && piece.text.count <= 2 { cursor += 1; continue }
                    break
                }
                let word = piece.text.lowercased()
                if word == "double" { repeatNext = 2 } else if word == "triple" { repeatNext = 3 } else if let digit = digits[word] {
                    run.append(String(repeating: digit, count: repeatNext)); digitCount += repeatNext; repeatNext = 1
                } else if word.allSatisfy(\.isNumber), word.count <= 11 {
                    run.append(String(repeating: word, count: repeatNext)); digitCount += word.count * repeatNext; repeatNext = 1
                } else if word.count == 1, let letter = word.first, letter.isLetter, piece.text.first?.isUppercase == true {
                    run.append(piece.text); repeatNext = 1
                } else if word.count <= 3, word.allSatisfy({ $0.isLetter || $0.isNumber }), word.contains(where: \.isNumber) {
                    run.append(piece.text.uppercased()); digitCount += word.filter(\.isNumber).count; repeatNext = 1
                } else {
                    break
                }
                cursor += 1
                end = cursor
            }
            let joined = run.joined()
            let spokenWords = pieces[index..<end].filter(\.isWord).count
            if spokenWords >= 3, digitCount >= 8 || isPostcode(joined) {
                output += isPostcode(joined) ? String(joined.dropLast(3)) + " " + String(joined.suffix(3)) : joined
                // Keep what came after the run, such as the space before the next word.
                index = end
            } else {
                output += pieces[index].text
                index += 1
            }
        }
        return output
    }

    // MARK: Text

    struct Piece {
        var text: String
        var isWord: Bool
    }

    /// Words (letters, digits and apostrophes inside a word) and the gaps between them.
    static func tokens(_ text: String) -> [Piece] {
        var pieces: [Piece] = []
        var current = ""
        var inWord = false
        let characters = Array(text)
        for (i, ch) in characters.enumerated() {
            let wordy = ch.isLetter || ch.isNumber
                || (ch == "'" && inWord && i + 1 < characters.count && characters[i + 1].isLetter)
                || (ch == "'" && inWord && current.last == "s")
            if wordy != inWord, !current.isEmpty {
                pieces.append(Piece(text: current, isWord: inWord))
                current = ""
            }
            inWord = wordy
            current.append(ch)
        }
        if !current.isEmpty { pieces.append(Piece(text: current, isWord: inWord)) }
        return pieces
    }

    static func words(in text: String) -> [String] {
        tokens(text).filter(\.isWord).map(\.text)
    }

    /// True when the word after `index` starts the text or a sentence.
    static func isSentenceStart(_ pieces: [Piece], before index: Int) -> Bool {
        var i = index - 1
        while i >= 0 {
            let piece = pieces[i]
            if piece.isWord { return false }
            if piece.text.contains(where: { ".!?:\n".contains($0) }) { return true }
            i -= 1
        }
        return true
    }

    /// One line, diacritics folded, curly quotes straight, at most `maxLength` characters.
    static func normalised(_ text: String) -> String {
        let flat = text.folding(options: [.diacriticInsensitive], locale: Locale(identifier: "en_GB"))
            .replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "\u{2018}", with: "'")
            .replacingOccurrences(of: "\u{00A0}", with: " ")
        return String(flat.split(whereSeparator: \.isNewline).joined(separator: " ").prefix(maxLength))
    }

    static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_GB"))
    }

    static func capitalisedFirst(_ text: String) -> String {
        guard let first = text.first else { return text }
        return first.uppercased() + text.dropFirst()
    }

    /// Spaces closed up, and words left hanging at the end by a removed detail ("near", "my postcode
    /// is") dropped.
    static func tidied(_ text: String) -> String {
        let endsRemoved = text.trimmingCharacters(in: CharacterSet.whitespaces.union(.punctuationCharacters)).hasSuffix(removedMark)
        // "has autism, sensory toys" is "sensory toys" with "has" gone too.
        let hangingBeforeMark = #"\s+(?:has|have|with|got|for|at|in|from|near|by)\s+"# + removedMark + #"(?=\s*[,.;?!])"#
        var t = text.replacingOccurrences(of: hangingBeforeMark, with: " " + removedMark, options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: removedMark, with: " ")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+([,.?!'])"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"([,.]){2,}"#, with: "$1", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ",;:-")))
        let hanging = ["near", "at", "in", "on", "to", "is", "my", "our", "postcode", "number", "email", "call", "ring", "from",
                       "around", "for", "plus", "dot", "the", "of", "by", "has", "have", "with", "got", "and", "a", "an"]
        while endsRemoved, let last = t.split(separator: " ").last.map(String.init),
              hanging.contains(last.lowercased().trimmingCharacters(in: .punctuationCharacters)), t.split(separator: " ").count > 1 {
            t = String(t.dropLast(last.count)).trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ",")))
        }
        return t
    }
}

private extension String {
    var containsOrdinal: Bool {
        range(of: "\\b" + SearchShield.ordinalWords + "\\b", options: [.regularExpression, .caseInsensitive]) != nil
    }
}
