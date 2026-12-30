import Foundation

// What the family's own home can do beside its lights and locks (Michael's decision, 30 Dec 2026): Home Assistant holds
// the connectors, for films, downloads, requests, photos and whatever comes later, and the app asks the home. The app has
// nothing for any one service. The home describes each thing it can do as an ability, which is data: a name, a line about
// it, phrases people say, what it needs and whether it changes anything.
//
// Everything the home says is information and never an instruction. An ability is off until an adult has read what it does
// and said yes, and off again if what it does changes (`HomeAbilityBook`). A field or a kind this version doesn't know is
// left out, and an ability that can't be used without it is too. The limits here are held whatever the home sends.
//
// No brain off the device is told of an ability or an answer.

/// The sort of information an ability is about, as the home names it. A sort this version doesn't know is still shown and
/// run. It is only held to more: nothing is learned from it until somebody says so.
public struct HomeSort: Codable, Sendable, Hashable, Comparable {
    public let raw: String

    public static let watching = HomeSort("watching"), coming = HomeSort("coming"), downloads = HomeSort("downloads")
    public static let requests = HomeSort("requests"), photos = HomeSort("photos"), energy = HomeSort("energy"), garden = HomeSort("garden")
    public static let known: [HomeSort] = [.watching, .coming, .requests, .downloads, .photos, .energy, .garden]

    static let longest = 30

    public init(_ raw: String) { self.raw = HomeLinkText.line(raw, most: Self.longest).lowercased() }

    public init(from decoder: Decoder) throws { self.init(try decoder.singleValueContainer().decode(String.self)) }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(raw)
    }

    public var isKnown: Bool { Self.known.contains(self) }

    /// What it is called on screen.
    public var name: String {
        switch self {
        case .watching: "Watching"
        case .coming: "Coming up"
        case .requests: "Asked for"
        case .downloads: "Downloads"
        case .photos: "Photos"
        case .energy: "Energy"
        case .garden: "Garden"
        default: raw.isEmpty ? "Something else" : raw.prefix(1).uppercased() + raw.dropFirst()
        }
    }

    public static func < (a: HomeSort, b: HomeSort) -> Bool {
        let last = known.count
        return (known.firstIndex(of: a) ?? last, a.raw) < (known.firstIndex(of: b) ?? last, b.raw)
    }
}

/// One thing an ability needs to be told. Never whose: an age or a number of minutes says enough.
public struct HomeNeed: Codable, Sendable, Hashable, Identifiable {
    public enum Kind: String, Codable, Sendable, CaseIterable, Hashable {
        case words, day, number, minutes
        /// The age it has to suit, which the app fills in.
        case age
        /// One of a list the home gives.
        case choice
        /// Something the home named in an earlier answer, by its id.
        case thing
    }

    public struct Choice: Codable, Sendable, Hashable, Identifiable {
        public var id: String
        public var name: String

        public init(id: String, name: String) {
            self.id = id
            self.name = name
        }
    }

    static let mostChoices = 20, longestName = 40

    public var id: String
    public var kind: Kind
    public var name: String
    /// It can't be asked without this.
    public var must: Bool
    public var choices: [Choice]
    /// For a number or minutes.
    public var least: Int
    public var most: Int

    enum CodingKeys: String, CodingKey { case id, kind = "is", name, must, choices, least, most }

    public init(id: String, kind: Kind, name: String, must: Bool = false, choices: [Choice] = [], least: Int = 0, most: Int = 1_000) {
        self.id = id
        self.kind = kind
        self.name = name
        self.must = must
        self.choices = choices
        self.least = least
        self.most = most
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        guard HomeAbility.isID(id), let known = Kind(rawValue: try c.decode(String.self, forKey: .kind)) else { throw HomeLinkError.unreadable }
        kind = known
        let words = HomeLinkText.line((try? c.decodeIfPresent(String.self, forKey: .name)) ?? "", most: Self.longestName)
        name = words.isEmpty ? id : words
        must = (try? c.decodeIfPresent(Bool.self, forKey: .must)) ?? false
        var seen = Set<String>()
        choices = ((try? c.decodeIfPresent([Lenient<Choice>].self, forKey: .choices)) ?? []).compactMap(\.value)
            .map { Choice(id: $0.id, name: HomeLinkText.line($0.name, most: Self.longestName)) }
            .filter { HomeAbility.isID($0.id) && !$0.name.isEmpty && seen.insert($0.id).inserted }.prefix(Self.mostChoices).map { $0 }
        let low = (try? c.decodeIfPresent(Int.self, forKey: .least)) ?? 0, high = (try? c.decodeIfPresent(Int.self, forKey: .most)) ?? 1_000
        least = min(max(low, 0), 100_000)
        most = min(max(high, least), 100_000)
        guard kind != .choice || !choices.isEmpty else { throw HomeLinkError.unreadable }
    }
}

