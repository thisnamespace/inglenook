import Foundation

// Family profiles (docs/plans/things-to-do.md, section 1): one per family member, kept in the vault.
// They are Inglenook's own data, not calendar contents, so rule 6 allows them. Every tag a brain
// adds keeps where it came from, and Settings, Privacy, What Inglenook knows lists, edits and deletes them.

public enum ProfileError: Error, Equatable, Sendable, LocalizedError {
    case emptyName
    case nameTooLong
    case nameTaken(String)
    case tooManyProfiles
    case emptyTag
    case tagTooLong
    case tooManyTags(String)
    case noSuchPerson(String)

    public var errorDescription: String? {
        switch self {
        case .emptyName: "Type a name first."
        case .nameTooLong: "Keep the name to \(FamilyProfile.maxNameLength) letters."
        case .nameTaken(let name): "There's already a profile for \(name)."
        case .tooManyProfiles: "Inglenook keeps up to \(ProfileBook.maxProfiles) profiles."
        case .emptyTag: "That's empty."
        case .tagTooLong: "Keep it to a word or two, up to \(ProfileTag.maxLength) letters."
        case .tooManyTags(let field): "There are already \(FamilyProfile.maxTagsPerField) \(field). Delete one first."
        case .noSuchPerson(let person): "There's no profile for \(ProfileText.clean(person)). Add one in Settings, People and invites."
        }
    }
}

/// One like, dislike, food, allergy, access need or membership. A tag the brain added keeps where it
/// came from, as a learned fact does (rule 6).
public struct ProfileTag: Codable, Sendable, Hashable, Identifiable {
    public static let maxLength = 40

    public var id: UUID
    public var text: String
    /// Where a learned tag came from. Nil for one you added.
    public var source: LearningSource?
    /// The brain or app that proposed it, such as "Claude (Anthropic)".
    public var learnedBy: String?
    public var addedAt: Date

    public init(id: UUID = UUID(), text: String, source: LearningSource? = nil, learnedBy: String? = nil, addedAt: Date = Date()) {
        self.id = id
        self.text = text
        self.source = source
        self.learnedBy = learnedBy
        self.addedAt = addedAt
    }

    enum CodingKeys: String, CodingKey { case id, text, source, learnedBy, addedAt }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        text = try c.decode(String.self, forKey: .text)
        // A source from a newer build reads as learned from somewhere this build can't name.
        source = try? c.decodeIfPresent(LearningSource.self, forKey: .source)
        learnedBy = try c.decodeIfPresent(String.self, forKey: .learnedBy)
        addedAt = try c.decodeIfPresent(Date.self, forKey: .addedAt) ?? Date(timeIntervalSince1970: 0)
    }

    public var learned: Bool { source != nil }

    /// As Settings shows it: "Added by you", or "Learned from a question in Ask, by Claude (Anthropic)".
    public var provenance: String {
        guard let source else { return "Added by you" }
        var line = "Learned from \(source.phrase)"
        if let learnedBy, !learnedBy.isEmpty { line += ", by \(BrainKind.inSentence(learnedBy))" }
        return line
    }
}

/// One family member's profile. Birth month and year only, never the full date.
public struct FamilyProfile: Codable, Sendable, Hashable, Identifiable {
    public static let maxNameLength = 40
    public static let maxNotesLength = 200
    public static let maxTagsPerField = 20
    /// Nicknames and other names the person goes by.
    public static let maxAlsoCalled = 8

    public enum Stage: String, Codable, Sendable, CaseIterable, Hashable {
        case adult, child

        public var label: String { self == .adult ? "Adult" : "Child" }
    }

    /// The kinds of tag a profile holds. Allergies are their own field so they can never be lost
    /// among the food tags: they always go with "Ages and interests" (Michael's decision, 13 Dec 2026).
    public enum Field: String, Codable, Sendable, CaseIterable, Hashable {
        case allergies, food, likes, dislikes, access, memberships

        public var name: String {
            switch self {
            case .allergies: "Allergies"
            case .food: "Food"
            case .likes: "Likes"
            case .dislikes: "Dislikes"
            case .access: "Access"
            case .memberships: "Memberships"
            }
        }

        /// Lower case, for "Add climbing to Sam's likes".
        public var phrase: String {
            switch self {
            case .access: "access needs"
            default: name.lowercased()
            }
        }

