import Foundation

// The family's photos, by way of the home (30 Dec 2026). They are abilities like the rest, and these ids are the ones the
// app has a screen for. What is special about a photo is what is never done with one:
// - no picture, name, place, day or word about one goes to a brain off this device, at any setting. An answer about photos
//   is never made into anything a brain could be shown, and a fact learned from one stays here (`HomeFact.isFromPhotos`);
// - only a photo from an album both adults share is shown, and never a screenshot, a document, or a hidden or locked one;
// - the name of a child outside the family is never asked for;
// - somebody who has died, or shouldn't be shown, isn't asked about again or brought up.
// Pictures are live: in memory while they are looked at, and gone at a lock.

/// The photo abilities the app has a screen for, by the ids agreed with the home.
public enum HomePhotoAbility: String, Sendable, CaseIterable, Hashable {
    case search = "photos.search"
    case thisDay = "photos.this_day"
    /// Albums worth making, by day and place.
    case albums = "photos.albums"
    case makeAlbum = "photos.make_album"
    /// "Remember this?"
    case ask = "photos.ask"
    case describe = "photos.describe"
    case dontAsk = "photos.dont_ask"
    /// Somebody not to be asked about or brought up.
    case rest = "photos.rest"
    case picture = "photos.picture"

    /// Whether it should change anything. One that says otherwise isn't used.
    var changes: Bool {
        switch self {
        case .makeAlbum, .describe, .dontAsk, .rest: true
        case .search, .thisDay, .albums, .ask, .picture: false
        }
    }

    /// Asked for by somebody by name or words, so a person at rest isn't left out of it.
    var isLookedFor: Bool { self == .search || self == .picture }

    /// The needs the app fills in, by the ids agreed with the home.
    public enum Need: String, Sendable { case words, from, until, place, photo, group, name, person, day }
}

public enum HomePhotos {
    /// How many are asked about at a time.
    public static let atATime = 5

    /// The home's photo abilities that this version has a use for.
    public static func offered(in list: HomeAbilities) -> [HomeAbility] {
        HomePhotoAbility.allCases.compactMap { kind in
            guard let ability = list.ability(kind.rawValue), ability.sort == .photos, ability.changes == kind.changes else { return nil }
            return ability
        }
    }

    /// A photo, or a group of them, that may be shown: the home has to say which it is, and that it is shared.
    public static func mayShow(_ item: HomeItem) -> Bool { item.shared && (item.type == "photo" || item.type == "album") }

    /// The answer with only what may be shown.
    /// - Parameter resting: people not to be brought up, unless they were looked for.
    public static func fit(_ answer: HomeAnswer, for kind: HomePhotoAbility, resting: Set<String>) -> HomeAnswer {
        var copy = answer
        copy.shapes = answer.shapes.compactMap { shape -> HomeShape? in
            shape.keeping { item in
                mayShow(item) && (kind.isLookedFor || item.people.allSatisfy { !resting.contains($0.id) })
            }
        }
        return copy
    }

    /// What to look for, from words typed or said: "photos of Gran at the beach last summer" is Gran at the beach, and the
    /// days of last summer.
    public static func values(from text: String, now: Date, calendar: Calendar) -> HomeValues {
        var said = HomeSpeech.plain(text)
        let start = "^(?:.*?\\b)?(?:photos?|pictures?|pics?|photographs?|albums?)(?: (?:of|from|with|taken|at|in|on|when))*\\b"
        if let found = said.range(of: start, options: .regularExpression) { said.removeSubrange(found) }
        var values: HomeValues = [:]
        let query = PhotoQuery.parse(said, now: now, calendar: calendar)
        if let phrase = query.datePhrase, let from = query.from {
            said = said.replacingOccurrences(of: phrase, with: " ")
            values[HomePhotoAbility.Need.from.rawValue] = MealDay.stamp(from, calendar: calendar)
            let last = query.until.flatMap { calendar.date(byAdding: .day, value: -1, to: $0) } ?? from
            values[HomePhotoAbility.Need.until.rawValue] = MealDay.stamp(max(last, from), calendar: calendar)
        }
        let joins: Set<String> = ["of", "from", "with", "in", "on", "at", "during", "taken", "when", "and"]
        var words = said.split(separator: " ").map(String.init)
        while let first = words.first, joins.contains(first) { words.removeFirst() }
        while let last = words.last, joins.contains(last) { words.removeLast() }
        if !words.isEmpty { values[HomePhotoAbility.Need.words.rawValue] = words.joined(separator: " ") }
        return values
    }

    /// The questions to ask now, each one that may be asked put so that it can be.
    public static func questions(in answer: HomeAnswer) -> [HomeQuestion] {
        var seen = Set<String>(), found: [HomeQuestion] = []
        for case .question(let question) in answer.shapes where seen.insert(question.id).inserted {
            if let asked = mayAsk(question) { found.append(asked) }
        }
        return Array(found.prefix(atATime))
    }

