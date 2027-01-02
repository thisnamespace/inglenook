import Foundation

// People who visit (Michael, 29 Dec 2026): friends, babysitters, grandparents and regulars, so Inglenook
// can get ready for them. They are kept apart from the family's profiles on purpose. A visitor is never in
// `ProfileBook` or `Vault.people`, so nothing that lists the family (whose calendar, chores, stars, clashes,
// who is eating) can list a visitor by accident. They stay on this device: not in `OwnDeviceSection`, not a
// `FamilyItem`, and nothing of them outside the lock. No brain is shown them, and their names are known to
// `NameMask` so that one typed in a question goes to a cloud brain as a label.

public enum VisitorError: Error, Equatable, Sendable, LocalizedError {
    case emptyName
    case nameTooLong
    case nameTaken(String)
    case inTheFamily(String)
    case tooMany
    case emptyTag
    case tagTooLong
    case tooManyTags(String)
    case noSuchVisitor
    case badDay
    case dayGone
    case endsBeforeItStarts

    public var errorDescription: String? {
        switch self {
        case .emptyName: "Type a name first."
        case .nameTooLong: "Keep the name to \(FamilyProfile.maxNameLength) letters."
        case .nameTaken(let name): "\(name) is already here."
        case .inTheFamily(let name): "\(name) has a profile in Settings, People and invites, so they're counted with the family already."
        case .tooMany: "Inglenook keeps up to \(VisitorBook.maxPeople) people who visit. Delete one first."
        case .emptyTag: "That's empty."
        case .tagTooLong: "Keep it to a few words, up to \(ProfileTag.maxLength) letters."
        case .tooManyTags(let field): "There are already \(Visitor.maxTagsPerField) under \(field). Delete one first."
        case .noSuchVisitor: "They aren't in People who visit any more."
        case .badDay: "Choose a day in the next year."
        case .dayGone: "That day has gone."
        case .endsBeforeItStarts: "They can't leave before they come. A stay can be up to \(Visit.longestStay) days."
        }
    }
}

public enum VisitorKind: String, Codable, Sendable, CaseIterable, Hashable {
    case friend, babysitter, grandparent, regular

    public var label: String {
        switch self {
        case .friend: "Friend"
        case .babysitter: "Babysitter"
        case .grandparent: "Grandparent"
        case .regular: "Regular visitor"
        }
    }
}

/// How warm a visitor likes their room, in degrees Celsius. Only kept: nothing is sent to a heating system.
public enum RoomWarmth {
    public static let range = 14.0...26.0
    public static let step = 0.5
    /// Where the control starts for someone with nothing chosen.
    public static let start = 19.0

    /// To the nearest half degree, within the range. Nil for a figure that isn't one.
    public static func cleaned(_ degrees: Double?) -> Double? {
        guard let degrees, degrees.isFinite else { return nil }
        return min(max((degrees / step).rounded() * step, range.lowerBound), range.upperBound)
    }
}

/// A day of the week someone often comes on: the fact, and never the visits or events it was counted from.
public struct UsualDay: Codable, Sendable, Hashable, Identifiable {
    /// Calendar weekday: 1 is Sunday, 7 is Saturday.
    public var weekday: Int
    /// On how many different days they had come when it was learned.
    public var count: Int
    public var addedAt: Date

    public var id: Int { weekday }

    public init(weekday: Int, count: Int, addedAt: Date = Date()) {
        self.weekday = weekday
        self.count = count
        self.addedAt = addedAt
    }

    /// "Learned from their visits, 4 of them".
    public var provenance: String { "Learned from \(LearningSource.visits.phrase), \(count) of them" }
}

/// Someone who visits. Everything but the name may be left empty, and there is no place for a birth date, an
/// address or a phone number.
public struct Visitor: Codable, Sendable, Hashable, Identifiable {
    public static let maxNoteLength = 200
    public static let maxRoomLength = 40
    public static let maxTagsPerField = 20

