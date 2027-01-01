import Foundation

// Days out that learn (Michael, 26 Dec 2026; docs/plans/things-to-do.md). Where the family went, who
// went and how each of them liked it. Inglenook's own facts, kept in the vault and listed in Settings,
// What Inglenook knows (rule 6). Plain code, on this device: no brain is shown any of it.

/// A kind of place. Each is searched for in Apple Maps by its own words.
public enum OutingKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case castle, museum, zoo, aquarium, farm, park, garden, woodland, beach
    case softPlay, themePark, climbing, swimming, trampolines, miniGolf, bowling
    case cinema, theatre, library, railway

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .castle: "Castle or old house"
        case .museum: "Museum"
        case .zoo: "Zoo or wildlife park"
        case .aquarium: "Aquarium"
        case .farm: "Farm park"
        case .park: "Park"
        case .garden: "Garden"
        case .woodland: "Woodland walk"
        case .beach: "Beach"
        case .softPlay: "Soft play"
        case .themePark: "Theme park"
        case .climbing: "Climbing"
        case .swimming: "Swimming pool"
        case .trampolines: "Trampoline park"
        case .miniGolf: "Mini golf"
        case .bowling: "Bowling"
        case .cinema: "Cinema"
        case .theatre: "Theatre"
        case .library: "Library"
        case .railway: "Steam railway"
        }
    }

    /// Plural, for a like: "Sam likes castles".
    public var plural: String {
        switch self {
        case .castle: "castles"
        case .museum: "museums"
        case .zoo: "zoos"
        case .aquarium: "aquariums"
        case .farm: "farms"
        case .park: "parks"
        case .garden: "gardens"
        case .woodland: "woodland walks"
        case .beach: "beaches"
        case .softPlay: "soft play"
        case .themePark: "theme parks"
        case .climbing: "climbing"
        case .swimming: "swimming"
        case .trampolines: "trampolines"
        case .miniGolf: "mini golf"
        case .bowling: "bowling"
        case .cinema: "the cinema"
        case .theatre: "the theatre"
        case .library: "libraries"
        case .railway: "steam trains"
        }
    }

    /// What Apple Maps is asked for. Nothing about the family.
    public var search: String {
        switch self {
        case .castle: "castle"
        case .museum: "museum"
        case .zoo: "zoo"
        case .aquarium: "aquarium"
        case .farm: "farm park"
        case .park: "country park"
        case .garden: "gardens to visit"
        case .woodland: "woodland walk"
        case .beach: "beach"
        case .softPlay: "soft play"
        case .themePark: "theme park"
        case .climbing: "climbing centre"
        case .swimming: "leisure pool"
        case .trampolines: "trampoline park"
        case .miniGolf: "mini golf"
        case .bowling: "bowling"
        case .cinema: "cinema"
        case .theatre: "theatre"
        case .library: "library"
        case .railway: "steam railway"
        }
    }

    /// Words in a like or a dislike that mean this kind. Whole words, lower case.
    var words: Set<String> {
        switch self {
        case .castle: ["castle", "castles", "history", "knights", "historic", "ruins", "forts"]
        case .museum: ["museum", "museums", "dinosaurs", "dinosaur", "history", "science", "space", "art", "galleries", "exhibitions"]
        case .zoo: ["zoo", "zoos", "animals", "wildlife", "lions", "safari"]
        case .aquarium: ["aquarium", "aquariums", "fish", "sharks", "sea", "animals"]
        case .farm: ["farm", "farms", "tractors", "tractor", "animals", "goats", "horses", "ponies"]
        case .park: ["park", "parks", "playground", "playgrounds", "football", "scooters", "scooting", "cycling", "outdoors", "picnics"]
        case .garden: ["garden", "gardens", "gardening", "flowers", "plants"]
        case .woodland: ["woods", "woodland", "forest", "walks", "walking", "hiking", "nature", "outdoors", "dens", "birds"]
        case .beach: ["beach", "beaches", "sea", "seaside", "sand", "sandcastles", "surfing"]
        case .softPlay: ["soft", "play"]
        case .themePark: ["rides", "rollercoasters", "rollercoaster", "theme"]
        case .climbing: ["climbing", "bouldering"]
        case .swimming: ["swimming", "swim", "water", "slides"]
        case .trampolines: ["trampolines", "trampolining", "trampoline", "bouncing"]
        case .miniGolf: ["golf"]
        case .bowling: ["bowling"]
        case .cinema: ["cinema", "films", "film", "movies"]
        case .theatre: ["theatre", "theater", "shows", "musicals", "plays", "panto", "pantomime"]
        case .library: ["library", "libraries", "books", "reading"]
        case .railway: ["trains", "train", "railways", "railway", "steam"]
        }
    }

    public var outdoors: Bool {
        switch self {
        case .zoo, .farm, .park, .garden, .woodland, .beach, .themePark, .miniGolf, .railway: true
        case .castle, .museum, .aquarium, .softPlay, .climbing, .swimming, .trampolines, .bowling, .cinema, .theatre, .library: false
        }
    }

    /// Usually free to walk into. The rest may charge, and Inglenook doesn't know how much.
    public var usuallyFree: Bool { [.park, .woodland, .beach, .library].contains(self) }

    /// Loud and busy as a rule, for someone who doesn't like that.
    var isLoud: Bool { [.softPlay, .themePark, .trampolines, .bowling, .swimming].contains(self) }

    /// Much of it on foot, for someone who doesn't like long walks.
    var isAWalk: Bool { [.woodland, .garden].contains(self) }

    /// The oldest a child tends to enjoy it. Nil for any age.
    var oldest: Int? {
        switch self {
        case .softPlay: 10
        case .farm: 12
        default: nil
        }
    }

    /// The youngest it suits.
    var youngest: Int? {
        switch self {
        case .climbing, .theatre: 5
        case .trampolines, .miniGolf, .bowling, .cinema: 4
        default: nil
        }
    }

    /// How long a visit takes at least, in minutes, so a short gap isn't offered a day out.
    public var visitMinutes: Int {
        switch self {
        case .themePark, .zoo: 240
        case .castle, .museum, .aquarium, .farm, .beach, .railway, .theatre, .cinema: 120
        default: 90
        }
    }
}

