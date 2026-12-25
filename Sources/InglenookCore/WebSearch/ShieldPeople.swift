import Foundation

/// Who web search's shield knows by name, and what a search may say in their place (Michael's
/// decision of 25 Dec 2026). A search never says "Child B": a label means nothing to a search
/// engine. It says "a 9-year-old who likes swimming", and only when Profiles' cloud setting allows
/// ages and interests. Never allergies, food, access needs, memberships, notes or anything about a
/// school: only the age and, when the search is about presents or things to do, up to two likes.
public enum ShieldPeople {
    /// The most likes a description carries.
    public static let maxLikes = 2

    /// Words that make a person's likes matter to a search: presents and things to do.
    public static let likesMatter: Set<String> = [
        "present", "presents", "gift", "gifts", "birthday", "christmas", "stocking", "toy", "toys", "game", "games",
        "book", "books", "ideas", "idea", "activity", "activities", "class", "classes", "club", "clubs", "party",
        "parties", "camp", "holiday", "lessons", "hobby", "things", "day", "days", "trip", "kit", "set", "treat"
    ]

    /// - Parameters:
    ///   - level: Profiles' cloud visibility for the brain that searches, from
    ///     `ProfileBrief.level(policy:leavesDevice:yourKey:)`. Below "Ages and interests" a person
    ///     is only "a child" or "an adult".
    ///   - otherNames: names known from elsewhere, such as family members without a profile and
    ///     whose a calendar is. They are replaced by "someone".
    ///   - query: the search, so likes are added only when they matter to it.
    public static func make(book: ProfileBook, otherNames: [String] = [], level: CloudVisibility, query: String,
                            now: Date = Date(), calendar: Calendar = .current) -> [ShieldPerson] {
        let queryWords = Set(SearchShield.words(in: query).map(SearchShield.folded))
        let wantsLikes = !queryWords.isDisjoint(with: likesMatter)
        var people: [ShieldPerson] = []
        for person in book.people {
            let names = ([person.name] + person.alsoCalled).filter { !isPlaceholder($0) }
            guard !names.isEmpty else { continue }
            people.append(ShieldPerson(names: names, description: "", shortDescription: ""))
        }
        // Likes go only if no known name or contact detail is in them, checked with every name known.
        let bare = people + otherNames.map { ShieldPerson(names: [$0], description: "") }
        var index = 0
        for person in book.people where !([person.name] + person.alsoCalled).filter({ !isPlaceholder($0) }).isEmpty {
            let age = level >= .summary ? person.age(on: now, calendar: calendar) : nil
            var likes: [String] = []
            if wantsLikes, level >= .summary {
                for tag in person.likes where likes.count < maxLikes {
                    let text = SearchShield.normalised(tag.text)
                    guard !text.isEmpty, text.count <= 30, SearchShield.check(text, people: bare, now: now, calendar: calendar).isEmpty,
                          // Not a like the search already says: "cycling club" needs no "who likes cycling".
                          queryWords.isDisjoint(with: SearchShield.words(in: text).map(SearchShield.folded)) else { continue }
                    likes.append(text.lowercased())
                }
            }
            people[index].description = description(stage: person.stage, age: age, likes: likes)
            people[index].shortDescription = shortDescription(stage: person.stage, age: age)
            people[index].mask = person.stage == .adult ? "a relative" : "my child"
            people[index].plain = description(stage: person.stage, age: nil, likes: [])
            people[index].plainShort = shortDescription(stage: person.stage, age: nil)
            index += 1
        }
        for name in otherNames where !isPlaceholder(name) {
            people.append(ShieldPerson(names: [name], description: "someone", shortDescription: "someone"))
        }
        return people
    }

    /// "a 9-year-old who likes swimming and Lego", "a baby", "a child".
    static func description(stage: FamilyProfile.Stage, age: Int?, likes: [String]) -> String {
        var text: String
        switch age {
        case .some(0): text = "a baby"
        case .some(let years) where years == 8 || years == 11 || years == 18 || (80...89).contains(years):
            text = "an \(years)-year-old"
        case .some(let years): text = "a \(years)-year-old"
        case .none: text = stage == .child ? "a child" : "an adult"
        }
        if !likes.isEmpty {
            text += " who likes " + (likes.count == 1 ? likes[0] : likes.dropLast().joined(separator: ", ") + " and " + (likes.last ?? ""))
        }
        return text
    }

    /// "the 9-year-old", "the baby", "the child".
    static func shortDescription(stage: FamilyProfile.Stage, age: Int?) -> String {
        switch age {
        case .some(0): "the baby"
        case .some(let years): "the \(years)-year-old"
        case .none: stage == .child ? "the child" : "the adult"
        }
    }

    /// The owner's profile before it is renamed is called "Me": replacing "me" in every search would
    /// make nonsense of them.
    static func isPlaceholder(_ name: String) -> Bool {
        let folded = SearchShield.folded(ProfileText.oneLine(name))
        let base = SearchShield.folded(ProfileBook.ownerPlaceholderName)
        return folded.isEmpty || folded == base || (folded.hasPrefix(base + " ") && Int(folded.dropFirst(base.count + 1)) != nil)
    }
}