    public enum Field: String, Codable, Sendable, CaseIterable, Hashable {
        /// First, as on a profile, so it is never lost among the foods.
        case allergies, avoids, haveIn, likes

        public var name: String {
            switch self {
            case .allergies: "Allergies"
            case .avoids: "Doesn't eat or drink"
            case .haveIn: "Things to have in"
            case .likes: "Likes to eat and drink"
            }
        }

        /// The add field's placeholder.
        public var newPrompt: String {
            switch self {
            case .allergies: "Add an allergy"
            case .avoids: "Add a food"
            case .haveIn: "Add a thing"
            case .likes: "Add a food or drink"
            }
        }

        /// Shown under the field.
        public var example: String {
            switch self {
            case .allergies: "Such as nuts or eggs. Planned meals are checked against these first"
            case .avoids: "Such as pork, or vegetarian"
            case .haveIn: "Such as oat milk. Offered for the shopping list before they come"
            case .likes: "Such as ginger beer. Shown beside the list, for you to add if you like"
            }
        }
    }

    public var id: UUID
    public var name: String
    public var kind: VisitorKind
    public var allergies: [ProfileTag]
    public var avoids: [ProfileTag]
    public var haveIn: [ProfileTag]
    public var likes: [ProfileTag]
    /// The room they use, such as "Spare room". Empty when not given.
    public var room: String
    /// How warm they like it, in degrees Celsius (`RoomWarmth`).
    public var warmth: Double?
    public var note: String
    public var usualDays: [UsualDay]
    public var createdAt: Date

    public init(id: UUID = UUID(), name: String, kind: VisitorKind = .friend, allergies: [ProfileTag] = [],
                avoids: [ProfileTag] = [], haveIn: [ProfileTag] = [], likes: [ProfileTag] = [], room: String = "",
                warmth: Double? = nil, note: String = "", usualDays: [UsualDay] = [], createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.kind = kind
        self.allergies = allergies
        self.avoids = avoids
        self.haveIn = haveIn
        self.likes = likes
        self.room = room
        self.warmth = warmth
        self.note = note
        self.usualDays = usualDays
        self.createdAt = createdAt
    }

    enum CodingKeys: String, CodingKey {
        case id, name, kind, allergies, avoids, haveIn, likes, room, warmth, note, usualDays, createdAt
    }

    /// Only the id and the name must be there. An allergy that can't be read stops this visitor being read,
    /// so `VaultLoss` keeps the file, rather than an allergy going without a word.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        kind = (try? c.decodeIfPresent(VisitorKind.self, forKey: .kind)) ?? .friend
        allergies = try c.decodeIfPresent([ProfileTag].self, forKey: .allergies) ?? []
        avoids = try c.decodeIfPresent([ProfileTag].self, forKey: .avoids) ?? []
        haveIn = try c.decodeIfPresent([ProfileTag].self, forKey: .haveIn) ?? []
        likes = try c.decodeIfPresent([ProfileTag].self, forKey: .likes) ?? []
        room = try c.decodeIfPresent(String.self, forKey: .room) ?? ""
        warmth = RoomWarmth.cleaned(try c.decodeIfPresent(Double.self, forKey: .warmth))
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        usualDays = try c.decodeIfPresent([UsualDay].self, forKey: .usualDays) ?? []
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date(timeIntervalSince1970: 0)
    }

    public func tags(_ field: Field) -> [ProfileTag] {
        switch field {
        case .allergies: allergies
        case .avoids: avoids
        case .haveIn: haveIn
        case .likes: likes
        }
    }

    mutating func setTags(_ tags: [ProfileTag], for field: Field) {
        switch field {
        case .allergies: allergies = tags
        case .avoids: avoids = tags
        case .haveIn: haveIn = tags
        case .likes: likes = tags
        }
    }

    /// "Allergic to nuts and eggs", or nil with no allergy.
    public var allergyLine: String? {
        let named = allergies.map { ProfileText.oneLine($0.text) }.filter { !$0.isEmpty }
        return named.isEmpty ? nil : "Allergic to \(VisitWords.list(named))"
    }

    /// Words before a name that don't name anyone by themselves.
    private static let titles: Set<String> = ["auntie", "aunty", "aunt", "uncle", "cousin", "great", "the", "mr", "mrs", "miss", "ms", "dr"]

    /// What a longer name is cut to in speech: "Ottilie" for "Auntie Ottilie" or "Ottilie Grey". Nil when
    /// that is the whole name already.
    public static func shortName(of name: String) -> String? {
        let words = ProfileText.oneLine(name).split(separator: " ").map(String.init)
        guard words.count > 1, let first = words.first(where: { !titles.contains(ProfileText.folded($0)) }),
              first.count > NameMask.shortestName else { return nil }
        return first
    }
}