/// A place Apple Maps knows.
public struct OutingPlace: Codable, Sendable, Hashable, Identifiable {
    public static let maxNameLength = 80

    public var name: String
    public var kind: OutingKind
    public var point: GeoPoint?
    public var id: String { OutingPlace.key(name) }

    public init(name: String, kind: OutingKind, point: GeoPoint? = nil) {
        self.name = String(ProfileText.oneLine(name).prefix(OutingPlace.maxNameLength))
        self.kind = kind
        self.point = point
    }

    /// The same place written two ways is one: "Corfe Castle" and "corfe castle".
    static func key(_ name: String) -> String { ProfileText.folded(name).filter { $0.isLetter || $0.isNumber } }
}

public enum OutingRating: String, Codable, Sendable, CaseIterable, Identifiable {
    case loved, fine, notForMe
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .loved: "Loved it"
        case .fine: "Fine"
        case .notForMe: "Not for me"
        }
    }
}

/// A day out: the place, the day, who went and how each person liked it.
public struct Outing: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var place: OutingPlace
    /// "2027-05-01".
    public var day: String
    /// Who went, as `FamilyProfile` ids.
    public var who: [UUID]
    /// Keyed by the profile id as text, so the file is an object.
    private var ratings: [String: OutingRating]
    public var goAgain: Bool?
    /// True once "How was it?" was answered or skipped: it is never asked twice.
    public var asked: Bool
    /// What to take, with what is in the bag, when it was chosen as a whole day out.
    public var pack: [PackItem]?
    /// When to leave, in minutes after midnight, on a day chosen as a whole.
    public var leaveAt: Int?

    public init(id: UUID = UUID(), place: OutingPlace, day: String, who: [UUID], ratings: [UUID: OutingRating] = [:],
                goAgain: Bool? = nil, asked: Bool = false) {
        self.id = id
        self.place = place
        self.day = day
        self.who = who
        self.ratings = Dictionary(ratings.map { ($0.key.uuidString, $0.value) }, uniquingKeysWith: { first, _ in first })
        self.goAgain = goAgain
        self.asked = asked
    }

    public func rating(for person: UUID) -> OutingRating? { ratings[person.uuidString] }
    public mutating func rate(_ rating: OutingRating?, for person: UUID) { ratings[person.uuidString] = rating }
    public var isRated: Bool { !ratings.isEmpty }

    public func date(calendar: Calendar) -> Date? { MealDay.date(day, calendar: calendar) }
}