        /// The add field's placeholder. Short, so it isn't cut off at the largest text sizes.
        public var newPrompt: String {
            switch self {
            case .allergies: "Add an allergy"
            case .food: "Add a food"
            case .likes: "Add a like"
            case .dislikes: "Add a dislike"
            case .access: "Add an access need"
            case .memberships: "Add a membership"
            }
        }

        /// Shown under the field.
        public var example: String {
            switch self {
            case .allergies: "Such as nuts or eggs"
            case .food: "Such as vegetarian"
            case .likes: "Such as dinosaurs or climbing"
            case .dislikes: "Such as loud places"
            case .access: "Such as buggy or step-free"
            case .memberships: "Such as National Trust"
            }
        }
    }

    public var id: UUID
    public var name: String
    public var stage: Stage
    /// 1 to 12, or nil when not given.
    public var birthMonth: Int?
    public var birthYear: Int?
    public var allergies: [ProfileTag]
    /// Said in Settings, People and invites: this person has no known allergies. Until it is said or an allergy is
    /// added, a child in a joined family shows "No allergies entered" in Meals (`FamilyAllergies`).
    public var noKnownAllergies = false
    public var food: [ProfileTag]
    public var likes: [ProfileTag]
    public var dislikes: [ProfileTag]
    public var access: [ProfileTag]
    public var memberships: [ProfileTag]
    /// Free text, up to `maxNotesLength`. Only a brain on your own key at Everything sees it.
    public var notes: String
    /// Nicknames and other names the person goes by, such as "Izzy" for Isabel. Typed in Settings,
    /// People. Web search's shield replaces these as it does the name; no brain is shown them.
    public var alsoCalled: [String] = []
    /// A child's usual nap and bedtime, typed in Settings, People and invites, so a day out fits round them. Bedtime is
    /// in minutes after midnight. No brain is shown either.
    public var nap: NapTime?
    public var bedtime: Int?
    /// Made from a name alone, on a calendar or typed in People, so nobody has said whether they are an adult or a child
    /// yet. People asks, beside the name.
    public var stageIsGuessed: Bool?
    /// The family member this profile belongs to, once family connecting links them.
    public var memberID: UUID?
    public var createdAt: Date

    public init(id: UUID = UUID(), name: String, stage: Stage = .adult, birthMonth: Int? = nil, birthYear: Int? = nil,
                allergies: [ProfileTag] = [], food: [ProfileTag] = [], likes: [ProfileTag] = [], dislikes: [ProfileTag] = [],
                access: [ProfileTag] = [], memberships: [ProfileTag] = [], notes: String = "", memberID: UUID? = nil,
                createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.stage = stage
        self.birthMonth = birthMonth
        self.birthYear = birthYear
        self.allergies = allergies
        self.food = food
        self.likes = likes
        self.dislikes = dislikes
        self.access = access
        self.memberships = memberships
        self.notes = notes
        self.memberID = memberID
        self.createdAt = createdAt
    }

    enum CodingKeys: String, CodingKey {
        case id, name, stage, birthMonth, birthYear, allergies, food, likes, dislikes, access, memberships, notes, alsoCalled
        case memberID, createdAt, noKnownAllergies, nap, bedtime, stageIsGuessed
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        stage = (try? c.decodeIfPresent(Stage.self, forKey: .stage)) ?? .adult
        birthMonth = try c.decodeIfPresent(Int.self, forKey: .birthMonth)
        birthYear = try c.decodeIfPresent(Int.self, forKey: .birthYear)
        allergies = try c.decodeIfPresent([ProfileTag].self, forKey: .allergies) ?? []
        food = try c.decodeIfPresent([ProfileTag].self, forKey: .food) ?? []
        likes = try c.decodeIfPresent([ProfileTag].self, forKey: .likes) ?? []
        dislikes = try c.decodeIfPresent([ProfileTag].self, forKey: .dislikes) ?? []
        access = try c.decodeIfPresent([ProfileTag].self, forKey: .access) ?? []
        memberships = try c.decodeIfPresent([ProfileTag].self, forKey: .memberships) ?? []
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        alsoCalled = try c.decodeIfPresent([String].self, forKey: .alsoCalled) ?? []
        memberID = try c.decodeIfPresent(UUID.self, forKey: .memberID)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date(timeIntervalSince1970: 0)
        noKnownAllergies = try c.decodeIfPresent(Bool.self, forKey: .noKnownAllergies) ?? false
        nap = (try? c.decodeIfPresent(NapTime.self, forKey: .nap)) ?? nil
        bedtime = ((try? c.decodeIfPresent(Int.self, forKey: .bedtime)) ?? nil).flatMap(DayOutWishes.minutes)
        stageIsGuessed = (try? c.decodeIfPresent(Bool.self, forKey: .stageIsGuessed)) ?? nil
    }

