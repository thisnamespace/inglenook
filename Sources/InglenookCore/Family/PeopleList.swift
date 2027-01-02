import Foundation

// One list of people (Michael, 30 Dec 2026): giving a calendar a name makes the person, and a profile, a calendar's name
// and a family member are one page. A calendar still keeps a name beside its identifier, as it always has, and here that
// name always belongs to someone in People. Two different people are never made one: a name is joined to a person only
// where it is the same name and could mean nobody else. Anything less sure is asked about, once, on one list.

/// Who a name on a calendar means.
public enum CalendarNameMatch: Sendable, Equatable {
    /// The one person with this name.
    case person(FamilyProfile.ID)
    /// Nobody here it could mean, so it is someone new.
    case new
    /// It could mean one of these, or isn't one person's name, so the family says.
    case ask([FamilyProfile.ID])
}

/// "Who is Izzy?", for a name on a calendar that could mean someone here already.
public struct CalendarNameQuestion: Sendable, Equatable, Identifiable {
    public let name: String
    /// Those it could mean, in People's order.
    public let people: [FamilyProfile.ID]
    public var id: String { name }
}

public enum CalendarNameAnswer: Sendable, Equatable {
    case person(FamilyProfile.ID)
    case someoneNew(FamilyProfile.Stage)
    /// "Family" or "Work": the calendar keeps its name and nobody is made of it.
    case notOnePerson
}

extension ProfileText {
    /// The same name, whatever its capitals. An accent makes it another: Zoë and Zoe may be two people.
    static func isSame(_ one: String, _ other: String) -> Bool {
        let one = oneLine(one), other = oneLine(other)
        return !one.isEmpty && one.caseInsensitiveCompare(other) == .orderedSame
    }
}

enum CalendarNames {
    /// Words a calendar is called that aren't a person. Only whole names, in lower case.
    static let everyoneWords: Set<String> = [
        "family", "the family", "our family", "everyone", "everybody", "all", "all of us", "us", "both", "both of us", "kids", "the kids",
        "children", "the children", "boys", "the boys", "girls", "the girls", "parents", "the parents", "grown-ups", "adults", "nobody", "no one",
        "none", "shared", "home", "house", "the house", "household", "work", "school", "nursery"
    ]

    /// More of them, for a calendar's own title, which nobody chose as a name.
    static let titleWords: Set<String> = everyoneWords.union([
        "calendar", "calendars", "birthday", "birthdays", "holiday", "holidays", "personal", "private", "reminder", "reminders", "inbox", "today",
        "tasks", "todo", "chores", "jobs", "errands", "shopping", "groceries", "food", "meals", "dinner", "dinners", "bills", "money", "health",
        "medical", "dentist", "doctor", "appointments", "events", "travel", "trips", "days", "clubs", "sport", "sports", "football", "rugby",
        "netball", "hockey", "cricket", "tennis", "swimming", "running", "gym", "yoga", "dance", "ballet", "music", "piano", "choir", "guides",
        "scouts", "brownies", "cubs", "beavers", "church", "garden", "gardening", "car", "cars", "bins", "pets", "office", "college", "university",
        "exams", "homework", "study", "timetable", "term", "class", "rota", "shifts", "visitors", "guests", "other", "misc", "general", "ideas",
        "wishlist", "books", "films", "projects", "project", "plan", "plans", "planner", "outlook", "gmail", "google", "icloud", "facebook",
        "siri", "scheduled", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"
    ])

    /// Several people in one name: "Sam and Ella", "Sam & Ella", "Sam/Ella".
    static func isSeveral(_ name: String) -> Bool {
        let lower = " " + name.lowercased() + " "
        return lower.contains(" and ") || name.contains { "&+/,".contains($0) }
    }
}