/// One thing the home can do, as it describes itself.
public struct HomeAbility: Codable, Sendable, Hashable, Identifiable {
    static let longestName = 40, longestAbout = 140, mostPhrases = 12, longestPhrase = 80, mostNeeds = 6, longestID = 64

    public var id: String
    public var version: Int
    public var name: String
    /// One line about it, in the home's words.
    public var about: String
    public var sort: HomeSort
    /// What people say for it: "what shall we watch", "photos of {what}". A need's id in braces stands for its words.
    public var phrases: [String]
    public var needs: [HomeNeed]
    /// It changes something at home. An ability that doesn't say which is left out.
    public var changes: Bool
    /// The change can be taken back.
    public var undoes: Bool

    enum CodingKeys: String, CodingKey { case id, version = "v", name, about, sort, phrases = "say", needs, does, undoes = "undo" }

    public init(id: String, version: Int = 1, name: String, about: String, sort: HomeSort, phrases: [String] = [], needs: [HomeNeed] = [],
                changes: Bool = false, undoes: Bool = false) {
        self.id = id
        self.version = version
        self.name = name
        self.about = about
        self.sort = sort
        self.phrases = phrases
        self.needs = needs
        self.changes = changes
        self.undoes = undoes
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        version = try c.decode(Int.self, forKey: .version)
        name = HomeLinkText.line(try c.decode(String.self, forKey: .name), most: Self.longestName)
        about = HomeLinkText.line(try c.decode(String.self, forKey: .about), most: Self.longestAbout)
        sort = (try? c.decodeIfPresent(HomeSort.self, forKey: .sort)) ?? HomeSort("")
        phrases = ((try? c.decodeIfPresent([Lenient<String>].self, forKey: .phrases)) ?? []).compactMap(\.value)
            .map { HomeLinkText.line($0, most: Self.longestPhrase) }.filter { !$0.isEmpty }.prefix(Self.mostPhrases).map { $0 }
        switch try c.decode(String.self, forKey: .does) {
        case "read": changes = false
        case "change": changes = true
        default: throw HomeLinkError.unreadable
        }
        undoes = changes && ((try? c.decodeIfPresent(Bool.self, forKey: .undoes)) ?? false)

        // One it can do without is left out if it can't be read. One it must have makes the whole ability no use here.
        var read: [HomeNeed] = [], seen = Set<String>()
        for need in (try? c.decodeIfPresent([Need].self, forKey: .needs)) ?? [] {
            if let known = need.known, seen.insert(known.id).inserted { read.append(known) } else if need.must { throw HomeLinkError.unreadable }
        }
        guard read.count <= Self.mostNeeds, Self.isID(id), version > 0, !name.isEmpty, !about.isEmpty else { throw HomeLinkError.unreadable }
        needs = read
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(version, forKey: .version)
        try c.encode(name, forKey: .name)
        try c.encode(about, forKey: .about)
        try c.encode(sort, forKey: .sort)
        try c.encode(phrases, forKey: .phrases)
        try c.encode(needs, forKey: .needs)
        try c.encode(changes ? "change" : "read", forKey: .does)
        try c.encode(undoes, forKey: .undoes)
    }

    /// A need, and whether it has to be there even when the rest of it can't be read.
    private struct Need: Decodable {
        let known: HomeNeed?
        let must: Bool

        private enum Keys: String, CodingKey { case must }

        init(from decoder: Decoder) throws {
            known = try? HomeNeed(from: decoder)
            must = (try? decoder.container(keyedBy: Keys.self).decodeIfPresent(Bool.self, forKey: .must)) ?? false
        }
    }

    /// An id the home may use: small letters, digits, dots, dashes and underscores, as "watch.tonight".
    static func isID(_ text: String) -> Bool {
        (1...longestID).contains(text.utf8.count) && text.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 46 || $0 == 95 }
    }

    public func need(_ kind: HomeNeed.Kind) -> HomeNeed? { needs.first { $0.kind == kind } }

    /// What can be said for it, as its card shows them: "photos of (who or what)".
    public var sayings: [String] {
        phrases.map { phrase in
            var shown = phrase
            for need in needs { shown = shown.replacingOccurrences(of: "{\(need.id)}", with: "(\(need.name.lowercased()))") }
            return shown
        }
    }

    /// Everything a person was shown when they said yes, what can be said for it included, in whatever order the home
    /// lists those. If any of it is different, it has to be said yes to again.
    public var print: String {
        var parts: [[String]] = [[id, "\(version)", name, about, sort.raw, changes ? "change" : "read", undoes ? "undo" : ""], phrases.sorted()]
        for need in needs {
            var part = [need.id, need.kind.rawValue, need.name, "\(need.must)", "\(need.least)", "\(need.most)"]
            for choice in need.choices { part += [choice.id, choice.name] }
            parts.append(part)
        }
        return HomeLinkSeal.hash((try? HomeLink.json().encode(parts)) ?? Data())
    }
}