/// An idea passed over, so it isn't offered again soon.
public struct OutingPass: Codable, Sendable, Hashable, Identifiable {
    public enum Reason: String, Codable, Sendable, CaseIterable, Identifiable {
        case tooFar, tooDear, notForUs, notNow
        public var id: String { rawValue }
        public var label: String {
            switch self {
            case .tooFar: "Too far"
            case .tooDear: "Too dear"
            case .notForUs: "Not for us"
            case .notNow: "Not this time"
            }
        }
    }

    public var id: UUID
    public var place: OutingPlace
    public var reason: Reason
    public var day: String
    /// How long the drive was, for "Too far".
    public var driveMinutes: Int?

    public init(id: UUID = UUID(), place: OutingPlace, reason: Reason, day: String, driveMinutes: Int? = nil) {
        self.id = id
        self.place = place
        self.reason = reason
        self.day = day
        self.driveMinutes = driveMinutes
    }
}

/// Everything Inglenook knows about the family's days out. In the vault only.
public struct OutingBook: Codable, Sendable, Equatable {
    public static let maxOutings = 500
    public static let maxPasses = 200

    /// Newest last.
    public private(set) var outings: [Outing]
    public private(set) var passes: [OutingPass]
    /// Likes it offered to add and was told not to, as "person|kind", so each is asked once.
    public private(set) var declined: Set<String>
    /// "What have you noticed?" may ask a cloud brain, with no names (`LearnedHistory`). Off to start with.
    public var mayAskWhatWasNoticed = false
    /// How the family likes to go: by car or train, what to keep it under, and when lunch and tea are.
    public var wishes = DayOutWishes()
    /// The family's own changes to what to take, by kind of place.
    public internal(set) var packs: [OutingPack] = []
    /// Things to make at home: what is usually in, what was made and what was kept (`CraftBook`).
    public var crafts = CraftBook()
    /// A day out being looked at and not chosen yet, on this device only (`DayOutDraft`).
    public var draft: DayOutDraft?

    public static let empty = OutingBook()

    public init() {
        outings = []
        passes = []
        declined = []
    }

    enum CodingKeys: String, CodingKey { case outings, passes, declined, mayAskWhatWasNoticed, wishes, packs, crafts, draft }