extension ProfileBook {
    /// Who a name on a calendar means.
    /// - Parameter visitors: people who visit, who are never made part of the family.
    public func match(calendarName raw: String, visitors: [String] = []) -> CalendarNameMatch {
        let name = ProfileText.oneLine(raw)
        guard !name.isEmpty else { return .ask([]) }
        let same = people.filter { ProfileText.isSame($0.name, name) }
        let others = people.filter { person in !same.contains { $0.id == person.id } && Self.could(name, mean: person) }
        if same.count == 1, others.isEmpty || isAnswered(name) { return .person(same[0].id) }
        guard same.isEmpty, others.isEmpty else { return .ask((same + others).map(\.id)) }
        let folded = ProfileText.folded(name)
        if CalendarNames.everyoneWords.contains(folded) || CalendarNames.isSeveral(name) || name.count > FamilyProfile.maxNameLength
            || visitors.contains(where: { ProfileText.folded($0) == folded || Visitor.shortName(of: $0).map(ProfileText.folded) == folded }) {
            return .ask([])
        }
        return .new
    }

    /// Whether a name that isn't theirs may still be them: an accent apart, a name they also go by, or their first name alone.
    static func could(_ name: String, mean person: FamilyProfile) -> Bool {
        guard !isUntouchedPlaceholder(person) else { return false }
        let wanted = ProfileText.folded(name), theirs = ProfileText.folded(person.name)
        if wanted == theirs || person.alsoCalled.contains(where: { ProfileText.folded($0) == wanted }) { return true }
        let words = wanted.split(separator: " "), theirWords = theirs.split(separator: " ")
        // "Sam" and "Sam Okafor" may be one person. "Sam Okafor" and "Sam Reed" aren't.
        return (words.count == 1) != (theirWords.count == 1) && words.first == theirWords.first
    }

    /// Whether the family has already said what this name on a calendar means.
    public func isAnswered(_ name: String) -> Bool { answeredNames.contains { ProfileText.isSame($0, name) } }

    /// Asks again about every name that could mean more than one person, and about people kept apart.
    public mutating func forgetAnsweredNames() {
        answeredNames = []
        keptApart = []
    }

    mutating func answer(_ name: String) {
        let name = ProfileText.oneLine(name)
        if !name.isEmpty, !isAnswered(name) { answeredNames.append(name) }
    }
}

extension Vault {
    /// Each name on a calendar or list, once, in order.
    var namesOnCalendars: [String] {
        var names: [String] = []
        for name in personTags.values.map(ProfileText.oneLine).sorted() where !name.isEmpty && !names.contains(name) { names.append(name) }
        return names
    }

    /// Everyone in the family, once each: People in its own order, then a name on a calendar nobody there has.
    public var everyone: [String] {
        let family = profiles.people.filter { !ProfileBook.isUntouchedPlaceholder($0) }.map(\.name)
        return family + namesOnCalendars.filter { name in !profiles.people.contains { ProfileText.isSame($0.name, name) } }
    }

    /// The family, but for you, who gift ideas have nobody for yet, to pick by name.
    public var familyWithoutGifts: [FamilyProfile] {
        let linked = Set(gifts.people.compactMap(\.profileID))
        return profiles.people.filter { person in
            person.id != profiles.owner && !ProfileBook.isUntouchedPlaceholder(person) && !linked.contains(person.id)
                && !gifts.people.contains { ProfileText.isSame($0.name, person.name) }
        }
    }

    // MARK: Bringing the two lists together