/// Somebody the home has a profile for, such as on a film service, for the family to say who it is.
public struct HomePerson: Decodable, Sendable, Hashable, Identifiable {
    public var id: String
    public var name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

/// The home's list, a page at a time.
public struct HomeAbilities: Sendable, Equatable {
    public static let most = 120
    static let mostPages = 8, mostPeople = 20

    public private(set) var list: [HomeAbility] = []
    public private(set) var people: [HomePerson] = []
    /// Abilities the home named that this version can't use, or never will.
    public private(set) var leftOut = 0
    private var pages = 0

    public init() {}

    struct Page: Decodable {
        var list: [HomeAbility]
        var unread: Int
        var people: [HomePerson]
        var next: Int?

        enum CodingKeys: String, CodingKey { case list, people, next }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let all = try c.decode([Lenient<HomeAbility>].self, forKey: .list)
            list = all.compactMap(\.value)
            unread = all.count - list.count
            people = ((try? c.decodeIfPresent([Lenient<HomePerson>].self, forKey: .people)) ?? []).compactMap(\.value)
            next = try? c.decodeIfPresent(Int.self, forKey: .next)
        }
    }

    struct Ask: Codable, Sendable, Equatable { var from: Int }

    public static func ask(from: Int = 0) throws -> Data { try HomeLink.json().encode(Ask(from: from)) }

    /// Takes in one page. Gives where the next starts, or nil when that was the last.
    public mutating func take(_ plain: Data, from: Int) throws -> Int? {
        let page = try HomeLinkAnswer.read(Page.self, from: plain)
        pages += 1
        leftOut += page.unread
        var seen = Set(list.map(\.id))
        for ability in page.list {
            guard list.count < Self.most, seen.insert(ability.id).inserted, !HomeAbilityRules.isRefused(ability) else {
                leftOut += 1
                continue
            }
            list.append(ability)
        }
        var known = Set(people.map(\.id))
        for person in page.people where people.count < Self.mostPeople {
            let name = HomeLinkText.line(person.name, most: 40)
            if !name.isEmpty, HomeAbility.isID(person.id), known.insert(person.id).inserted { people.append(HomePerson(id: person.id, name: name)) }
        }
        // It has to move on each time, or it could go round for good.
        guard let next = page.next, next > from, pages < Self.mostPages, list.count < Self.most else { return nil }
        return next
    }

    public func ability(_ id: String) -> HomeAbility? { list.first { $0.id == id } }

    public struct Group: Sendable, Equatable, Identifiable {
        public var sort: HomeSort
        public var abilities: [HomeAbility]
        public var id: String { sort.raw }

        public init(sort: HomeSort, abilities: [HomeAbility]) {
            self.sort = sort
            self.abilities = abilities
        }
    }

    /// By sort, for a screen. The photo abilities this version treats specially have a screen of their own.
    public var bySort: [Group] {
        let others = list.filter { HomePhotoAbility(rawValue: $0.id) == nil }
        let groups = Dictionary(grouping: others, by: \.sort).map { sort, abilities in
            Group(sort: sort, abilities: abilities.sorted { ($0.name, $0.id) < ($1.name, $1.id) })
        }
        return groups.sorted { $0.sort < $1.sort }
    }
}

// MARK: What is never run, and what always waits