    /// Who somebody is may be asked only when the home says it is a grown-up it doesn't know. When it could be somebody
    /// else's child, where or what is asked in its place.
    static func mayAsk(_ question: HomeQuestion) -> HomeQuestion? {
        guard question.photo.picture != nil else { return nil }
        guard question.about == .who else { return question }
        if question.unknown > 0, !question.mayBeAChild { return question }
        var other = question
        other.about = question.photo.place == nil ? .place : .what
        return other
    }

    /// What a photo is called where it stands alone, for VoiceOver too.
    public static func title(_ item: HomeItem, calendar: Calendar) -> String {
        if !item.title.isEmpty { return item.title }
        let names = item.people.map(\.name).filter { !$0.isEmpty }
        let who = names.isEmpty ? "Photo" : "Photo of " + HomePhotoWords.list(names)
        return [who, item.day.map { HomePhotoWords.day($0, calendar: calendar) }, item.place].compactMap { $0 }.joined(separator: ", ")
    }

    /// As another feature is given it, with nothing of the home's around it.
    public static func shared(_ item: HomeItem) -> SharedPhoto {
        SharedPhoto(id: item.id, day: item.day, words: item.title.isEmpty ? item.note : item.title, place: item.place, people: item.people.map(\.name).filter { !$0.isEmpty })
    }
}

/// The app's own words about a photo. The home says what isn't known, and never puts the question.
public enum HomePhotoWords {
    static func list(_ names: [String]) -> String {
        guard names.count > 1, let last = names.last else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " and " + last
    }

    /// "14 August 2026".
    public static func day(_ stamp: String, calendar: Calendar, year: Bool = true) -> String {
        guard let day = MealDay.date(stamp, calendar: calendar) else { return stamp }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = year ? "d MMMM yyyy" : "d MMMM"
        return formatter.string(from: day)
    }

    /// "Who's this with Ella?", "Where was this?"
    public static func ask(_ question: HomeQuestion) -> String {
        let names = question.photo.people.map(\.name).filter { !$0.isEmpty }
        switch question.about {
        case .who:
            if question.unknown > 1 { return names.isEmpty ? "Who are they?" : "Who else is here with \(list(names))?" }
            return names.isEmpty ? "Who's this?" : "Who's this with \(list(names))?"
        case .place: return "Where was this?"
        case .what: return names.isEmpty ? "What was happening here?" : "What were \(list(names)) doing here?".replacingOccurrences(of: "were \(names[0]) doing", with: "was \(names[0]) doing")
        }
    }

    // MARK: What somebody says back

    public enum Reply: Sendable, Equatable {
        case skip
        /// Not this one again.
        case dontAsk
        /// Somebody has died, or shouldn't be shown.
        case rest
        /// To go with the photo, as it was said.
        case words(String)
        case nothing
    }

    static let longest = 200

    public static func read(_ text: String) -> Reply {
        let said = HomeLinkText.line(text, most: longest), plain = HomeAbilityRules.plain(text)
        guard !plain.isEmpty else { return .nothing }
        func has(_ pattern: String) -> Bool { plain.range(of: pattern, options: .regularExpression) != nil }
        // An apostrophe is a space here, and letters by themselves are joined: "don't" is "don t", and "I'm" is "im".
        if has("\\b(?:died|dead|deceased|passed (?:away|on)|(?:no longer|not) with us|in heaven|we lost (?:him|her|them)|lost (?:him|her|them)|the late|my late|our late|funeral)\\b")
            || has("\\b(?:don ?t|do not|never|please don ?t|shouldn ?t|should not) (?:show|be shown|bring|mention|want to see|remind)\\b") { return .rest }
        if has("^(?:please )?(?:don ?t|do not|stop|never) ask(?:ing)?\\b") { return .dontAsk }
        if has("^(?:skip(?: (?:it|this|that|this one|that one))?|next(?: one)?|pass|(?:i )?(?:don ?t|do not) (?:know|remember)|no idea|(?:im )?not sure|can ?t remember|leave it)$") { return .skip }
        return .words(said)
    }

    /// Said once, and calmly, with no question after it.
    public static let resting = "I won't ask about them again or bring them up. Their photos stay just where they are."

    /// Whom a reply was about: whoever is named in it, or else whoever the question was. Their ids at home.
    public static func whoRests(_ question: HomeQuestion, reply: String) -> [String] {
        let plain = " " + HomeAbilityRules.plain(reply) + " "
        let named = question.photo.people.filter { !$0.name.isEmpty && plain.contains(" " + HomeAbilityRules.plain($0.name) + " ") }
        if !named.isEmpty { return named.map(\.id) }
        let unknown = question.photo.people.filter { $0.name.isEmpty }
        return (unknown.isEmpty ? question.photo.people : unknown).map(\.id)
    }

    // MARK: A fact worth having

    /// Words that say it is somebody's child, whose name isn't kept.
    private static let childish = "\\b(?:child\\w*|kids?|baby|babies|toddler|boy|girl|son|daughter|friends? from (?:school|nursery|playgroup|swimming|class)|classmate|school|nursery|playgroup|playdate|little|little one|years? old|aged)\\b"