    /// A child, or someone nobody has said is an adult yet. Anything only for adults, such as a figure for calories or
    /// weight, asks this and never the stage alone.
    public var mayBeChild: Bool { stage == .child || stageIsGuessed == true }

    /// "Adult" or "Child", or nil until somebody has said which.
    public var stageSaid: Stage? { stageIsGuessed == true ? nil : stage }

    public func tags(_ field: Field) -> [ProfileTag] {
        switch field {
        case .allergies: allergies
        case .food: food
        case .likes: likes
        case .dislikes: dislikes
        case .access: access
        case .memberships: memberships
        }
    }

    public mutating func setTags(_ tags: [ProfileTag], for field: Field) {
        switch field {
        case .allergies: allergies = tags
        case .food: food = tags
        case .likes: likes = tags
        case .dislikes: dislikes = tags
        case .access: access = tags
        case .memberships: memberships = tags
        }
    }

    /// Anything beyond a name: someone already filled in, not just added. A child counts, since a new
    /// profile starts as an adult.
    public var hasDetails: Bool {
        stage != .adult || birthMonth != nil || birthYear != nil || noKnownAllergies || !notes.isEmpty
            || !alsoCalled.isEmpty || nap != nil || bedtime != nil || Field.allCases.contains { !tags($0).isEmpty }
    }

    /// Every tag a brain added, for What Inglenook knows.
    public var learnedTags: [(field: Field, tag: ProfileTag)] {
        Field.allCases.flatMap { field in tags(field).filter(\.learned).map { (field, $0) } }
    }

    /// Age in whole years from the birth month and year. In the birth month itself, the birthday
    /// counts as passed. Nil without a birth year.
    public func age(on date: Date, calendar: Calendar) -> Int? {
        guard let birthYear else { return nil }
        let parts = calendar.dateComponents([.year, .month], from: date)
        guard let year = parts.year, let month = parts.month else { return nil }
        var age = year - birthYear
        if let birthMonth, month < birthMonth { age -= 1 }
        return age >= 0 ? age : nil
    }

    /// Adds a nickname, on one line and no longer than a name. Returns false when it is empty,
    /// already there (or is the name itself), or the list is full.
    @discardableResult
    public mutating func addAlsoCalled(_ nickname: String) -> Bool {
        let nickname = ProfileText.oneLine(nickname)
        guard !nickname.isEmpty, nickname.count <= Self.maxNameLength, alsoCalled.count < Self.maxAlsoCalled else { return false }
        let wanted = ProfileText.folded(nickname)
        guard ProfileText.folded(name) != wanted, !alsoCalled.contains(where: { ProfileText.folded($0) == wanted }) else { return false }
        alsoCalled.append(nickname)
        return true
    }

    /// The notes cut to `maxNotesLength`.
    public static func trimmedNotes(_ notes: String) -> String {
        String(notes.prefix(maxNotesLength))
    }
}

/// How far the family will go for a day out.
public enum TravelLimit: String, Codable, Sendable, CaseIterable, Hashable {
    case halfHour, hour, twoHours, any

    public var label: String {
        switch self {
        case .halfHour: "Up to 30 minutes"
        case .hour: "Up to an hour"
        case .twoHours: "Up to 2 hours"
        case .any: "Any distance"
        }
    }
}

public enum Budget: String, Codable, Sendable, CaseIterable, Hashable {
    case free, low, any

    public var label: String {
        switch self {
        case .free: "Free only"
        case .low: "Low cost"
        case .any: "Any"
        }
    }
}

/// Everyone's profiles, and the family-wide settings for days out.
public struct ProfileBook: Codable, Sendable, Hashable {
    /// The action a brain proposes to add a tag to a profile. It follows the learning switches, as
    /// remembering a fact does (rule 6).
    public static let addTool = "profiles.add"
    public static let maxProfiles = 20
    public static let maxHomeAreaLength = 40