    /// Makes a person of each name on a calendar that isn't one yet, and joins the ones that are. It runs at each unlock, for a
    /// vault from before there was one list, and does nothing once they agree. What it isn't sure of it leaves alone, for
    /// `calendarNameQuestions`. Returns whether anything changed.
    @discardableResult
    public mutating func joinPeople(now: Date = Date()) -> Bool {
        // Someone this version couldn't read isn't someone missing, and with devices kept in step the other one may be
        // about to say who they are.
        guard readsAll(of: "profiles"), ownDevices == nil else { return false }
        let before = (profiles, personTags)
        for name in namesOnCalendars {
            switch profiles.match(calendarName: name, visitors: visitors.people.map(\.name)) {
            case .person(let id):
                // "sam" on a calendar and "Sam" in People are written the same way from here.
                guard let person = profiles.profile(id) else { continue }
                for other in Set(personTags.values) where other != person.name && ProfileText.isSame(other, person.name) {
                    carryName(from: other, to: person.name)
                }
            case .new:
                guard !profiles.isAnswered(name) else { continue }
                _ = try? profiles.addByName(name, now: now)
            case .ask:
                continue
            }
        }
        return before != (profiles, personTags)
    }

    /// Names on calendars that could mean someone here already, or no one person, to ask about once.
    public var calendarNameQuestions: [CalendarNameQuestion] {
        namesOnCalendars.filter { !profiles.isAnswered($0) }.compactMap { name -> CalendarNameQuestion? in
            switch profiles.match(calendarName: name, visitors: visitors.people.map(\.name)) {
            case .person: nil
            case .new: CalendarNameQuestion(name: name, people: [])
            case .ask(let ids): CalendarNameQuestion(name: name, people: ids)
            }
        }
    }

    /// The family's answer about a name on a calendar.
    public mutating func answer(_ name: String, _ answer: CalendarNameAnswer, now: Date = Date()) throws {
        switch answer {
        case .person(let id):
            guard let person = profiles.profile(id) else { throw ProfileError.noSuchPerson(name) }
            if person.name != name { carryName(from: name, to: person.name) }
            profiles.answer(person.name)
        case .someoneNew(let stage):
            try profiles.addProfile(named: name, stage: stage, now: now)
            profiles.answer(name)
        case .notOnePerson:
            profiles.answer(name)
        }
    }

    // MARK: Whose a calendar is

    /// Whose a calendar or list is, chosen from People. Nil is everyone's.
    public mutating func setPerson(_ id: FamilyProfile.ID?, ofCalendar calendar: String) {
        guard let id else {
            personTags[calendar] = nil
            return
        }
        guard let person = profiles.profile(id) else { return }
        personTags[calendar] = person.name
        // Picked by hand, so it can't mean anyone else.
        profiles.answer(person.name)
    }

    /// Who a calendar or list belongs to.
    public func person(ofCalendar calendar: String) -> FamilyProfile? {
        personTags[calendar].flatMap { name in profiles.people.first { ProfileText.isSame($0.name, name) } }
    }

    /// The calendars and lists with this person's name.
    public func calendars(of id: FamilyProfile.ID) -> Set<String> {
        guard let person = profiles.profile(id) else { return [] }
        return Set(personTags.filter { ProfileText.isSame($0.value, person.name) }.map(\.key))
    }

    // MARK: One name everywhere

    /// Gives someone another name, on their calendars and wherever else they are kept by name.
    public mutating func renamePerson(_ id: FamilyProfile.ID, to name: String) throws {
        let name = ProfileText.oneLine(name)
        guard let index = profiles.people.firstIndex(where: { $0.id == id }) else { throw ProfileError.noSuchPerson(name) }
        let old = profiles.people[index].name
        guard name != old else { return }
        guard !name.isEmpty else { throw ProfileError.emptyName }
        guard name.count <= FamilyProfile.maxNameLength else { throw ProfileError.nameTooLong }
        guard !profiles.people.contains(where: { $0.id != id && ProfileText.folded($0.name) == ProfileText.folded(name) }) else {
            throw ProfileError.nameTaken(name)
        }
        profiles.people[index].name = name
        carryName(from: old, to: name)
        for index in gifts.people.indices where gifts.people[index].profileID == id && ProfileText.isSame(gifts.people[index].name, old) {
            gifts.people[index].name = name
        }
        if profiles.isAnswered(old) { profiles.answer(name) }
    }

