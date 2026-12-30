import Foundation

// What this phone keeps about the home's abilities, inside the link and so in the vault only, on this device only, and
// deleted by Unlink (30 Dec 2026): which were said yes to, whose profile at home is whose, the facts the family tapped to
// keep, and what those are learned from. Listed in Settings, What Inglenook knows.
//
// Never kept: an answer, a title, a picture, a question, or a list of what was watched or asked. A fact is worked out by
// plain code from the one answer on screen, offered, and kept only on a tap. To offer a routine, one count is kept for an
// ability: the day of the week and the hour it was asked at, and how many weeks running. It goes when a week is missed.

/// Something learned from the home, in one sentence of ours.
public struct HomeFact: Codable, Sendable, Hashable, Identifiable {
    public static let longest = 120

    public var id: UUID
    public var text: String
    public var sort: HomeSort
    /// Who it is about, when it is about one person.
    public var person: UUID?
    public var at: Date
    public var edited: Bool

    public init(id: UUID = UUID(), text: String, sort: HomeSort, person: UUID? = nil, at: Date, edited: Bool = false) {
        self.id = id
        self.text = HomeLinkText.line(text, most: Self.longest)
        self.sort = sort
        self.person = person
        self.at = at
        self.edited = edited
    }

    /// Learned from a photo, so no brain off this device is ever told it, whatever is chosen.
    public var isFromPhotos: Bool { sort == .photos }

    public var provenance: String { "Learned from your home, \(sort.name)" + (edited ? ". Edited by you" : "") }
}

/// Which ability a skill of the family's runs, in place of asking a brain.
public struct HomeRoutine: Codable, Sendable, Hashable {
    public var ability: String
    public var values: HomeValues

    public init(ability: String, values: HomeValues = [:]) {
        self.ability = ability
        self.values = values
    }
}

public struct HomeAbilityBook: Codable, Sendable, Equatable {
    static let mostFacts = 200, mostPassed = 400
    /// How many weeks running something is asked for at the same time before a routine is offered.
    public static let weeksToOffer = 3

    /// A yes to one ability, for exactly what was shown. What it is and the phrases for it are kept, so a question is
    /// matched here and the home isn't asked for its list each time.
    public struct Yes: Codable, Sendable, Hashable {
        public var ability: HomeAbility
        public var print: String
        public var at: Date
        /// A change that goes without a tap each time. Only where `HomeAbilityRules.alwaysWaits` lets it.
        public var goesByItself = false

        public var name: String { ability.name }
    }

    /// When one ability was last asked for, to notice a habit. No date is older than a week or so.
    struct Asked: Codable, Sendable, Hashable {
        /// 1 is Sunday, as `Calendar` counts.
        var weekday: Int
        var hour: Int
        var weeks: Int
        var day: String
    }

    public enum Standing: Sendable, Equatable { case off, on, changed }

    public private(set) var yeses: [String: Yes] = [:]
    /// Which of the family each of the home's profiles is.
    public private(set) var people: [String: UUID] = [:]
    /// By the sort of thing.
    private var modes: [String: LearningMode] = [:]
    public private(set) var facts: [HomeFact] = []
    /// Offers answered with a no, as scrambled marks, so none is made twice.
    private var passed: [String] = []
    private(set) var asked: [String: Asked] = [:]
    /// By the skill's id.
    public private(set) var routines: [UUID: HomeRoutine] = [:]
    /// People in the photos not to be asked about or brought up, by the home's ids for them, and never a name or why.
    public private(set) var resting: Set<String> = []
    /// Company logos collected from the home (`HomeLogos`).
    public var logos = HomeLogosState()

    public init() {}

    enum CodingKeys: String, CodingKey { case yeses, people, learning, facts, passed, asked, routines, resting, logos }

