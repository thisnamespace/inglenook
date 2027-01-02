import Foundation

// One person who is in People twice, made one (2 Jan 2027). Inglenook starts everyone off as "Me" and makes a person of each
// name on a calendar, so the same adult could be there as both. It suggests who may be the same, and only a yes joins them:
// a wrong join would mix two people's things. What it can see is two people is refused, and a join can be undone for a while.

/// Two entries in People that may be one person, to ask about once.
public enum SamePersonQuestion: Sendable, Hashable, Identifiable {
    /// You are still called "Me". Which of these is you, if any?
    case you(me: FamilyProfile.ID, choices: [FamilyProfile.ID])
    /// "Are Sam and Sam Reed the same person?"
    case same(FamilyProfile.ID, FamilyProfile.ID)

    public var id: String {
        switch self {
        case .you(let me, _): me.uuidString
        case .same(let one, let other): one.uuidString + other.uuidString
        }
    }
}

/// What a device shows about whose it is. Read live from iOS as the question is asked, and kept nowhere.
public struct SamePersonClues: Sendable, Equatable {
    /// Calendar or list identifier to its title.
    public var titles: [String: String]
    /// Where iOS puts a new event or reminder.
    public var usualCalendars: Set<String>

    public init(titles: [String: String] = [:], usualCalendars: Set<String> = []) {
        self.titles = titles
        self.usualCalendars = usualCalendars
    }

    public static let none = SamePersonClues()
}

/// Short names people often go by, to suggest two entries are one person. Only ever a suggestion.
enum ShortNames {
    private static let groups: [Set<String>] = [
        ["alexander", "alexandra", "alex", "sandy", "lex"], ["andrew", "andy", "drew"], ["anthony", "antony", "tony"], ["benjamin", "ben", "benji"],
        ["catherine", "katherine", "kathryn", "cath", "cathy", "kate", "katie", "kathy", "kat"], ["charles", "charlie", "chas"], ["charlotte", "charlie", "lottie"],
        ["christopher", "chris", "kit"], ["christine", "christina", "chris", "tina"], ["daniel", "dan", "danny"], ["david", "dave", "davey"],
        ["deborah", "debra", "deb", "debbie"], ["edward", "ed", "eddie", "ted", "teddy"], ["eleanor", "ellie", "nell", "nora"],
        ["elizabeth", "elisabeth", "liz", "lizzie", "beth", "betty", "eliza", "libby"], ["emily", "em", "emmy"], ["francesca", "fran", "frankie"],
        ["frederick", "fred", "freddie"], ["gregory", "greg"], ["isabel", "isabelle", "isabella", "izzy", "bella", "belle"], ["james", "jim", "jimmy", "jamie"],
        ["jennifer", "jen", "jenny"], ["jessica", "jess", "jessie"], ["jonathan", "jon", "jonny"], ["john", "johnny", "jack"], ["joseph", "joe", "joey"],
        ["joshua", "josh"], ["joanna", "joanne", "jo"], ["kimberley", "kim"], ["laurence", "lawrence", "larry", "laurie"], ["margaret", "maggie", "meg", "peggy"],
        ["matthew", "matt", "matty"], ["michael", "mike", "mick", "mikey"], ["nathaniel", "nathan", "nat", "nate"], ["natalie", "nat"],
        ["nicholas", "nicolas", "nick", "nicky"], ["nicola", "nicole", "nicky", "nic"], ["oliver", "ollie", "olly"], ["olivia", "liv", "livvy"], ["patricia", "pat", "trish", "tricia"],
        ["patrick", "pat", "paddy"], ["peter", "pete"], ["philip", "phillip", "phil", "pip"], ["philippa", "pippa", "pip"], ["rebecca", "becca", "becky", "bex"],
        ["richard", "rich", "rick", "dick"], ["robert", "rob", "robbie", "bob", "bobby"], ["samuel", "sam", "sammy"], ["samantha", "sam", "sammy"],
        ["stephen", "steven", "steve", "stevie"], ["susan", "sue", "susie"], ["theodore", "theo", "ted", "teddy"], ["thomas", "tom", "tommy"],
        ["timothy", "tim"], ["victoria", "vicky", "tori"], ["william", "will", "bill", "billy", "liam"], ["zachary", "zach", "zac"]
    ]