/// One time someone is coming, as the family said it. A day, and never the calendar event it may have been
/// read from.
public struct Visit: Codable, Sendable, Hashable, Identifiable {
    public static let longestStay = 30
    public static let furthestAhead = 366

    public var id: UUID
    public var visitorID: Visitor.ID
    /// "2027-01-09", as the meal plan keeps its days.
    public var day: String
    /// The last day, when they are staying over.
    public var lastDay: String?
    /// When they arrive, in minutes after midnight, if it was said.
    public var arrives: Int?
    /// The meals they were counted in for, by `PlannedMeal.id`.
    public var eating: Set<String>
    /// What went on the shopping list for them, by name.
    public var bought: [String]
    /// The family tapped to get ready for it, or Not now.
    public var isReady: Bool
    public var isPutAway: Bool
    /// The dishes whose allergy warning was on screen when it was made ready or put away. A warning about any
    /// other dish brings the card back.
    public var seenDishes: Set<UUID>
    public var addedAt: Date

    public init(id: UUID = UUID(), visitorID: Visitor.ID, day: String, lastDay: String? = nil, arrives: Int? = nil,
                eating: Set<String> = [], bought: [String] = [], isReady: Bool = false, isPutAway: Bool = false,
                seenDishes: Set<UUID> = [], addedAt: Date = Date()) {
        self.id = id
        self.visitorID = visitorID
        self.day = day
        self.lastDay = lastDay
        self.arrives = arrives
        self.eating = eating
        self.bought = bought
        self.isReady = isReady
        self.isPutAway = isPutAway
        self.seenDishes = seenDishes
        self.addedAt = addedAt
    }

    enum CodingKeys: String, CodingKey {
        case id, visitorID, day, lastDay, arrives, eating, bought, isReady, isPutAway, seenDishes, addedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        visitorID = try c.decode(UUID.self, forKey: .visitorID)
        day = try c.decode(String.self, forKey: .day)
        lastDay = try c.decodeIfPresent(String.self, forKey: .lastDay)
        arrives = try c.decodeIfPresent(Int.self, forKey: .arrives)
        eating = try c.decodeIfPresent(Set<String>.self, forKey: .eating) ?? []
        bought = try c.decodeIfPresent([String].self, forKey: .bought) ?? []
        isReady = try c.decodeIfPresent(Bool.self, forKey: .isReady) ?? false
        isPutAway = try c.decodeIfPresent(Bool.self, forKey: .isPutAway) ?? false
        seenDishes = try c.decodeIfPresent(Set<UUID>.self, forKey: .seenDishes) ?? []
        addedAt = try c.decodeIfPresent(Date.self, forKey: .addedAt) ?? Date(timeIntervalSince1970: 0)
    }

    /// The last day they are here.
    public var until: String { lastDay ?? day }

    public func covers(_ other: String) -> Bool { other >= day && other <= until }

    /// Whether they could be at this meal: every one while they are here, except those over before they arrive.
    public func covers(_ other: String, _ slot: MealSlot) -> Bool {
        guard covers(other) else { return false }
        guard other == day, let arrives else { return true }
        switch slot {
        case .breakfast: return arrives < 11 * 60
        case .lunch: return arrives < 15 * 60
        case .dinner: return arrives < 21 * 60
        case .snack: return true
        }
    }
}