    /// Anything missing or unreadable is as if it had never been chosen.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        yeses = (((try? c.decodeIfPresent([String: Lenient<Yes>].self, forKey: .yeses)) ?? nil) ?? [:]).compactMapValues(\.value)
        people = ((try? c.decodeIfPresent([String: UUID].self, forKey: .people)) ?? nil) ?? [:]
        let chosen = ((try? c.decodeIfPresent([String: String].self, forKey: .learning)) ?? nil) ?? [:]
        // A choice this version can't read is Off, never something looser.
        modes = chosen.mapValues { LearningMode(rawValue: $0) == .askMe ? .askMe : .off }
        facts = (((try? c.decodeIfPresent([Lenient<HomeFact>].self, forKey: .facts)) ?? nil) ?? []).compactMap(\.value)
        passed = ((try? c.decodeIfPresent([String].self, forKey: .passed)) ?? nil) ?? []
        asked = ((try? c.decodeIfPresent([String: Asked].self, forKey: .asked)) ?? nil) ?? [:]
        let kept = ((try? c.decodeIfPresent([String: HomeRoutine].self, forKey: .routines)) ?? nil) ?? [:]
        for (id, routine) in kept { if let id = UUID(uuidString: id) { routines[id] = routine } }
        resting = ((try? c.decodeIfPresent(Set<String>.self, forKey: .resting)) ?? nil) ?? []
        logos = ((try? c.decodeIfPresent(HomeLogosState.self, forKey: .logos)) ?? nil) ?? HomeLogosState()
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(yeses, forKey: .yeses)
        try c.encode(people, forKey: .people)
        try c.encode(modes.mapValues(\.rawValue), forKey: .learning)
        try c.encode(facts, forKey: .facts)
        try c.encode(passed, forKey: .passed)
        try c.encode(asked, forKey: .asked)
        try c.encode(Dictionary(uniqueKeysWithValues: routines.map { ($0.key.uuidString, $0.value) }), forKey: .routines)
        try c.encode(resting, forKey: .resting)
        try c.encode(logos, forKey: .logos)
    }

    // MARK: Saying yes

    public func standing(of ability: HomeAbility) -> Standing {
        guard let yes = yeses[ability.id] else { return .off }
        return yes.print == ability.print ? .on : .changed
    }

    public func isOn(_ ability: HomeAbility) -> Bool { standing(of: ability) == .on }

    /// Every one that is on, as it was said yes to. One that no longer matches its own fingerprint isn't.
    public var on: [HomeAbility] {
        yeses.values.filter { $0.ability.print == $0.print && !HomeAbilityRules.isRefused($0.ability) }.map(\.ability).sorted { $0.id < $1.id }
    }

    /// From the card that said what it does. Off forgets the yes and any routine it had.
    public mutating func set(_ on: Bool, _ ability: HomeAbility, at now: Date) {
        guard on, !HomeAbilityRules.isRefused(ability) else {
            yeses[ability.id] = nil
            asked[ability.id] = nil
            return
        }
        yeses[ability.id] = Yes(ability: ability, print: ability.print, at: now)
    }

    /// Off from the list of what is known, where the home may not be in reach to say more than the name.
    public mutating func takeBack(_ id: String) {
        yeses[id] = nil
        asked[id] = nil
    }

    /// Each one that isn't what was said yes to any more goes off. Gives their names, to say so once.
    public mutating func check(against list: [HomeAbility]) -> [String] {
        var gone: [String] = []
        for ability in list where standing(of: ability) == .changed {
            gone.append(yeses[ability.id]?.name ?? ability.name)
            takeBack(ability.id)
        }
        // The same thing said in new ways is still the same thing.
        for ability in list where isOn(ability) { yeses[ability.id]?.ability = ability }
        return gone.sorted()
    }

    /// Whether the person lets this one change go without a tap each time.
    public func goesByItself(_ ability: HomeAbility) -> Bool {
        isOn(ability) && yeses[ability.id]?.goesByItself == true && !HomeAbilityRules.alwaysWaits(ability)
    }

    public mutating func setGoesByItself(_ on: Bool, _ ability: HomeAbility) {
        guard isOn(ability), !on || !HomeAbilityRules.alwaysWaits(ability) else { return }
        yeses[ability.id]?.goesByItself = on
    }

    // MARK: Whose is whose

    /// Nil for nobody in the family.
    public mutating func match(_ homePerson: String, to person: UUID?) { people[homePerson] = person }

    /// The profiles at home this phone may show: its owner's and the children's. Never another adult's.
    public func looker(_ profiles: ProfileBook, now: Date, calendar: Calendar) -> HomeLooker {
        let owner = profiles.ownerProfile
        guard owner?.stage != .child else {
            let theirs = people.filter { $0.value == owner?.id }.map(\.key)
            return HomeLooker(theirs: Set(theirs), childAge: owner?.age(on: now, calendar: calendar) ?? 0)
        }
        let mine = Set(profiles.people.filter { $0.stage == .child || $0.id == owner?.id }.map(\.id))
        return HomeLooker(theirs: Set(people.filter { mine.contains($0.value) }.map(\.key)))
    }

    // MARK: Learning

    /// Ask me for a sort the app knows, and Off for one it doesn't. Nothing is ever learned without asking.
    public func learning(_ sort: HomeSort) -> LearningMode { modes[sort.raw] ?? (sort.isKnown ? .askMe : .off) }

    public mutating func setLearning(_ mode: LearningMode, _ sort: HomeSort) { modes[sort.raw] = mode == .askMe ? .askMe : .off }

    /// The sorts with a switch to show: every one the app knows, and any other the home has or that was chosen.
    public func sorts(with list: [HomeAbility] = []) -> [HomeSort] {
        let others = list.map(\.sort) + modes.keys.map { HomeSort($0) } + facts.map(\.sort)
        return Array(Set(HomeSort.known + others)).filter { !$0.raw.isEmpty }.sorted()
    }

    public mutating func keep(_ fact: HomeFact) {
        guard !fact.text.isEmpty, learning(fact.sort) == .askMe, facts.count < Self.mostFacts, !knows(fact.text) else { return }
        facts.append(fact)
    }

    public mutating func correct(_ id: HomeFact.ID, _ text: String) {
        let words = HomeLinkText.line(text, most: HomeFact.longest)
        guard !words.isEmpty, let index = facts.firstIndex(where: { $0.id == id }), facts[index].text != words else { return }
        facts[index].text = words
        facts[index].edited = true
    }

    public mutating func forget(_ id: HomeFact.ID) {
        // It isn't offered again after being deleted.
        if let fact = facts.first(where: { $0.id == id }) { pass(fact.text) }
        facts.removeAll { $0.id == id }
    }

    public mutating func pass(_ offer: String) {
        let mark = Self.mark(offer)
        guard !passed.contains(mark) else { return }
        passed = Array((passed + [mark]).suffix(Self.mostPassed))
    }

    func hasPassed(_ offer: String) -> Bool { passed.contains(Self.mark(offer)) }

    func knows(_ text: String) -> Bool { facts.contains { MealText.folded($0.text) == MealText.folded(text) } }

    private static func mark(_ offer: String) -> String { HomeLinkSeal.hash("home-offer\n" + MealText.folded(offer)) }

    /// The facts as a brain may be shown them (`ContextGate`). One from a photo never leaves this device.
    public var contextItems: [ContextItem] {
        facts.map { ContextItem(id: $0.id.uuidString, source: .homeAbilities, title: $0.text, onlyMe: $0.isFromPhotos) }
    }

    // MARK: A habit

    /// Notes that a read was asked for, by its day of the week and hour, and gives whether a routine is worth offering.
    public mutating func noteAsked(_ ability: HomeAbility, at now: Date, calendar: Calendar) -> Bool {
        guard !ability.changes, ability.sort != .photos, learning(ability.sort) == .askMe else { return false }
        dropOldHabits(now: now, calendar: calendar)
        let weekday = calendar.component(.weekday, from: now), hour = calendar.component(.hour, from: now), today = MealDay.stamp(now, calendar: calendar)
        guard var seen = asked[ability.id], seen.day != today else {
            if asked[ability.id] == nil { asked[ability.id] = Asked(weekday: weekday, hour: hour, weeks: 1, day: today) }
            return false
        }
        // Asked on another day of the week, or at another time: neither adds to a habit nor breaks one.
        guard seen.weekday == weekday, abs(seen.hour - hour) <= 1 else { return false }
        seen.weeks += 1
        seen.day = today
        asked[ability.id] = seen
        return seen.weeks >= Self.weeksToOffer && !hasPassed(Self.habit(ability.id, weekday)) && !routines.values.contains { $0.ability == ability.id }
    }

    /// A week was missed, so what is left says nothing.
    public mutating func dropOldHabits(now: Date, calendar: Calendar) {
        asked = asked.filter { _, seen in
            guard let day = MealDay.date(seen.day, calendar: calendar) else { return false }
            return (0...8).contains(calendar.dateComponents([.day], from: day, to: calendar.startOfDay(for: now)).day ?? 99)
        }
    }

    private static func habit(_ id: String, _ weekday: Int) -> String { "habit \(id) \(weekday)" }

    /// "Shall I tell you every Friday at 7?"
    public func habitOffer(_ ability: HomeAbility, calendar: Calendar) -> String? {
        guard let seen = asked[ability.id], calendar.weekdaySymbols.indices.contains(seen.weekday - 1) else { return nil }
        var english = calendar
        english.locale = Locale(identifier: "en_GB")
        return "Shall I tell you every \(english.weekdaySymbols[seen.weekday - 1]) at \(Self.clock(seen.hour))?"
    }

    /// 19 as "7", 9 as "9 in the morning", since a bare 7 is taken for the evening.
    static func clock(_ hour: Int) -> String {
        switch hour {
        case 0: "midnight"
        case 1..<12: "\(hour) in the morning"
        case 12: "12"
        default: "\(hour - 12)"
        }
    }

    public mutating func passHabit(_ ability: HomeAbility) {
        if let seen = asked[ability.id] { pass(Self.habit(ability.id, seen.weekday)) }
        asked[ability.id] = nil
    }

    /// The yes to that offer: a skill like any other, and what it asks the home for in place of a brain.
    public mutating func makeRoutine(_ ability: HomeAbility, values: HomeValues, now: Date) -> Skill? {
        guard let seen = asked[ability.id], !ability.changes, isOn(ability) else { return nil }
        let draft = SkillDraft(name: ability.name, instruction: "Ask your home, and say what it answers. No AI is asked.",
                               schedule: SkillSchedule(kind: .weekly, weekday: seen.weekday, hour: seen.hour, minute: 0))
        let skill = Skill(draft: draft, status: .approved, origin: .user, createdAt: now, lastRun: now)
        routines[skill.id] = HomeRoutine(ability: ability.id, values: values)
        asked[ability.id] = nil
        return skill
    }

    /// Routines whose skill has been deleted go too.
    mutating func keepRoutines(of skills: [Skill]) {
        let there = Set(skills.map(\.id))
        routines = routines.filter { there.contains($0.key) }
    }

    // MARK: Photos

    public mutating func rest(_ people: [String]) { resting.formUnion(people) }

    public mutating func endRest(_ people: [String]) { resting.subtract(people) }

    public mutating func endAllRest() { resting = [] }
}