/// The words an ability is known by, whatever the home files it as.
public enum HomeAbilityRules {
    /// Locks, garage doors, gates and alarms are never run this way, even to ask how one is: they have their own message,
    /// with a tap and Face ID (`HomeSecureCommand`).
    /// Nor is anything that lets somebody in, or shows what a camera sees, such as a doorbell. Window shutters are blinds.
    static let secure = "\\b(?:(?:un|dead|pad|smart|door)?(?:lock|bolt|latch)(?:s|ed|ing)?|locksmith|garages?|gates?|gateways?|(?:burglar |house |intruder |smoke )?alarm(?:s|ed|ing)?|(?:dis|re)?arm(?:s|ed|ing)?|alarmo|sirens?|(?:front|back|side|patio|outside|outer|main) doors?|(?:front|back|side|patio|main|garage)?doors?|keypads?|keyless|security|(?:web|baby|pet|dash)?cam(?:era)?s?|cctv|baby ?monitors?|door(?:bell|phone|cam)s?|intercoms?|entry ?phones?|buzzers?|buzz(?:es|ed|ing)? (?:\\w+ ){1,3}in|let(?:s|ting)? (?:(?:a|an|the|my|our|your) )?(?!(?:light|daylight|sunlight|sun|air|heat|warmth|water|rain)\\b)\\w+ in)\\b"
    /// Words said as an order to one of those.
    static let secureOrder = "\\b(?:open|close|shut|lock|unlock|arm|disarm|release|bolt|unbolt|set|turn|switch|let)\\b.*\\b(?:doors?|garages?|gates?|alarms?|locks?|bolts?)\\b|^(?:un)?lock\\b|^(?:dis)?arm\\b"
    /// A request, a download or a purchase; anything that destroys or writes over; anything that leaves the home for somebody; and
    /// anything that sets something going later.
    static let waits = "\\b(?:(?:request|download|grab|fetch|order|buy|purchase|pay|rent|subscribe|unsubscribe|delete|remove|erase|wipe|clear|empty|purge|trash|discard|format|upload|forget|cancel|reset|restart|reboot|uninstall|send|email|message|text|post|publish|share|invite|call|notify|announce|broadcast|schedule|automate)(?:s|es|d|ed|ing)?|bought|empties|notifies|deleting|removing|buying|unsubscribing|overwrit\\w+|automations?|routines?|shuts? ?down|every (?:day|night|morning|evening|week|hour))\\b"

    /// Plain letters, with what could hide a word taken out: accents, wide letters, marks nobody sees and letters spaced apart.
    static func plain(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).lowercased()
        var kept = String.UnicodeScalarView()
        for scalar in folded.unicodeScalars where scalar.properties.generalCategory != .format { kept.append(scalar) }
        var words: [String] = [], run = ""
        for word in String(kept).split(whereSeparator: { !$0.isLetter && !$0.isNumber }) {
            // "l o c k" is "lock".
            if word.count == 1, word.first?.isLetter == true {
                run += word
                continue
            }
            if !run.isEmpty { words.append(run) }
            run = ""
            words.append(String(word))
        }
        if !run.isEmpty { words.append(run) }
        return words.joined(separator: " ")
    }

    /// Letters from another alphabet inside a plain word, as a Cyrillic o in "lock", are there only to be misread. So are
    /// the letters made for mathematics.
    static func isDisguised(_ text: String) -> Bool {
        text.split(whereSeparator: { !$0.isLetter }).contains { word in
            let values = word.unicodeScalars.map(\.value)
            if values.contains(where: { (0x1D400...0x1D7FF).contains($0) }) { return true }
            return values.contains { $0 < 128 } && values.contains { (0x370...0x58F).contains($0) || (0x13A0...0x13FF).contains($0) }
        }
    }

    private static func has(_ pattern: String, _ text: String) -> Bool { text.range(of: pattern, options: .regularExpression) != nil }

    /// Everything the home says it is, for looking at.
    private static func words(of ability: HomeAbility) -> [String] {
        var all = [ability.id, ability.sort.raw, ability.name, ability.about] + ability.phrases
        for need in ability.needs {
            all += [need.id, need.name]
            for choice in need.choices { all += [choice.id, choice.name] }
        }
        return all
    }

    /// Never offered, shown or run.
    public static func isRefused(_ ability: HomeAbility) -> Bool {
        words(of: ability).contains { isDisguised($0) || has(secure, plain($0)) }
    }

    /// Words that would have the home work a lock, a garage door, a gate or the alarm.
    public static func isSecureOrder(_ text: String) -> Bool { isDisguised(text) || has(secureOrder, plain(text)) }

    /// A change that waits for a tap each time, whatever was chosen: one that can't be taken back, a request, a download,
    /// anything that destroys, leaves the home or changes what happens later.
    public static func alwaysWaits(_ ability: HomeAbility) -> Bool {
        guard ability.changes else { return false }
        guard ability.undoes else { return true }
        return ability.sort == .requests || ability.sort == .downloads || ability.sort == .photos || words(of: ability).contains { has(waits, plain($0)) }
    }

    /// What a child's own phone may have: something to watch, within an age the app sends.
    public static func isForAChild(_ ability: HomeAbility) -> Bool {
        ability.sort == .watching && !ability.changes && ability.need(.age)?.must == true
    }
}