    public var people: [FamilyProfile]
    /// A town or postcode district, never an address. See `HomeArea.cleaned`.
    public var homeArea: String
    public var travel: TravelLimit
    public var budget: Budget
    /// The profile that is you on this device: whoever owns the iPhone, iPad or Mac. Inglenook marks
    /// one on the first unlock (`ensureOwner`), and Settings, People and invites changes it. The mark belongs to
    /// this device, so an encrypted copy never carries it (`Vault.forAnotherDevice`): a copy opened
    /// on someone else's phone must not make them you. Nil until then, or once that profile is deleted.
    public var owner: FamilyProfile.ID?
    /// Names on calendars the family has said the meaning of (`PeopleList.swift`), so none is asked about again.
    public internal(set) var answeredNames: [String] = []
    /// Those the family has said aren't the same person (`SamePerson.swift`), so none is asked about again.
    var keptApart: [KeptApart] = []

    /// The name the owner's profile has until the person renames it.
    public static let ownerPlaceholderName = "Me"

    public init(people: [FamilyProfile] = [], homeArea: String = "", travel: TravelLimit = .hour, budget: Budget = .any,
                owner: FamilyProfile.ID? = nil) {
        self.people = people
        self.homeArea = homeArea
        self.travel = travel
        self.budget = budget
        self.owner = owner
    }

    public static let empty = ProfileBook()