// MARK: Working a fact out

/// Facts from an answer, by plain code: only that somebody likes a kind of thing, only when the home says whose it was, the
/// family has said who that is, and three different things on the screen say the same.
public enum HomeTastes {
    static let fewest = 3

    /// Never a fact, whatever the home calls it: health, faith, politics, money, anything for adults only, and presents.
    static let never = "\\b(?:health\\w*|ill(?:ness)?|sick\\w*|medic\\w*|cancer|diabet\\w*|disab\\w*|autis\\w*|adhd|anxi\\w*|depress\\w*|therap\\w*|counsel\\w*|addict\\w*|alcohol\\w*|drugs?|drink\\w*|diet\\w*|weight|slimming|pregnan\\w*|fertil\\w*|sex\\w*|erotic\\w*|adults?|nud\\w*|porn\\w*|dating|gay|lesbian|lgbt\\w*|transgender|religio\\w*|faith\\w*|christian\\w*|catholic\\w*|muslim\\w*|islam\\w*|jew(?:s|ish)?|hindu\\w*|sikh\\w*|buddh\\w*|church\\w*|bible|quran|prayer\\w*|worship|politic\\w*|elections?|labour|conservative|tory|brexit|union|protest\\w*|money|debt\\w*|gambl\\w*|betting|casino|court|divorc\\w*|death|dying|grie\\w*|funeral\\w*|suicid\\w*|self harm|abuse\\w*|presents?|gifts?|surprises?|santa|father christmas|birthday|xmas)\\b"