    /// "Mike" and "Michael", or "Mike Reed" and "Michael Reed". Never two with different surnames.
    static func areOne(_ one: String, _ other: String) -> Bool {
        let a = ProfileText.folded(one).split(separator: " ").map(String.init), b = ProfileText.folded(other).split(separator: " ").map(String.init)
        guard let first = a.first, let second = b.first, first != second, groups.contains(where: { $0.contains(first) && $0.contains(second) }) else { return false }
        return a.count == 1 || b.count == 1 || a.dropFirst() == b.dropFirst()
    }
}

extension PersonTagMatcher {
    /// The one person here a calendar's title points to, by their name, another they go by, or an email address with their
    /// name in it, as a Google calendar is often called. Nil when none or more than one could be meant.
    static func person(forTitle title: String, among people: [FamilyProfile]) -> FamilyProfile? {
        func only(_ found: [FamilyProfile]) -> FamilyProfile? { found.count == 1 ? found[0] : nil }
        if let name = name(forTitle: title, among: people.map(\.name)) { return only(people.filter { $0.name == name }) }
        let called = people.filter { name(forTitle: title, among: $0.alsoCalled) != nil || ProfileBook.could(ProfileText.oneLine(title), mean: $0) }
        return only(called.isEmpty ? people.filter { names(title, $0) } : called)
    }

    /// Whether an email address has this person's name in the part before the @: "sam.reed@example.com" for Sam.
    static func names(_ address: String, _ person: FamilyProfile) -> Bool {
        let parts = address.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "@")
        guard parts.count == 2, parts[1].contains("."), !address.contains(" ") else { return false }
        let words = ProfileText.folded(String(parts[0])).split { !$0.isLetter }.map(String.init)
        return ([person.name] + person.alsoCalled).contains { name in
            let wanted = ProfileText.folded(name).split(separator: " ").map(String.init)
            // Short words are in too many addresses to go by.
            guard let first = wanted.first, first.count >= 3 else { return false }
            return words.contains(first) || (wanted.count > 1 && words.contains(wanted.joined()))
        }
    }
}

/// Two people the family has said aren't one, so it isn't asked again.
struct KeptApart: Codable, Sendable, Hashable {
    let one: FamilyProfile.ID
    let other: FamilyProfile.ID

    func isOf(_ a: FamilyProfile.ID, _ b: FamilyProfile.ID) -> Bool { (one == a && other == b) || (one == b && other == a) }
}

/// Why two people can't be made one, or a join can't be undone.
public enum SamePersonProblem: Error, Equatable, Sendable, LocalizedError {
    case gone, stages, birthdays, family, notes, devices, unread, changedSince

    public var errorDescription: String? {
        switch self {
        case .gone: "One of them isn't in People any more."
        case .stages: "One is an adult and the other is a child. If they are one person, change that on one of their pages first."
        case .birthdays: "They have different birthdays. If they are one person, put that right on one of their pages first."
        case .family: "They are two different people in your linked family."
        case .notes: "Their notes are too long to go together. Shorten one of them first."
        case .devices: "Switch off Your devices first, so your other devices don't lose track of who is who."
        case .unread: "This version of Inglenook couldn't read everything here, so nobody can be joined yet. Nothing has changed."
        case .changedSince: "Something about them has changed since, so this can't be undone here."
        }
    }
}

/// What Undo needs after two people were made one: the parts that changed, before and after. In memory only.
public struct JoinedPeople: Sendable {
    /// Who they are now.
    public let person: FamilyProfile.ID
    public let name: String
    let before: [String: JSONValue]
    let after: [String: JSONValue]
}

