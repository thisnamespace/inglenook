import Foundation

// Gift ideas for anyone, friends as well as family, with only a name needed (Michael's decision of
// 26 Dec 2026). They are yours alone: kept in the vault, shown only once Face ID has opened it,
// never shared with family joining (`FamilyRules.Content.giftIdeas`), never on the lock screen or
// the widget, and never shown to a brain. Each is listed in Settings, where it can be changed,
// deleted and exported (rule 6). Everything in the tests is invented (rule 7).

/// Someone gifts are for. A friend needs only a name; someone in Settings, People and invites is linked to
/// their profile, so their likes help.
public struct GiftPerson: Codable, Sendable, Hashable, Identifiable {
    public static let maxNameLength = 60

    public var id: UUID
    public var name: String
    /// Their profile in Settings, People and invites, when they have one.
    public var profileID: FamilyProfile.ID?
    /// A birthday you added. The calendar's birthdays are read live and never copied here.
    public var birthday: GiftBirthday?
    /// Likes you added here, for someone without a profile.
    public var likes: [String]

    public init(id: UUID = UUID(), name: String, profileID: FamilyProfile.ID? = nil, birthday: GiftBirthday? = nil,
                likes: [String] = []) {
        self.id = id
        self.name = String(ProfileText.oneLine(name).prefix(Self.maxNameLength))
        self.profileID = profileID
        self.birthday = birthday
        self.likes = likes
    }
}

/// A day and month, without a year, as a birthday is remembered.
public struct GiftBirthday: Codable, Sendable, Hashable {
    public var day: Int
    public var month: Int

    public init?(day: Int, month: Int) {
        guard (1...12).contains(month), (1...31).contains(day) else { return nil }
        let longest = [31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][month - 1]
        guard day <= longest else { return nil }
        self.day = day
        self.month = month
    }

    /// The next time it comes round, today included. 29 February is the 28th in other years.
    public func next(after now: Date, calendar: Calendar) -> Date {
        let today = calendar.startOfDay(for: now)
        let year = calendar.component(.year, from: today)
        for candidate in [year, year + 1] {
            if let date = date(in: candidate, calendar: calendar), date >= today { return date }
        }
        return date(in: year + 1, calendar: calendar) ?? today
    }

    func date(in year: Int, calendar: Calendar) -> Date? {
        var day = self.day
        if month == 2 && day == 29 {
            let leap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
            if !leap { day = 28 }
        }
        return calendar.date(from: DateComponents(year: year, month: month, day: day))
    }
}

/// What a gift was for.
public enum GiftOccasion: Codable, Sendable, Hashable {
    case birthday
    case christmas
    case other(String)

    public var label: String {
        switch self {
        case .birthday: "Birthday"
        case .christmas: "Christmas"
        case .other(let text): text
        }
    }
}

/// Idea, Bought or Given, with the date and the occasion.
public enum GiftStatus: Codable, Sendable, Hashable {
    case idea
    case bought(on: Date, for: GiftOccasion?)
    case given(on: Date, for: GiftOccasion?)

    public var label: String {
        switch self {
        case .idea: "Idea"
        case .bought: "Bought"
        case .given: "Given"
        }
    }

    public var date: Date? {
        switch self {
        case .idea: nil
        case .bought(let date, _), .given(let date, _): date
        }
    }

    public var occasion: GiftOccasion? {
        switch self {
        case .idea: nil
        case .bought(_, let occasion), .given(_, let occasion): occasion
        }
    }
}

/// Where an idea came from, which Settings shows beside it.
public enum GiftSource: String, Codable, Sendable, Hashable {
    /// You typed or said it.
    case typed
    /// Read from a message you shared, and added with your tap (rule 4).
    case sharedMessage

    public var provenance: String {
        switch self {
        case .typed: "You added it"
        case .sharedMessage: "From a message you shared"
        }
    }
}

public struct GiftIdea: Codable, Sendable, Hashable, Identifiable {
    public static let maxLength = 120