    enum CodingKeys: String, CodingKey { case people, homeArea, travel, budget, owner, answeredNames, keptApart }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // One person this version can't read is left out, not everyone (`VaultLoss` keeps the file).
        people = (try c.decodeIfPresent([Lenient<FamilyProfile>].self, forKey: .people) ?? []).compactMap(\.value)
        homeArea = try c.decodeIfPresent(String.self, forKey: .homeArea) ?? ""
        travel = (try? c.decodeIfPresent(TravelLimit.self, forKey: .travel)) ?? .hour
        budget = (try? c.decodeIfPresent(Budget.self, forKey: .budget)) ?? .any
        owner = try? c.decodeIfPresent(UUID.self, forKey: .owner)
        answeredNames = (try? c.decodeIfPresent([String].self, forKey: .answeredNames)) ?? []
        keptApart = ((try? c.decodeIfPresent([Lenient<KeptApart>].self, forKey: .keptApart)) ?? []).compactMap(\.value)
    }

    /// The owner is always written, as null when there is none, so a vault saved by this build can
    /// be told from one saved before there was an owner (see `Vault.init(from:)`).
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(people, forKey: .people)
        try c.encode(homeArea, forKey: .homeArea)
        try c.encode(travel, forKey: .travel)
        try c.encode(budget, forKey: .budget)
        try c.encode(owner, forKey: .owner)
        if !answeredNames.isEmpty { try c.encode(answeredNames, forKey: .answeredNames) }
        if !keptApart.isEmpty { try c.encode(keptApart, forKey: .keptApart) }
    }

    public func profile(_ id: FamilyProfile.ID) -> FamilyProfile? {
        people.first { $0.id == id }
    }

    /// The profile that is you on this device, or nil when none is marked.
    public var ownerProfile: FamilyProfile? { owner.flatMap(profile) }

    /// Makes sure one profile is marked as you on this device. With none marked, or the marked one
    /// deleted, it adds an empty adult profile called "Me" for the person to fill in or rename, and
    /// marks that. A profile already called "Me" is never taken over, since it may be someone else's
    /// from a restored copy: the new one is "Me 2". Nothing is added when the book is full. Returns
    /// true when the book changed.
    @discardableResult
    public mutating func ensureOwner(now: Date = Date()) -> Bool {
        if ownerProfile != nil { return false }
        let hadMark = owner != nil
        owner = nil
        guard people.count < Self.maxProfiles else { return hadMark }
        let profile = FamilyProfile(name: placeholderName(), stage: .adult, createdAt: now)
        people.append(profile)
        owner = profile.id
        return true
    }

    /// A profile just deleted, with where it was, so Undo puts it back as it was. Held in memory
    /// only, for a short while, and never written anywhere (rule 6).
    public struct Removed: Sendable, Hashable {
        public let profile: FamilyProfile
        let index: Int
        let wasOwner: Bool
    }

    /// Deletes one profile, and everything in it. Nil when it is already gone.
    public mutating func remove(_ id: FamilyProfile.ID) -> Removed? {
        guard let index = people.firstIndex(where: { $0.id == id }) else { return nil }
        let profile = people.remove(at: index)
        return Removed(profile: profile, index: index, wasOwner: owner == id)
    }

    /// Undo: puts a deleted profile back where it was. It is you on this device again only if no
    /// other profile has been made you since. Nothing changes if it is already back.
    public mutating func restore(_ removed: Removed) {
        guard !people.contains(where: { $0.id == removed.profile.id }) else { return }
        people.insert(removed.profile, at: min(removed.index, people.count))
        if removed.wasOwner, ownerProfile == nil { owner = removed.profile.id }
    }

    /// "Me", or "Me 2", "Me 3" when that is taken.
    private func placeholderName() -> String {
        let taken = Set(people.map { ProfileText.folded($0.name) })
        var name = Self.ownerPlaceholderName
        var number = 2
        while taken.contains(ProfileText.folded(name)) {
            name = "\(Self.ownerPlaceholderName) \(number)"
            number += 1
        }
        return name
    }

    /// True for a profile `ensureOwner` made that nobody has touched: still called "Me" (or "Me 2"),
    /// an adult, with no birth date, tags or notes, and not linked to a family member.
    public static func isUntouchedPlaceholder(_ profile: FamilyProfile) -> Bool {
        let name = ProfileText.folded(profile.name)
        let base = ProfileText.folded(ownerPlaceholderName)
        let isPlaceholderName = name == base
            || (name.hasPrefix(base + " ") && Int(name.dropFirst(base.count + 1)) != nil)
        return isPlaceholderName && profile.stage == .adult && profile.birthMonth == nil && profile.birthYear == nil
            && FamilyProfile.Field.allCases.allSatisfy { profile.tags($0).isEmpty }
            && profile.notes.isEmpty && profile.alsoCalled.isEmpty && profile.memberID == nil
    }

    /// The labels a cloud brain sees in place of names at "Ages and interests".
    public var labels: ProfileLabels { ProfileLabels(people) }

    /// The profile a brain or an AI app named, by name or by the label it was shown, such as "Child B".
    public func resolve(_ person: String) -> FamilyProfile? {
        let wanted = ProfileText.folded(person)
        guard !wanted.isEmpty else { return nil }
        if let named = people.first(where: { ProfileText.folded($0.name) == wanted }) { return named }
        return labels.id(for: person).flatMap(profile)
    }

    /// Adds a profile for a name not already used. Returns it.
    @discardableResult
    public mutating func addProfile(named name: String, stage: FamilyProfile.Stage = .adult, now: Date = Date()) throws -> FamilyProfile {
        let name = ProfileText.oneLine(name)
        guard !name.isEmpty else { throw ProfileError.emptyName }
        guard name.count <= FamilyProfile.maxNameLength else { throw ProfileError.nameTooLong }
        guard people.count < Self.maxProfiles else { throw ProfileError.tooManyProfiles }
        guard !people.contains(where: { ProfileText.folded($0.name) == ProfileText.folded(name) }) else {
            throw ProfileError.nameTaken(name)
        }
        let profile = FamilyProfile(name: name, stage: stage, createdAt: now)
        people.append(profile)
        return profile
    }

    /// Adds someone by name alone. They may be a child until somebody says which, and that is asked beside their name.
    @discardableResult
    public mutating func addByName(_ name: String, now: Date = Date()) throws -> FamilyProfile {
        var made = try addProfile(named: name, now: now)
        made.stageIsGuessed = true
        if let index = people.firstIndex(where: { $0.id == made.id }) { people[index] = made }
        return made
    }

    /// Adds a tag to one of a profile's fields. A tag already there, in any case, is left as it is,
    /// and nil comes back. A brain's tag keeps where it came from (rule 6).
    @discardableResult
    public mutating func addTag(_ text: String, to field: FamilyProfile.Field, for id: FamilyProfile.ID,
                                source: LearningSource? = nil, learnedBy: String? = nil, now: Date = Date()) throws -> ProfileTag? {
        let text = ProfileText.oneLine(text)
        guard !text.isEmpty else { throw ProfileError.emptyTag }
        guard text.count <= ProfileTag.maxLength else { throw ProfileError.tagTooLong }
        guard let index = people.firstIndex(where: { $0.id == id }) else { throw ProfileError.noSuchPerson("that person") }
        var tags = people[index].tags(field)
        if tags.contains(where: { ProfileText.folded($0.text) == ProfileText.folded(text) }) { return nil }
        guard tags.count < FamilyProfile.maxTagsPerField else { throw ProfileError.tooManyTags(field.phrase) }
        let tag = ProfileTag(text: text, source: source, learnedBy: learnedBy, addedAt: now)
        tags.append(tag)
        people[index].setTags(tags, for: field)
        return tag
    }

    public mutating func removeTag(_ tagID: ProfileTag.ID, from field: FamilyProfile.Field, for id: FamilyProfile.ID) {
        guard let index = people.firstIndex(where: { $0.id == id }) else { return }
        people[index].setTags(people[index].tags(field).filter { $0.id != tagID }, for: field)
    }

    /// Fills in the name in place of a label in an action's "person", so a proposal says "Sam"
    /// on screen when the brain only saw "Child B". Anything else is left as it is.
    public func resolvingLabels(in action: ProposedAction) -> ProposedAction {
        guard let person = action.arguments["person"], let id = labels.id(for: person), let profile = profile(id) else {
            return action
        }
        var copy = action
        copy.arguments["person"] = profile.name
        return copy
    }
}