    public static func isPrivate(_ text: String) -> Bool {
        let plain = HomeAbilityRules.plain(text)
        return plain.isEmpty || HomeAbilityRules.isDisguised(text) || plain.range(of: never, options: .regularExpression) != nil
    }

    /// A kind of thing in plain words that can be put after "likes".
    static func isPlainKind(_ kind: String) -> Bool {
        let words = kind.split(separator: " ")
        return (1...3).contains(words.count) && kind.count <= 24 && kind.allSatisfy { $0.isLetter || $0 == " " || $0 == "-" } && !isPrivate(kind)
            && !HomeAbilityRules.isSecureOrder(kind)
    }

    /// The one fact worth offering from this answer, or nil. The answer is what this phone may show (`HomeAnswer.seen`).
    public static func offer(from answer: HomeAnswer, sort: HomeSort, book: HomeAbilityBook, profiles: ProfileBook, now: Date) -> HomeFact? {
        guard sort != .photos, book.learning(sort) == .askMe else { return nil }
        var seen: [UUID: [String: Set<String>]] = [:]
        for item in answer.shapes.flatMap(\.items) where (item.age ?? 0) < 18 {
            guard let whose = item.whose, let person = book.people[whose] else { continue }
            for kind in item.kinds where isPlainKind(kind) { seen[person, default: [:]][kind, default: []].insert(item.id) }
        }
        for person in profiles.people where person.stage == .child || person.id == profiles.owner {
            let kinds = (seen[person.id] ?? [:]).filter { $0.value.count >= fewest }
            let ranked = kinds.sorted { a, b in a.value.count == b.value.count ? a.key < b.key : a.value.count > b.value.count }
            for (kind, _) in ranked {
                let text = "\(person.name) likes \(kind)"
                let known = person.likes.contains { MealText.folded($0.text) == MealText.folded(kind) }
                if !known, !book.knows(text), !book.hasPassed(text) { return HomeFact(text: text, sort: sort, person: person.id, at: now) }
            }
        }
        return nil
    }
}