    /// Everything kept by a person's name and not by their profile, under the new one.
    mutating func carryName(from old: String, to new: String) {
        guard old != new else { return }
        for (calendar, name) in personTags where ProfileText.isSame(name, old) { personTags[calendar] = new }
        for index in checkIns.indices where checkIns[index].person.map({ ProfileText.isSame($0, old) }) == true { checkIns[index].person = new }
        stars.rename(old, to: new)
        stickers.rename(old, to: new)
        house.rename(old, to: new)
        for index in collections.collections.indices where ProfileText.isSame(collections.collections[index].owner, old) {
            collections.collections[index].owner = new
        }
    }

    /// Someone has been deleted, so their name comes off their calendars, unless another person has it. The calendars
    /// themselves aren't touched. Returns what was taken off, for Undo.
    @discardableResult
    public mutating func takeNameOff(_ name: String) -> [String: String] {
        guard !profiles.people.contains(where: { ProfileText.isSame($0.name, name) }) else { return [:] }
        let theirs = personTags.filter { ProfileText.isSame($0.value, name) }
        for calendar in theirs.keys { personTags[calendar] = nil }
        profiles.answeredNames.removeAll { ProfileText.isSame($0, name) }
        return theirs
    }
}

// MARK: Found in the calendars

/// Someone a calendar's own title names, such as "Ella" or "Ella's school", to add with one tap.
public struct FoundPerson: Sendable, Equatable, Identifiable {
    public let name: String
    /// Theirs already in People, so a tick only gives them the calendars.
    public let person: FamilyProfile.ID?
    /// The calendars and lists that would be theirs.
    public let calendars: [String]
    public var id: String { name }
}

extension Vault {
    /// The people the titles of calendars nobody has yet point to. Only an offer: nothing is kept until one is ticked.
    /// - Parameter titles: calendar or list identifier to its title.
    public func peopleFound(in titles: [String: String]) -> [FoundPerson] {
        var found: [String: [String]] = [:], people: [String: FamilyProfile.ID] = [:]
        let family = profiles.people.filter { !ProfileBook.isUntouchedPlaceholder($0) }
        for (calendar, title) in titles.sorted(by: { ($0.value, $0.key) < ($1.value, $1.key) }) where personTags[calendar] == nil {
            if let known = PersonTagMatcher.person(forTitle: title, among: family) {
                found[known.name, default: []].append(calendar)
                people[known.name] = known.id
            } else if let name = PersonTagMatcher.newName(inTitle: title), profiles.match(calendarName: name, visitors: visitors.people.map(\.name)) == .new {
                let key = found.keys.first { ProfileText.isSame($0, name) } ?? name
                found[key, default: []].append(calendar)
            }
        }
        return found.map { FoundPerson(name: $0.key, person: people[$0.key], calendars: $0.value.sorted()) }.sorted { $0.name < $1.name }
    }

    /// Adds someone found, as an adult or a child, and gives them the calendars that named them.
    public mutating func add(_ found: FoundPerson, stage: FamilyProfile.Stage, now: Date = Date()) throws {
        let id: FamilyProfile.ID
        if let known = found.person { id = known } else { id = try profiles.addProfile(named: found.name, stage: stage, now: now).id }
        for calendar in found.calendars { setPerson(id, ofCalendar: calendar) }
    }

    /// Whether someone found in the calendars may be you: while you are the "Me" Inglenook made, with nothing filled in.
    public var mayFindYou: Bool { profiles.ownerProfile.map(ProfileBook.isUntouchedPlaceholder) == true }

    /// The person found is you, so "Me" takes their name and there is no second page.
    public mutating func addAsYou(_ found: FoundPerson) throws {
        guard mayFindYou, found.person == nil, let me = profiles.owner else { throw ProfileError.noSuchPerson(found.name) }
        try renamePerson(me, to: found.name)
        for calendar in found.calendars { setPerson(me, ofCalendar: calendar) }
    }
}