/// "Adult A", "Child B": the names a cloud brain sees at "Ages and interests". One letter per
/// person, in the order the profiles are listed. They map back to names on the device.
public struct ProfileLabels: Sendable, Hashable {
    private let byID: [UUID: String]
    private let order: [(UUID, String)]

    public init(_ people: [FamilyProfile]) {
        var pairs: [(UUID, String)] = []
        for (index, person) in people.enumerated() {
            pairs.append((person.id, "\(person.stage.label) \(Self.letters(index))"))
        }
        order = pairs
        byID = Dictionary(pairs, uniquingKeysWith: { first, _ in first })
    }

    public static func == (lhs: ProfileLabels, rhs: ProfileLabels) -> Bool { lhs.byID == rhs.byID }
    public func hash(into hasher: inout Hasher) { hasher.combine(byID) }

    /// A, B, … Z, then AA, AB.
    static func letters(_ index: Int) -> String {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        var n = index, result = ""
        repeat {
            result = String(alphabet[n % 26]) + result
            n = n / 26 - 1
        } while n >= 0
        return result
    }

    public func label(for id: UUID) -> String? { byID[id] }

    /// The profile a label names. Case and anything after a comma, such as the age, are ignored.
    public func id(for label: String) -> UUID? {
        let head = label.split(separator: ",").first.map(String.init) ?? label
        let wanted = ProfileText.folded(head)
        return order.first { ProfileText.folded($0.1) == wanted }?.0
    }

    /// The brain's words with each label it was shown put back to the person's name.
    public func restoringNames(in text: String, people: [FamilyProfile]) -> String {
        let names = Dictionary(people.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        var result = text
        // Longest first, so "Child AB" is never read as "Child A" and a stray B.
        for (id, label) in order.sorted(by: { $0.1.count > $1.1.count }) {
            guard let name = names[id] else { continue }
            let pattern = "\\b" + NSRegularExpression.escapedPattern(for: label) + "\\b"
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            let range = NSRange(result.startIndex..., in: result)
            result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: NSRegularExpression.escapedTemplate(for: name))
        }
        return result
    }
}

/// What a brain is shown of the profiles, at the level it may see (docs/plans/things-to-do.md, section 2).
public enum ProfileBrief {
    public static let familyItemID = "family"
    /// Beside the owner's label, at "Ages and interests" and above.
    public static let ownerNote = "Owns this device, so usually the one asking"

    /// How much of the profiles this brain may see. Apple's on-device brain sees everything Inglenook
    /// can read; a brain off the device gets `AccessPolicy.cloudVisibility(for:yourKey:)` (rule 8).
    public static func level(policy: AccessPolicy, leavesDevice: Bool, yourKey: Bool) -> CloudVisibility {
        guard policy.grant(for: .profiles).access >= .read else { return .none }
        return leavesDevice ? policy.cloudVisibility(for: .profiles, yourKey: yourKey) : .full
    }

    public static func items(_ book: ProfileBook, policy: AccessPolicy, leavesDevice: Bool, yourKey: Bool,
                             now: Date, calendar: Calendar) -> [ContextItem] {
        items(book, level: level(policy: policy, leavesDevice: leavesDevice, yourKey: yourKey), now: now, calendar: calendar)
    }