extension ProfileBook {
    /// Still called "Me", or "Me 2", whatever has been filled in.
    static func hasPlaceholderName(_ profile: FamilyProfile) -> Bool {
        var bare = FamilyProfile(name: profile.name)
        bare.memberID = nil
        return isUntouchedPlaceholder(bare)
    }

    func areKeptApart(_ one: FamilyProfile.ID, _ other: FamilyProfile.ID) -> Bool { keptApart.contains { $0.isOf(one, other) } }

    /// Who the family said aren't one person, by name, for What Inglenook knows.
    public var keptApartNames: [String] {
        keptApart.compactMap { pair in
            guard let one = profile(pair.one), let other = profile(pair.other) else { return nil }
            return "\(one.name) and \(other.name)"
        }
    }

    /// Of two who are one person, the page that stays: yours, or the one linked to your family, or the first in the list.
    private func inOrder(_ one: FamilyProfile, _ other: FamilyProfile) -> (kept: FamilyProfile, gone: FamilyProfile) {
        if other.id == owner { return (other, one) }
        if one.id == owner { return (one, other) }
        if one.memberID == nil, other.memberID != nil { return (other, one) }
        return (one, other)
    }

    func joining(_ one: FamilyProfile.ID, _ other: FamilyProfile.ID) -> (kept: FamilyProfile, gone: FamilyProfile)? {
        guard one != other, let first = people.first(where: { $0.id == one || $0.id == other }),
              let second = people.last(where: { $0.id == one || $0.id == other }), first.id != second.id else { return nil }
        return inOrder(first, second)
    }
}

extension FamilyProfile {
    /// The name two pages have once they are one: never "Me" when the other has a real one.
    static func nameOfBoth(_ kept: FamilyProfile, _ gone: FamilyProfile) -> String {
        ProfileBook.hasPlaceholderName(kept) ? gone.name : kept.name
    }

    /// This page with the other's things added. Nothing is dropped: both lists of allergies, likes and the rest stay.
    func taking(_ gone: FamilyProfile) -> FamilyProfile {
        var both = self
        both.name = Self.nameOfBoth(self, gone)
        if ProfileBook.isUntouchedPlaceholder(self) || (stageIsGuessed == true && !ProfileBook.isUntouchedPlaceholder(gone)) {
            both.stage = gone.stage
            both.stageIsGuessed = gone.stageIsGuessed
        }
        both.birthMonth = birthMonth ?? gone.birthMonth
        both.birthYear = birthYear ?? gone.birthYear
        for field in Field.allCases {
            let mine = tags(field)
            both.setTags(mine + gone.tags(field).filter { tag in !mine.contains { ProfileText.folded($0.text) == ProfileText.folded(tag.text) } }, for: field)
        }
        both.noKnownAllergies = both.allergies.isEmpty && (noKnownAllergies || gone.noKnownAllergies)
        both.notes = [notes, gone.notes == notes ? "" : gone.notes].filter { !$0.isEmpty }.joined(separator: "\n")
        for name in [self, gone].filter({ !ProfileBook.hasPlaceholderName($0) }).map(\.name) + gone.alsoCalled
        where ProfileText.folded(name) != ProfileText.folded(both.name) && !both.alsoCalled.contains(where: { ProfileText.folded($0) == ProfileText.folded(name) }) {
            both.alsoCalled.append(name)
        }
        both.nap = nap ?? gone.nap
        both.bedtime = bedtime ?? gone.bedtime
        both.memberID = memberID ?? gone.memberID
        both.createdAt = min(createdAt, gone.createdAt)
        return both
    }
}

extension Vault {
    // MARK: Asking