/// Everyone who visits, and when they are coming.
public struct VisitorBook: Codable, Sendable, Hashable {
    public static let maxPeople = 50
    public static let maxVisits = 300
    /// A visit is kept this long after it ends, to count what is usual, then dropped.
    public static let keptDays = 180

    public private(set) var people: [Visitor]
    public private(set) var visits: [Visit]
    /// Offers already answered, by `VisitOffer.key` and `VisitorSuggestion.key`, so each asks once.
    public private(set) var answered: Set<String>
    /// The words about what to note were read and put away. They are said once.
    public var noteSeen: Bool

    public init(people: [Visitor] = [], visits: [Visit] = [], answered: Set<String> = [], noteSeen: Bool = false) {
        self.people = people
        self.visits = visits
        self.answered = answered
        self.noteSeen = noteSeen
    }

    public static let empty = VisitorBook()

    /// Said once, on the first visit to People who visit.
    public static let whatToNote = "Only note what they'd be happy for you to keep. It stays on this device, and you can delete it at any time."

    enum CodingKeys: String, CodingKey { case people, visits, answered, noteSeen }

    /// One person or visit this version can't read is left out, not everyone (`VaultLoss` keeps the file).
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        people = (try c.decodeIfPresent([Lenient<Visitor>].self, forKey: .people) ?? []).compactMap(\.value)
        visits = (try c.decodeIfPresent([Lenient<Visit>].self, forKey: .visits) ?? []).compactMap(\.value)
        answered = (try? c.decodeIfPresent(Set<String>.self, forKey: .answered)) ?? []
        noteSeen = (try? c.decodeIfPresent(Bool.self, forKey: .noteSeen)) ?? false
    }

    // MARK: People

    public func visitor(_ id: Visitor.ID) -> Visitor? { people.first { $0.id == id } }

    /// By name, for the list.
    public var byName: [Visitor] { people.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending } }

    /// The one visitor this names: the whole name, or the short one if only one person has it. Nil when it
    /// could be two people, so nothing is guessed.
    public func resolve(_ name: String) -> Visitor? {
        let wanted = ProfileText.folded(name)
        guard !wanted.isEmpty else { return nil }
        if let whole = people.first(where: { ProfileText.folded($0.name) == wanted }) { return whole }
        let short = people.filter { Visitor.shortName(of: $0.name).map(ProfileText.folded) == wanted }
        return short.count == 1 ? short[0] : nil
    }

    /// A name that can be used: on one line, not too long, and not already a visitor's or a family member's.
    private func checked(_ name: String, except id: Visitor.ID?, family: [String]) throws -> String {
        let name = ProfileText.oneLine(name)
        guard !name.isEmpty else { throw VisitorError.emptyName }
        guard name.count <= FamilyProfile.maxNameLength else { throw VisitorError.nameTooLong }
        let folded = ProfileText.folded(name)
        guard !family.contains(where: { ProfileText.folded($0) == folded }) else { throw VisitorError.inTheFamily(name) }
        guard !people.contains(where: { $0.id != id && ProfileText.folded($0.name) == folded }) else {
            throw VisitorError.nameTaken(name)
        }
        return name
    }

    /// - Parameter family: everyone in the family by name, so no one is in both places.
    @discardableResult
    public mutating func add(named name: String, kind: VisitorKind = .friend, family: [String] = [], now: Date = Date()) throws -> Visitor {
        let name = try checked(name, except: nil, family: family)
        guard people.count < Self.maxPeople else { throw VisitorError.tooMany }
        let visitor = Visitor(name: name, kind: kind, createdAt: now)
        people.append(visitor)
        return visitor
    }

    public mutating func rename(_ id: Visitor.ID, to name: String, family: [String] = []) throws {
        let name = try checked(name, except: id, family: family)
        guard let index = people.firstIndex(where: { $0.id == id }) else { throw VisitorError.noSuchVisitor }
        people[index].name = name
    }

    /// Changes anything but the name and the tags, each cut to its length.
    public mutating func set(_ id: Visitor.ID, kind: VisitorKind? = nil, room: String? = nil, note: String? = nil) {
        guard let index = people.firstIndex(where: { $0.id == id }) else { return }
        if let kind { people[index].kind = kind }
        if let room { people[index].room = String(ProfileText.oneLine(room).prefix(Visitor.maxRoomLength)) }
        if let note { people[index].note = String(note.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Visitor.maxNoteLength)) }
    }

    /// Nil takes it away.
    public mutating func setWarmth(_ degrees: Double?, for id: Visitor.ID) {
        guard let index = people.firstIndex(where: { $0.id == id }) else { return }
        people[index].warmth = RoomWarmth.cleaned(degrees)
    }

    /// Deletes someone, with their visits and everything answered about them.
    public mutating func remove(_ id: Visitor.ID) {
        people.removeAll { $0.id == id }
        visits.removeAll { $0.visitorID == id }
        answered = answered.filter { !$0.contains(id.uuidString) }
    }

    mutating func putBack(_ visitor: Visitor, visits back: [Visit], answered over: [String]) {
        people.append(visitor)
        let here = Set(visits.map(\.id))
        visits += back.filter { !here.contains($0.id) }.prefix(max(0, Self.maxVisits - visits.count))
        answered.formUnion(over)
    }

    /// Adds a tag. One already there, in any case, is left as it is and false comes back.
    @discardableResult
    public mutating func addTag(_ text: String, to field: Visitor.Field, for id: Visitor.ID, source: LearningSource? = nil,
                                now: Date = Date()) throws -> Bool {
        let text = ProfileText.oneLine(text)
        guard !text.isEmpty else { throw VisitorError.emptyTag }
        guard text.count <= ProfileTag.maxLength else { throw VisitorError.tagTooLong }
        guard let index = people.firstIndex(where: { $0.id == id }) else { throw VisitorError.noSuchVisitor }
        var tags = people[index].tags(field)
        guard !tags.contains(where: { ProfileText.folded($0.text) == ProfileText.folded(text) }) else { return false }
        guard tags.count < Visitor.maxTagsPerField else { throw VisitorError.tooManyTags(field.name.lowercased()) }
        tags.append(ProfileTag(text: text, source: source, addedAt: now))
        people[index].setTags(tags, for: field)
        return true
    }

    public mutating func removeTag(_ tag: ProfileTag.ID, from field: Visitor.Field, for id: Visitor.ID) {
        guard let index = people.firstIndex(where: { $0.id == id }) else { return }
        people[index].setTags(people[index].tags(field).filter { $0.id != tag }, for: field)
    }

    public mutating func removeUsualDay(_ weekday: Int, for id: Visitor.ID) {
        guard let index = people.firstIndex(where: { $0.id == id }) else { return }
        people[index].usualDays.removeAll { $0.weekday == weekday }
    }

    mutating func addUsualDay(_ day: UsualDay, for id: Visitor.ID) {
        guard let index = people.firstIndex(where: { $0.id == id }) else { return }
        people[index].usualDays.removeAll { $0.weekday == day.weekday }
        people[index].usualDays.append(day)
        people[index].usualDays.sort { $0.weekday < $1.weekday }
    }

    // MARK: Coming

    public func visit(_ id: Visit.ID) -> Visit? { visits.first { $0.id == id } }

    /// Someone's visits still to come or on now, the soonest first.
    public func upcoming(_ visitor: Visitor.ID? = nil, today: String) -> [Visit] {
        visits.filter { $0.until >= today && (visitor == nil || $0.visitorID == visitor) }
            .sorted { ($0.day, $0.addedAt, $0.id.uuidString) < ($1.day, $1.addedAt, $1.id.uuidString) }
    }

    /// Someone's visits that are over, the latest first.
    public func past(_ visitor: Visitor.ID, today: String) -> [Visit] {
        visits.filter { $0.until < today && $0.visitorID == visitor }.sorted { $0.day > $1.day }
    }

    /// Says someone is coming. A visit of theirs already starting that day is changed, not doubled.
    @discardableResult
    public mutating func coming(_ visitor: Visitor.ID, on day: String, until lastDay: String? = nil, arrives: Int? = nil,
                                now: Date, calendar: Calendar) throws -> Visit {
        guard self.visitor(visitor) != nil else { throw VisitorError.noSuchVisitor }
        let today = MealDay.stamp(now, calendar: calendar)
        guard let start = MealDay.date(day, calendar: calendar) else { throw VisitorError.badDay }
        guard day >= today else { throw VisitorError.dayGone }
        guard Self.days(from: now, to: start, calendar) <= Visit.furthestAhead else { throw VisitorError.badDay }
        var last: String?
        if let lastDay, lastDay != day {
            guard let end = MealDay.date(lastDay, calendar: calendar) else { throw VisitorError.badDay }
            guard end > start, Self.days(from: start, to: end, calendar) <= Visit.longestStay else { throw VisitorError.endsBeforeItStarts }
            last = lastDay
        }
        let arrives = arrives.flatMap { (0..<24 * 60).contains($0) ? $0 : nil }
        answered.insert(VisitOffer.key(visitor, day))
        if let index = visits.firstIndex(where: { $0.visitorID == visitor && $0.day == day }) {
            visits[index].lastDay = last
            visits[index].arrives = arrives
            visits[index].isPutAway = false
            return visits[index]
        }
        let visit = Visit(visitorID: visitor, day: day, lastDay: last, arrives: arrives, addedAt: now)
        visits.append(visit)
        // The oldest goes first when it is full.
        if visits.count > Self.maxVisits {
            visits.sort { $0.day < $1.day }
            visits.removeFirst(visits.count - Self.maxVisits)
        }
        return visit
    }

    public mutating func removeVisit(_ id: Visit.ID) { visits.removeAll { $0.id == id } }

    /// Changes a visit already here. Who it is for and its day stay as they were.
    mutating func change(_ id: Visit.ID, _ change: (inout Visit) -> Void) {
        guard let index = visits.firstIndex(where: { $0.id == id }) else { return }
        change(&visits[index])
    }

    mutating func answer(_ key: String) { answered.insert(key) }

    /// Drops visits long over, and answers about days that have gone. Called as Inglenook unlocks.
    public mutating func dropOld(now: Date, calendar: Calendar) {
        let today = MealDay.stamp(now, calendar: calendar)
        if let cutoff = calendar.date(byAdding: .day, value: -Self.keptDays, to: now).map({ MealDay.stamp($0, calendar: calendar) }) {
            visits.removeAll { $0.until < cutoff }
        }
        answered = answered.filter { key in
            guard let day = VisitOffer.day(ofKey: key) else { return true }
            return day >= today
        }
    }

    private static func days(from start: Date, to end: Date, _ calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: end)).day ?? .max
    }
}

public enum VisitWords {
    public static func list(_ words: [String]) -> String {
        words.count < 2 ? (words.first ?? "") : words.dropLast().joined(separator: ", ") + " and " + (words.last ?? "")
    }
}

extension Vault {
    /// Everyone in the family by name and nickname, for keeping visitors apart from them.
    public var familyNames: [String] {
        profiles.people.filter { !ProfileBook.isUntouchedPlaceholder($0) }.flatMap { [$0.name] + $0.alsoCalled } + people
    }

    /// Every name swapped for a label before anything goes to a brain off the device: the family's, and
    /// people who visit.
    public var nameMask: NameMask {
        NameMask(profiles: profiles, people: people, visitors: visitors.people.map(\.name))
    }
}