    /// One item per person and one for the family.
    /// - Nothing: no items at all.
    /// - Ages and interests (`.summary`): a label in place of the name, the age, and every tag.
    ///   Allergies come first and always go: a suggestion that ignores one is worse than none.
    ///   The owner's item says it is theirs (`ownerNote`). No names, no notes.
    /// - Everything (`.full`): the name and the notes too, in the item's detail, which
    ///   `ContextGate` drops at "Ages and interests".
    public static func items(_ book: ProfileBook, level: CloudVisibility, now: Date, calendar: Calendar) -> [ContextItem] {
        guard level > .none else { return [] }
        let labels = book.labels
        var items: [ContextItem] = book.people.enumerated().map { index, person in
            // The label and age always lead, so the gate's cut at "Ages and interests", which drops
            // the detail, can never leave a name behind, whichever brain the items reach.
            let who = [labels.label(for: person.id) ?? person.stage.label, person.age(on: now, calendar: calendar).map(String.init)]
                .compactMap { $0 }.joined(separator: ", ")
            var parts = [who]
            // Whose device this is, so "my" and "me" in a question have someone to mean. A label, never a name.
            if person.id == book.owner { parts.append(ownerNote) }
            for field in FamilyProfile.Field.allCases {
                let tags = person.tags(field).map { ProfileText.oneLine($0.text) }.filter { !$0.isEmpty }
                guard !tags.isEmpty else { continue }
                parts.append("\(field.name): \(tags.joined(separator: ", "))")
            }
            var detail = ["Name: \(ProfileText.oneLine(person.name))"]
            let notes = ProfileText.oneLine(person.notes)
            if !notes.isEmpty { detail.append("Notes: \(notes)") }
            return ContextItem(id: "P\(index + 1)", source: .profiles, title: parts.joined(separator: ". "),
                               detail: level == .full ? detail.joined(separator: ". ") : nil)
        }
        var family: [String] = []
        let area = ProfileText.oneLine(book.homeArea)
        if !area.isEmpty { family.append("Home area: \(area)") }
        if !book.people.isEmpty || !area.isEmpty {
            family.append("Travel: \(book.travel.label.lowercased())")
            family.append("Budget: \(book.budget.label.lowercased())")
            items.append(ContextItem(id: familyItemID, source: .profiles, title: "Family. " + family.joined(separator: ". ")))
        }
        return items
    }
}

/// A town or postcode district, never an address.
public enum HomeArea {
    /// The area as kept. A full UK postcode anywhere in it is cut to its district ("GU1 4AB" becomes
    /// "GU1"), and the rest dropped, since that would be an address. At most `ProfileBook.maxHomeAreaLength`.
    public static func cleaned(_ text: String) -> String {
        let line = ProfileText.oneLine(text)
        let pattern = "\\b([A-Z]{1,2}[0-9][A-Z0-9]?)\\s*[0-9][A-Z]{2}\\b"
        if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
           let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
           let district = Range(match.range(at: 1), in: line) {
            return line[district].uppercased()
        }
        return String(line.prefix(ProfileBook.maxHomeAreaLength))
    }

    /// The area an address is in: the first half of its postcode, or else its town. Never the house or the street. Nil when
    /// neither can be told from it.
    public static func inAddress(_ address: String) -> String? {
        let line = ProfileText.oneLine(address), district = cleaned(line)
        // Cut to its district only when there was a whole postcode in it.
        if district.count <= 4, district != line, district.contains(where: \.isNumber) { return district }
        let countries: Set<String> = ["uk", "united kingdom", "england", "scotland", "wales", "northern ireland", "great britain"]
        let parts = line.split(separator: ",").map { ProfileText.oneLine(String($0)) }.filter { !$0.isEmpty && !countries.contains($0.lowercased()) }
        // The street comes first, so one part alone may be a street.
        let streets: Set<String> = ["street", "road", "lane", "avenue", "grove", "close", "drive", "way", "crescent", "terrace", "place", "court",
                                    "gardens", "square", "mews", "hill", "row", "walk", "rise", "view", "park", "st", "rd", "ave"]
        guard parts.count > 1, let town = parts.last, !town.contains(where: \.isNumber), town.count <= ProfileBook.maxHomeAreaLength,
              let end = town.lowercased().split(separator: " ").last, !streets.contains(String(end)) else { return nil }
        return town
    }
}

enum ProfileText {
    static func oneLine(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
    }

    static func folded(_ text: String) -> String {
        oneLine(text).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// A name a brain wrote, on one line and cut short, for an error message.
    static func clean(_ text: String) -> String {
        String(oneLine(text).prefix(40))
    }
}