    /// Who may be in People twice, each asked about once. Only a suggestion: nobody is joined until someone says yes.
    public var samePersonQuestions: [SamePersonQuestion] {
        guard readsAll(of: "profiles"), ownDevices == nil else { return [] }
        let people = profiles.people
        var questions: [SamePersonQuestion] = []
        func mayAsk(_ one: FamilyProfile, _ other: FamilyProfile) -> Bool {
            !profiles.areKeptApart(one.id, other.id) && whyNotSame(one.id, other.id) == nil
        }
        if let me = profiles.ownerProfile, ProfileBook.hasPlaceholderName(me) {
            let others = people.filter { $0.id != me.id && !ProfileBook.hasPlaceholderName($0) && mayAsk(me, $0) }
            // A child only where there is nobody else it could be, as on a child's own device.
            let adults = others.filter { $0.stageSaid != .child }
            let choices = (people.contains { $0.id != me.id && $0.stageSaid != .child } ? adults : others).map(\.id)
            if !choices.isEmpty { questions.append(.you(me: me.id, choices: choices)) }
        }
        for (index, one) in people.enumerated() {
            for other in people.dropFirst(index + 1) where mayAsk(one, other) {
                let isOwnerAndMe = [(one, other), (other, one)].contains { you, me in
                    you.id == profiles.owner && !ProfileBook.hasPlaceholderName(you) && ProfileBook.hasPlaceholderName(me)
                }
                let isAlike = (ProfileBook.could(one.name, mean: other) || ProfileBook.could(other.name, mean: one) || ShortNames.areOne(one.name, other.name))
                    && !profiles.isAnswered(one.name) && !profiles.isAnswered(other.name)
                if isOwnerAndMe || isAlike { questions.append(.same(one.id, other.id)) }
            }
        }
        return questions
    }

    /// Why Inglenook thinks these two may be one person, in a few words, or nil when there is nothing to show for it.
    /// - Parameter clues: what this device says about whose it is.
    public func whySame(_ one: FamilyProfile.ID, _ other: FamilyProfile.ID, clues: SamePersonClues = .none) -> String? {
        guard let (kept, gone) = profiles.joining(one, other) else { return nil }
        if kept.id == profiles.owner, ProfileBook.hasPlaceholderName(kept) != ProfileBook.hasPlaceholderName(gone) {
            let person = ProfileBook.hasPlaceholderName(kept) ? gone : kept
            if clues.usualCalendars.contains(where: { calendar in
                personTags[calendar].map { ProfileText.isSame($0, person.name) }
                    ?? clues.titles[calendar].map { PersonTagMatcher.person(forTitle: $0, among: profiles.people)?.id == person.id } ?? false
            }) { return "New events on this device go in \(Possessive.of(person.name)) calendar." }
            if !mail.address.isEmpty, PersonTagMatcher.names(mail.address, person) { return "The email address you signed in with has the same name in it." }
            return nil
        }
        if ShortNames.areOne(kept.name, gone.name) { return "One can be short for the other." }
        let names = [kept, gone].map { $0.name.split(separator: " ").count }
        if names.contains(1), names.contains(where: { $0 > 1 }) { return "They have the same first name." }
        return nil
    }

    /// Of several who may be you, the one this device points to. Nil when it points to nobody, or to more than one.
    public func likelyYou(among choices: [FamilyProfile.ID], clues: SamePersonClues) -> FamilyProfile.ID? {
        guard let me = profiles.owner else { return nil }
        if choices.count == 1 { return choices[0] }
        let pointed = choices.filter { whySame(me, $0, clues: clues) != nil }
        return pointed.count == 1 ? pointed[0] : nil
    }

    /// Everyone to list in People. The empty "Me" waits out of the list while Inglenook asks which of them it is.
    public var peopleToList: [FamilyProfile] {
        let asking = samePersonQuestions.contains { if case .you = $0 { true } else { false } }
        return profiles.people.filter { !(asking && $0.id == profiles.owner && ProfileBook.isUntouchedPlaceholder($0)) }
    }