    /// One fact from an answer, for a tap, or nil when there is none worth it: a grown-up somebody knows, or a place the
    /// family has been. Never from what was happening in it, which goes with the photo.
    public static func fact(from question: HomeQuestion, reply: String, book: HomeAbilityBook, profiles: ProfileBook, now: Date) -> HomeFact? {
        guard book.learning(.photos) == .askMe, case .words(let said) = read(reply), !HomeTastes.isPrivate(said) else { return nil }
        let plain = HomeAbilityRules.plain(said)
        guard plain.range(of: childish, options: .regularExpression) == nil else { return nil }
        var words = said.trimmingCharacters(in: CharacterSet(charactersIn: " .!,"))
        let start = question.about == .place ? "^(?:it was |that was |this was |we were |it's |that's )?(?:at |in |on )?" : "^(?:it's |it is |that's |that is |this is |he's |she's |they're )"
        words = words.replacingOccurrences(of: "\u{2019}", with: "'")
        if let found = words.range(of: start, options: [.regularExpression, .caseInsensitive]) { words.removeSubrange(found) }
        let count = words.split(separator: " ").count
        guard !words.isEmpty, words.allSatisfy({ $0.isLetter || " -'".contains($0) }) else { return nil }
        let name = words.prefix(1).uppercased() + words.dropFirst()
        let text: String
        switch question.about {
        case .who:
            // Not when two were asked about: the words could be for either.
            guard question.unknown == 1, !question.mayBeAChild, (1...3).contains(count),
                  !profiles.people.contains(where: { MealText.folded($0.name) == MealText.folded(name) }) else { return nil }
            let family = Set(profiles.people.map { MealText.folded($0.name) })
            let with = question.photo.people.map(\.name).first { family.contains(MealText.folded($0)) }
            text = "\(with ?? "The family") knows \(name)"
        case .place:
            guard (1...5).contains(count) else { return nil }
            text = "The family has been to \(words.hasPrefix("the ") ? words : name)"
        case .what: return nil
        }
        guard !book.knows(text), !book.hasPassed(text) else { return nil }
        return HomeFact(text: text, sort: .photos, at: now)
    }
}

// MARK: Naming an album

/// What the phone knows about some days, to name an album from. Worked out here and never sent: only the name the person
/// taps goes.
public struct HomeAlbumClues: Sendable, Equatable {
    public struct Clue: Sendable, Equatable {
        /// The first and last day, both included.
        public var from: String
        public var until: String
        public var words: String

        public init(from: String, until: String? = nil, words: String) {
            self.from = from
            self.until = until ?? from
            self.words = words
        }
    }

    /// Best first: where they went, whose birthday it was, who was staying.
    public var outings: [Clue]
    public var birthdays: [Clue]
    public var visits: [Clue]

    public init(outings: [Clue] = [], birthdays: [Clue] = [], visits: [Clue] = []) {
        self.outings = outings
        self.birthdays = birthdays
        self.visits = visits
    }

    /// From the days out and visits the vault holds, but for anything Only me, with the birthdays the app read live.
    public static func make(_ vault: Vault, birthdays: [Clue] = []) -> HomeAlbumClues {
        let outings = vault.outings.outings.filter { !vault.onlyMe.isMarked(.outing, $0.id.uuidString) }.map { Clue(from: $0.day, words: $0.place.name) }
        let names = Dictionary(vault.visitors.people.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        let visits = vault.visitors.visits.compactMap { visit in names[visit.visitorID].map { Clue(from: visit.day, until: visit.lastDay, words: "\($0)'s visit") } }
        return HomeAlbumClues(outings: outings, birthdays: birthdays, visits: visits)
    }

    /// "Harbour Farm, 14 August 2026", "Ella's birthday, 3 May 2026", "Sandy Bay, 14 to 16 August 2026".
    public func name(for group: HomeItem, calendar: Calendar) -> String {
        guard let from = group.day else { return group.place ?? (group.title.isEmpty ? "Album" : group.title) }
        let until = max(group.until ?? from, from)
        func clue(_ clues: [Clue]) -> String? { clues.first { $0.from <= until && $0.until >= from }?.words }
        let what = clue(outings) ?? clue(birthdays) ?? clue(visits) ?? group.place
        let when = Self.days(from, until, calendar: calendar)
        return HomeLinkText.words(what.map { "\($0), \(when)" } ?? when, most: 60)
    }

    static func days(_ from: String, _ until: String, calendar: Calendar) -> String {
        let last = HomePhotoWords.day(until, calendar: calendar)
        guard from != until else { return last }
        // The same month and year are said once.
        if from.prefix(7) == until.prefix(7), let first = Int(from.suffix(2)) { return "\(first) to \(last)" }
        return HomePhotoWords.day(from, calendar: calendar, year: from.prefix(4) != until.prefix(4)) + " to " + last
    }
}