    public var id: UUID
    public var personID: GiftPerson.ID
    public var what: String
    public var size: String?
    public var colour: String?
    /// The price mentioned, in pence.
    public var pricePence: Int?
    /// When they said they'd like it.
    public var saidAt: Date?
    /// What it would be for, if that was said: "for her birthday".
    public var occasion: GiftOccasion?
    public var status: GiftStatus
    public var source: GiftSource
    public var addedAt: Date

    public init(id: UUID = UUID(), personID: GiftPerson.ID, what: String, size: String? = nil, colour: String? = nil,
                pricePence: Int? = nil, saidAt: Date? = nil, occasion: GiftOccasion? = nil, status: GiftStatus = .idea, source: GiftSource = .typed,
                addedAt: Date = Date()) {
        self.id = id
        self.personID = personID
        self.what = String(ProfileText.oneLine(what).prefix(Self.maxLength))
        self.size = size
        self.colour = colour
        self.pricePence = pricePence
        self.saidAt = saidAt
        self.occasion = occasion
        self.status = status
        self.source = source
        self.addedAt = addedAt
    }

    /// "blue scarf, size M"
    public var described: String {
        [what, size.map { "size \($0)" }].compactMap { $0 }.joined(separator: ", ")
    }
}

/// Every gift idea, and who each is for.
public struct GiftBook: Codable, Sendable, Hashable {
    public static let maxPeople = 200
    public static let maxIdeas = 2000

    public var people: [GiftPerson]
    public var ideas: [GiftIdea]
    /// Suggestions you've dismissed, by `GiftPrompt.id`, so each asks once.
    public var dismissedPrompts: Set<String>

    public init(people: [GiftPerson] = [], ideas: [GiftIdea] = [], dismissedPrompts: Set<String> = []) {
        self.people = people
        self.ideas = ideas
        self.dismissedPrompts = dismissedPrompts
    }

    public static let empty = GiftBook()