    /// The family's no: these are two people.
    public mutating func keepApart(_ one: FamilyProfile.ID, _ other: FamilyProfile.ID) {
        guard one != other, profiles.profile(one) != nil, profiles.profile(other) != nil, !profiles.areKeptApart(one, other) else { return }
        // Pairs with someone who has gone are dropped here.
        let here = Set(profiles.people.map(\.id))
        profiles.keptApart.removeAll { !here.contains($0.one) || !here.contains($0.other) }
        profiles.keptApart.append(KeptApart(one: one, other: other))
    }

    /// Why these two can't be one person, or nil when they could be.
    public func whyNotSame(_ one: FamilyProfile.ID, _ other: FamilyProfile.ID) -> SamePersonProblem? {
        guard let (kept, gone) = profiles.joining(one, other) else { return .gone }
        guard unreadSections.isEmpty else { return .unread }
        if ownDevices != nil { return .devices }
        if let a = kept.memberID, let b = gone.memberID, a != b { return .family }
        if ![kept, gone].contains(where: ProfileBook.isUntouchedPlaceholder), let a = kept.stageSaid, let b = gone.stageSaid, a != b { return .stages }
        func differ<Value: Equatable>(_ a: Value?, _ b: Value?) -> Bool { a != nil && b != nil && a != b }
        let days = [kept.id, gone.id].map { id in self.gifts.people.first { $0.profileID == id }?.birthday }
        if differ(kept.birthYear, gone.birthYear) || differ(kept.birthMonth, gone.birthMonth) || differ(days[0], days[1]) { return .birthdays }
        if kept.taking(gone).notes.count > FamilyProfile.maxNotesLength { return .notes }
        return nil
    }

    /// The question before two people are made one, and what it does.
    public func joinWords(_ one: FamilyProfile.ID, _ other: FamilyProfile.ID) -> (title: String, message: String)? {
        guard let (kept, gone) = profiles.joining(one, other) else { return nil }
        let name = FamilyProfile.nameOfBoth(kept, gone)
        let isMe = ProfileBook.hasPlaceholderName(kept) != ProfileBook.hasPlaceholderName(gone)
        let title = isMe && kept.id == profiles.owner ? "Is \(name) you?" : "Are \(kept.name) and \(gone.name) the same person?"
        var message = "There will be one \(name), with the calendars and everything else from both. Where the two say different things, such as a clothes size, "
            + (ProfileBook.hasPlaceholderName(kept) ? "what is under \(kept.name) stays." : "what is on \(Possessive.of(kept.name)) page stays.")
        if kept.id == profiles.owner, keepsAside(for: gone.id) { message += " What \(gone.name) marked Only me will show here." }
        return (title, message + " You can undo this for a short while.")
    }

    /// What making two people one takes. With you as one of them it says who you are, so the phone's owner agrees first.
    public func ownerChange(joining one: FamilyProfile.ID, _ other: FamilyProfile.ID) -> OwnerChange {
        guard let owner = profiles.owner, one == owner || other == owner, let (_, gone) = profiles.joining(one, other) else { return .nothing }
        // Marked as the other one instead, it would ask the same.
        return ownerChange(to: gone.id)
    }

    // MARK: Joining