    /// One this build can't read, such as a kind of place from a newer one, is dropped and the rest kept.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        outings = (try? c.decodeIfPresent([Lenient<Outing>].self, forKey: .outings))?.compactMap(\.value) ?? []
        passes = (try? c.decodeIfPresent([Lenient<OutingPass>].self, forKey: .passes))?.compactMap(\.value) ?? []
        declined = (try? c.decodeIfPresent(Set<String>.self, forKey: .declined)) ?? []
        mayAskWhatWasNoticed = (try? c.decodeIfPresent(Bool.self, forKey: .mayAskWhatWasNoticed)) ?? false
        wishes = (try? c.decodeIfPresent(DayOutWishes.self, forKey: .wishes)) ?? DayOutWishes()
        packs = (try? c.decodeIfPresent([Lenient<OutingPack>].self, forKey: .packs))?.compactMap(\.value) ?? []
        crafts = (try? c.decodeIfPresent(CraftBook.self, forKey: .crafts)) ?? CraftBook()
        draft = (try? c.decodeIfPresent(DayOutDraft.self, forKey: .draft)) ?? nil
    }

    /// Adds a day out, or changes the one with its id.
    public mutating func set(_ outing: Outing) {
        guard !outing.place.name.isEmpty else { return }
        if let index = outings.firstIndex(where: { $0.id == outing.id }) {
            outings[index] = outing
        } else {
            outings.append(outing)
        }
        outings.sort { ($0.day, $0.place.name) < ($1.day, $1.place.name) }
        if outings.count > Self.maxOutings { outings.removeFirst(outings.count - Self.maxOutings) }
    }

    public mutating func remove(_ id: Outing.ID) { outings.removeAll { $0.id == id } }

    public mutating func pass(_ pass: OutingPass) {
        passes.removeAll { $0.place.id == pass.place.id }
        passes.append(pass)
        if passes.count > Self.maxPasses { passes.removeFirst(passes.count - Self.maxPasses) }
    }

    public mutating func removePass(_ id: OutingPass.ID) { passes.removeAll { $0.id == id } }

    /// Forgets someone whose profile was deleted. A day out nobody left was on goes too.
    public mutating func forget(_ person: UUID) {
        outings = outings.compactMap { outing in
            guard outing.who.contains(person) else { return outing }
            var outing = outing
            outing.rate(nil, for: person)
            outing.who.removeAll { $0 == person }
            return outing.who.isEmpty ? nil : outing
        }
        declined = declined.filter { !$0.hasPrefix(person.uuidString) }
        draft = draft?.without(person)
    }

    // MARK: How was it?

    /// The day out to ask about: over, not asked about yet, and in the last two weeks. The newest first.
    /// On the day itself, only from the evening.
    public func toAsk(now: Date, calendar: Calendar) -> Outing? {
        let today = MealDay.stamp(now, calendar: calendar)
        let evening = calendar.component(.hour, from: now) >= 17
        guard let oldest = calendar.date(byAdding: .day, value: -14, to: now).map({ MealDay.stamp($0, calendar: calendar) }) else { return nil }
        return outings.last { !$0.asked && $0.day >= oldest && ($0.day < today || ($0.day == today && evening)) }
    }

    /// A like worth adding to someone's profile: a kind of place they loved twice and never disliked,
    /// that no like of theirs already says. Asked once.
    public func likeToOffer(profiles: [FamilyProfile]) -> (person: FamilyProfile, kind: OutingKind)? {
        for person in profiles {
            let theirs = outings.compactMap { outing in outing.rating(for: person.id).map { (outing.place.kind, $0) } }
            for kind in OutingKind.allCases {
                let ratings = theirs.filter { $0.0 == kind }.map(\.1)
                guard ratings.filter({ $0 == .loved }).count >= 2, !ratings.contains(.notForMe),
                      !declined.contains(Self.offer(person.id, kind)),
                      !person.likes.contains(where: { OutingScorer.mentions($0.text, kind) }) else { continue }
                return (person, kind)
            }
        }
        return nil
    }

    /// A dislike worth adding, the other way round: a kind of place that wasn't for them twice and that they
    /// never loved. Asked once.
    public func dislikeToOffer(profiles: [FamilyProfile]) -> (person: FamilyProfile, kind: OutingKind)? {
        for person in profiles {
            let theirs = outings.compactMap { outing in outing.rating(for: person.id).map { (outing.place.kind, $0) } }
            for kind in OutingKind.allCases {
                let ratings = theirs.filter { $0.0 == kind }.map(\.1)
                guard ratings.filter({ $0 == .notForMe }).count >= 2, !ratings.contains(.loved),
                      !declined.contains(Self.dislikeOffer(person.id, kind)),
                      !person.dislikes.contains(where: { OutingScorer.mentions($0.text, kind) }),
                      // A like they already have of it is theirs to change, not this to argue with.
                      !person.likes.contains(where: { OutingScorer.mentions($0.text, kind) }) else { continue }
                return (person, kind)
            }
        }
        return nil
    }

    public mutating func declineDislike(_ kind: OutingKind, for person: UUID) { declined.insert(Self.dislikeOffer(person, kind)) }

    private static func dislikeOffer(_ person: UUID, _ kind: OutingKind) -> String { offer(person, kind) + "|dislike" }

    public mutating func declineLike(_ kind: OutingKind, for person: UUID) { declined.insert(Self.offer(person, kind)) }

    private static func offer(_ person: UUID, _ kind: OutingKind) -> String { person.uuidString + "|" + kind.rawValue }

    /// One person's days out, newest first, for their page.
    public func outings(for person: UUID) -> [Outing] { outings.filter { $0.who.contains(person) }.reversed() }

    /// The kinds of place one person loved, the most loved first and then in the order they were first
    /// loved. Plain code, on this device: what "What have you noticed?" shows before any AI is asked.
    public func lovedKinds(for person: UUID) -> [OutingKind] {
        var counts: [OutingKind: Int] = [:]
        var order: [OutingKind] = []
        for outing in outings where outing.rating(for: person) == .loved {
            if counts[outing.place.kind] == nil { order.append(outing.place.kind) }
            counts[outing.place.kind, default: 0] += 1
        }
        return order.enumerated().sorted { lhs, rhs in
            let (l, r) = (counts[lhs.element] ?? 0, counts[rhs.element] ?? 0)
            return l != r ? l > r : lhs.offset < rhs.offset
        }.map(\.element)
    }
}