// MARK: The vault

extension Vault {
    /// Whether this phone may ask what the home can do: a home is linked, somebody switched it on, and it is known whose
    /// phone this is.
    public var homeAbilitiesOn: Bool { homeAbilitiesOn(shown: HomeLink.isShown) }

    func homeAbilitiesOn(shown: Bool) -> Bool {
        shown && homeLink?.isRefused == false && profiles.ownerProfile != nil && policy.allows(.read, on: .homeAbilities)
    }

    public var homeAbilityPhone: HomeAbilityGate.Phone { isAnAdultsPhone ? .adult : .child }

    /// The linked home's own address, or its two, and nothing else, and only while this is on.
    public var homeAbilitiesGuard: NetworkGuard { homeAbilitiesGuard(shown: HomeLink.isShown) }

    func homeAbilitiesGuard(shown: Bool) -> NetworkGuard {
        guard homeAbilitiesOn(shown: shown), let homeLink else { return NetworkGuard(allowing: []) }
        return HomeLink.networkGuard(for: homeLink.address, away: homeLink.away)
    }

    /// The home's abilities as this phone knows them. Changing them with no home linked does nothing.
    public var homeAbilities: HomeAbilityBook {
        get { homeLink?.abilities ?? HomeAbilityBook() }
        set { homeLink?.abilities = newValue }
    }

    /// Off, only looking, or changes too. What was learned stays until it is deleted or the home is unlinked.
    public mutating func setHomeAbilities(_ access: AccessLevel) {
        var grant = policy.grant(for: .homeAbilities)
        grant.access = access
        policy.set(grant, for: .homeAbilities)
    }

    /// The skills that ask the home and no brain. They belong to this phone's link, so they go with it.
    mutating func forgetHomeRoutines() {
        let theirs = Set(homeAbilities.routines.keys)
        skills.removeAll { theirs.contains($0.id) }
    }

    /// After a skill is deleted: what it asked the home for goes with it.
    public mutating func tidyHomeRoutines() {
        let left = skills
        homeAbilities.keepRoutines(of: left)
    }

    /// The skills that may go to a copy or another device: not one that asks this phone's own home, which would have a
    /// brain asked in its place there.
    public var skillsThatTravel: [Skill] {
        let theirs = homeAbilities.routines
        return skills.filter { theirs[$0.id] == nil }
    }

    /// After the skills were replaced by those of a copy or another device.
    mutating func putBackHomeRoutines(from before: [Skill]) {
        let theirs = homeAbilities.routines
        for skill in before where theirs[skill.id] != nil && !skills.contains(where: { $0.id == skill.id }) { skills.append(skill) }
    }

    /// Facts from the home for a brain, as far as the grant allows (`ContextGate`).
    public var homeFactItems: [ContextItem] { policy.allows(.read, on: .homeAbilities) ? homeAbilities.contextItems : [] }
}