    /// Makes two entries in People one person, on the family's yes, with what was either's everywhere in the vault theirs.
    /// Nothing changes when it is refused.
    /// - Returns: what Undo needs.
    @discardableResult
    public mutating func join(_ one: FamilyProfile.ID, _ other: FamilyProfile.ID) throws -> JoinedPeople {
        if let problem = whyNotSame(one, other) { throw problem }
        guard let (kept, gone) = profiles.joining(one, other) else { throw SamePersonProblem.gone }
        let both = kept.taking(gone)

        var next = self
        next.profiles.people.removeAll { $0.id == gone.id }
        guard let index = next.profiles.people.firstIndex(where: { $0.id == kept.id }) else { throw SamePersonProblem.gone }
        next.profiles.people[index] = both
        next.profiles.keptApart.removeAll { $0.isOf(kept.id, gone.id) }
        // Calendars, check-ins, stars and whatever else is kept by name.
        for old in [kept.name, gone.name] { next.carryName(from: old, to: both.name) }
        next.profiles.answeredNames.removeAll { name in
            (ProfileText.isSame(name, kept.name) || ProfileText.isSame(name, gone.name)) && !ProfileText.isSame(name, both.name)
        }

        // Everything kept by who they are. Someone gifts are for is one person too.
        var ids = [gone.id.uuidString: kept.id.uuidString]
        if let old = gifts.people.first(where: { $0.profileID == gone.id })?.id, let new = gifts.people.first(where: { $0.profileID == kept.id })?.id { ids[old.uuidString] = new.uuidString }
        let joined = try SamePersonMerge(ids: ids).joined(JSONValue.of(next))
        next = try joined.asVault()
        // Refused rather than lose a part that didn't fit.
        guard VaultLoss.lost(from: joined, read: try JSONValue.of(next)).isEmpty else { throw SamePersonProblem.unread }

        for index in next.gifts.people.indices where next.gifts.people[index].profileID == kept.id
            && [kept.name, gone.name].contains(where: { ProfileText.isSame($0, next.gifts.people[index].name) }) {
            next.gifts.people[index].name = both.name
        }
        if kept.id == profiles.owner {
            // Another adult's goal, typed in for them, isn't for the person whose device it is.
            next.healthPlan.forget(person: kept.id)
            next.bringBackJustMe(of: kept.id)
        }

        let (was, now) = (try JSONValue.of(self).fields ?? [:], try JSONValue.of(next).fields ?? [:])
        let changed = Set(was.keys).union(now.keys).filter { (was[$0] ?? .null).inAnyOrder != (now[$0] ?? .null).inAnyOrder }
        self = next
        func only(_ fields: [String: JSONValue]) -> [String: JSONValue] {
            Dictionary(uniqueKeysWithValues: changed.map { ($0, fields[$0] ?? .null) })
        }
        return JoinedPeople(person: kept.id, name: both.name, before: only(was), after: only(now))
    }

    /// Undo: they are two people again, each with what was theirs. What has changed elsewhere since stays. Refused when
    /// something the join touched has changed since.
    public mutating func undo(_ joined: JoinedPeople) throws {
        var fields = try JSONValue.of(self).fields ?? [:]
        for (section, after) in joined.after {
            guard (fields[section] ?? .null).inAnyOrder == after.inAnyOrder else { throw SamePersonProblem.changedSince }
            fields[section] = joined.before[section]
        }
        self = try JSONValue.object(fields).asVault()
    }
}

/// Puts one identifier in another's place all through the vault's JSON. Where both had something of their own, such as a
/// size or where they have lunch, the two become one.
struct SamePersonMerge {
    /// Old to new.
    let ids: [String: String]

    func joined(_ value: JSONValue) -> JSONValue {
        switch value {
        case .string(let text):
            return .string(renamed(text))
        case .object(let fields):
            var result: [String: JSONValue] = [:]
            // The one that stays goes first, so what it says is what is kept.
            for (key, item) in fields where renamed(key) == key { result[key] = joined(item) }
            for (key, item) in fields where renamed(key) != key {
                let item = joined(item)
                result[renamed(key)] = result[renamed(key)].map { Self.both($0, item) } ?? item
            }
            return .object(result)
        case .array(let items):
            return .array(isKeyed(items) ? keyed(items) : list(items))
        default:
            return value
        }
    }

    private func renamed(_ text: String) -> String {
        guard text.utf8.count >= 36 else { return text }
        return ids.reduce(text) { $0.contains($1.key) ? $0.replacingOccurrences(of: $1.key, with: $1.value) : $0 }
    }

    private func isOld(_ value: JSONValue?) -> Bool { if case .string(let text)? = value { ids[text] != nil } else { false } }