    enum CodingKeys: String, CodingKey { case people, ideas, dismissedPrompts }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        people = (try? c.decodeIfPresent([Lenient<GiftPerson>].self, forKey: .people))?.compactMap(\.value) ?? []
        let known = Set(people.map(\.id))
        // An idea this build can't read, or for nobody, is dropped rather than the vault.
        ideas = ((try? c.decodeIfPresent([Lenient<GiftIdea>].self, forKey: .ideas))?.compactMap(\.value) ?? [])
            .filter { known.contains($0.personID) }
        dismissedPrompts = (try? c.decodeIfPresent(Set<String>.self, forKey: .dismissedPrompts)) ?? []
    }

    public func person(_ id: GiftPerson.ID) -> GiftPerson? { people.first { $0.id == id } }

    public func ideas(for id: GiftPerson.ID) -> [GiftIdea] { ideas.filter { $0.personID == id } }

    /// Everyone this name could be: "Mum", "Sam" or "Sam Okafor", ignoring case and accents.
    public func people(named name: String) -> [GiftPerson] {
        let wanted = ProfileText.folded(name)
        guard !wanted.isEmpty else { return [] }
        let exact = people.filter { ProfileText.folded($0.name) == wanted }
        if !exact.isEmpty { return exact }
        // "Sam" for "Sam Okafor".
        return people.filter { ProfileText.folded($0.name).split(separator: " ").first.map(String.init) == wanted }
    }

    /// Adds someone by name, linked to the profile of the same name if there is one, or returns
    /// who is already here by that name.
    @discardableResult
    public mutating func addPerson(named name: String, profiles: ProfileBook = .empty) -> GiftPerson? {
        let name = ProfileText.oneLine(name)
        guard !name.isEmpty, name.count <= GiftPerson.maxNameLength else { return nil }
        if let existing = people.first(where: { ProfileText.folded($0.name) == ProfileText.folded(name) }) { return existing }
        guard people.count < Self.maxPeople else { return nil }
        let profile = Self.profile(named: name, in: profiles)
        let person = GiftPerson(name: name, profileID: profile?.id)
        people.append(person)
        return person
    }

    /// The profile in Settings, People and invites with this name, or this first name when only one has it.
    public static func profile(named name: String, in profiles: ProfileBook) -> FamilyProfile? {
        let wanted = ProfileText.folded(name)
        if let exact = profiles.people.first(where: { ProfileText.folded($0.name) == wanted }) { return exact }
        let firsts = profiles.people.filter { ProfileText.folded($0.name).split(separator: " ").first.map(String.init) == wanted }
        return firsts.count == 1 ? firsts[0] : nil
    }

    /// Links everyone without a profile to the one of the same name, as People changes.
    public mutating func linkProfiles(_ profiles: ProfileBook) {
        for index in people.indices {
            if let id = people[index].profileID, profiles.profile(id) == nil { people[index].profileID = nil }
            if people[index].profileID == nil { people[index].profileID = Self.profile(named: people[index].name, in: profiles)?.id }
        }
    }

    /// Adds a draft you confirmed. Returns nil while the draft still has a question to answer.
    @discardableResult
    public mutating func add(_ draft: GiftDraft, profiles: ProfileBook = .empty, at now: Date = Date()) -> GiftIdea? {
        guard draft.question == nil, ideas.count < Self.maxIdeas else { return nil }
        let person: GiftPerson?
        if let id = draft.personID, let known = self.person(id) { person = known } else { person = addPerson(named: draft.who, profiles: profiles) }
        guard let person else { return nil }
        let idea = GiftIdea(personID: person.id, what: draft.what, size: draft.size, colour: draft.colour,
                            pricePence: draft.pricePence, saidAt: draft.saidAt, occasion: draft.occasion,
                            source: draft.source, addedAt: now)
        ideas.append(idea)
        return idea
    }

    public mutating func update(_ idea: GiftIdea) {
        guard let index = ideas.firstIndex(where: { $0.id == idea.id }), person(idea.personID) != nil else { return }
        ideas[index] = idea
    }

    public mutating func setStatus(_ status: GiftStatus, of id: GiftIdea.ID) {
        guard let index = ideas.firstIndex(where: { $0.id == id }) else { return }
        ideas[index].status = status
    }

    public mutating func deleteIdea(_ id: GiftIdea.ID) {
        ideas.removeAll { $0.id == id }
    }

    /// Deletes someone and every idea for them.
    public mutating func deletePerson(_ id: GiftPerson.ID) {
        people.removeAll { $0.id == id }
        ideas.removeAll { $0.personID == id }
        dismissedPrompts = dismissedPrompts.filter { !$0.contains(id.uuidString) }
    }

    public mutating func deleteAll() {
        self = .empty
    }

    // MARK: Before buying

    /// What to warn about before marking this idea Bought: the same thing already given, or
    /// already bought, for the same person.
    public func warning(beforeBuying id: GiftIdea.ID, calendar: Calendar = .current) -> String? {
        guard let idea = ideas.first(where: { $0.id == id }), let person = person(idea.personID) else { return nil }
        let words = GiftWords.core(of: idea.what)
        guard !words.isEmpty else { return nil }
        let earlier = ideas.filter { other in
            guard other.id != idea.id, other.personID == idea.personID else { return false }
            if case .idea = other.status { return false }
            return GiftWords.same(words, GiftWords.core(of: other.what))
        }.sorted { ($0.status.date ?? .distantPast) > ($1.status.date ?? .distantPast) }
        guard let match = earlier.first else { return nil }
        let when = match.status.occasion.map { occasion -> String in
            let year = match.status.date.map { " \(calendar.component(.year, from: $0))" } ?? ""
            return " for \(occasion == .birthday ? "their birthday" : occasion.label)\(year)"
        } ?? match.status.date.map { " on " + Self.longDate($0, calendar: calendar) } ?? ""
        switch match.status {
        case .given: return "You've already given \(person.name) \(GiftWords.withArticle(match.what))\(when)."
        case .bought: return "You've already bought \(person.name) \(GiftWords.withArticle(match.what))\(when)."
        case .idea: return nil
        }
    }

    static let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September",
                         "October", "November", "December"]

    /// "3 March 2026"
    static func longDate(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(parts.day ?? 1) \(months[max((parts.month ?? 1) - 1, 0)]) \(parts.year ?? 0)"
    }

    // MARK: Export (rule 6)

    /// Every idea as CSV, for Settings, Export.
    public func exportCSV(calendar: Calendar = .current) -> String {
        var lines = ["Person,Idea,Size,Colour,Price,Said,Status,Date,Occasion,Added from"]
        let day = { (date: Date?) -> String in
            guard let date else { return "" }
            let parts = calendar.dateComponents([.year, .month, .day], from: date)
            return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        }
        for idea in ideas {
            let fields = [person(idea.personID)?.name ?? "", idea.what, idea.size ?? "", idea.colour ?? "",
                          idea.pricePence.map(GiftPrice.text) ?? "", day(idea.saidAt), idea.status.label, day(idea.status.date),
                          (idea.status.occasion ?? idea.occasion)?.label ?? "", idea.source.provenance]
            lines.append(fields.map(Self.csvField).joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static func csvField(_ text: String) -> String {
        // A field a spreadsheet would run as a formula gets a quote mark first.
        var text = text
        if let first = text.first, "=+-@".contains(first) { text = "'" + text }
        guard text.contains(where: { ",\"\n".contains($0) }) else { return text }
        return "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}

/// Prices in pence, written the British way.
public enum GiftPrice {
    /// "£24.99", "£30"
    public static func text(_ pence: Int) -> String {
        pence % 100 == 0 ? "£\(pence / 100)" : String(format: "£%d.%02d", pence / 100, pence % 100)
    }

    /// 2499 for "£24.99", 3000 for "£30" or "30 pounds".
    public static func pence(in text: String) -> Int? {
        let pattern = #"£\s?(\d{1,5})(?:\.(\d{2}))?|\b(\d{1,5})(?:\.(\d{2}))?\s?(?:pounds|quid)\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        func group(_ i: Int) -> String? { Range(match.range(at: i), in: text).map { String(text[$0]) } }
        guard let pounds = Int(group(1) ?? group(3) ?? "") else { return nil }
        return pounds * 100 + (Int(group(2) ?? group(4) ?? "0") ?? 0)
    }
}

/// Words for comparing gifts.
enum GiftWords {
    static let colours: Set<String> = [
        "red", "blue", "green", "yellow", "pink", "purple", "orange", "black", "white", "grey", "gray", "brown", "navy",
        "cream", "beige", "gold", "silver", "teal", "turquoise", "lilac", "maroon", "burgundy", "khaki", "mustard",
        "rose", "coral", "mint", "ivory", "charcoal", "tan", "olive", "lavender"
    ]
    static let ignored: Set<String> = [
        "a", "an", "the", "some", "new", "nice", "pair", "of", "set", "with", "and", "for", "her", "his", "their", "my",
        "small", "medium", "large", "size", "big", "little", "lovely", "another"
    ]

    /// The words that say what a thing is, without its colour, size or "a".
    static func core(of text: String) -> Set<String> {
        let words = ProfileText.folded(text).split { !$0.isLetter && !$0.isNumber }.map(String.init)
        return Set(words.filter { !colours.contains($0) && !ignored.contains($0) && Int($0) == nil }.map(singular))
    }

    static func singular(_ word: String) -> String {
        guard word.count > 3, word.hasSuffix("s"), !word.hasSuffix("ss") else { return word }
        // "scarves" and "scarf", "hobbies" and "hobby".
        if word.hasSuffix("ves") { return String(word.dropLast(3)) + "f" }
        if word.hasSuffix("ies") { return String(word.dropLast(3)) + "y" }
        return String(word.dropLast())
    }

    /// The same kind of thing: "blue scarf" and "red scarf", "Lego set" and "Lego".
    static func same(_ a: Set<String>, _ b: Set<String>) -> Bool {
        guard !a.isEmpty, !b.isEmpty else { return false }
        return a == b || a.isSubset(of: b) || b.isSubset(of: a)
    }

    /// "a blue scarf", "an umbrella", "some slippers" stays as it is.
    static func withArticle(_ text: String) -> String {
        let lower = text.lowercased()
        if ["a ", "an ", "the ", "some ", "a pair"].contains(where: lower.hasPrefix) { return text }
        if let first = lower.first, "aeiou".contains(first) { return "an " + text }
        return "a " + text
    }
}