    private static func isID(_ value: JSONValue) -> Bool { if case .string(let text) = value { UUID(uuidString: text) != nil } else { false } }

    /// A dictionary by identifier is written as a list: an identifier, what it has, the next identifier. A list of
    /// people is identifiers alone.
    private func isKeyed(_ items: [JSONValue]) -> Bool {
        guard items.count.isMultiple(of: 2), !items.isEmpty else { return false }
        let places = items.indices
        return places.filter { $0.isMultiple(of: 2) }.allSatisfy { Self.isID(items[$0]) } && places.contains { !$0.isMultiple(of: 2) && !Self.isID(items[$0]) }
    }

    private func keyed(_ items: [JSONValue]) -> [JSONValue] {
        let pairs = stride(from: 0, to: items.count, by: 2).map { (key: items[$0], value: items[$0 + 1]) }
        var result: [(key: JSONValue, value: JSONValue)] = pairs.filter { !isOld($0.key) }.map { ($0.key, joined($0.value)) }
        for pair in pairs where isOld(pair.key) {
            let key = joined(pair.key), value = joined(pair.value)
            if let index = result.firstIndex(where: { $0.key == key }) { result[index].value = Self.both(result[index].value, value) } else { result.append((key, value)) }
        }
        return result.flatMap { [$0.key, $0.value] }
    }

    private func list(_ items: [JSONValue]) -> [JSONValue] {
        var result: [JSONValue] = []
        // Where each person's own entry went, by the identifier it has now.
        var places: [JSONValue: (index: Int, wasOld: Bool)] = [:]
        for item in items {
            let now = joined(item)
            if case .string(let text) = item {
                // Someone named twice in one list is there once.
                if ids.values.contains(where: { now == .string($0) }) || renamed(text) != text, result.contains(now) { continue }
                result.append(now)
            } else if let id = now.fields?["id"], case .string(let text) = id, ids.values.contains(text) {
                let wasOld = isOld(item.fields?["id"])
                if let place = places[id] {
                    result[place.index] = place.wasOld ? Self.both(now, result[place.index]) : Self.both(result[place.index], now)
                } else {
                    places[id] = (result.count, wasOld)
                    result.append(now)
                }
            } else {
                result.append(now)
            }
        }
        return result
    }

    /// Two people's answers as one person's: the first's, with what only the second had added.
    private static func both(_ first: JSONValue, _ second: JSONValue) -> JSONValue {
        switch (first, second) {
        case (.null, _): return second
        case (.object(let mine), .object(let theirs)): return .object(mine.merging(theirs) { both($0, $1) })
        case (.array(let mine), .array(let theirs)):
            return .array(mine + theirs.filter { item in
                guard let fields = item.fields else { return !mine.contains(item) }
                // A size is known by what it is of, and the rest by an identifier.
                let name = fields["id"] == nil ? "what" : "id"
                return !mine.contains { $0 == item || (fields[name] != nil && $0.fields?[name] == fields[name]) }
            })
        default: return first
        }
    }
}

extension JSONValue {
    static func of(_ vault: Vault) throws -> JSONValue { try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(vault)) }

    func asVault() throws -> Vault { try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(self)) }

    /// To compare two readings: a set or a dictionary is written in a different order each time.
    var inAnyOrder: JSONInAnyOrder { JSONInAnyOrder(self) }
}

/// The same contents whatever order its lists are in.
indirect enum JSONInAnyOrder: Hashable {
    case plain(JSONValue), list([JSONInAnyOrder: Int]), object([String: JSONInAnyOrder])

    init(_ value: JSONValue) {
        switch value {
        case .array(let items): self = .list(Dictionary(items.map { (JSONInAnyOrder($0), 1) }, uniquingKeysWith: +))
        case .object(let fields): self = .object(fields.mapValues(JSONInAnyOrder.init))
        default: self = .plain(value)
        }
    }
}
