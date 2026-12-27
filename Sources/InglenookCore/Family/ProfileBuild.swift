import Foundation

/// "Ask AI to build it" for a person (Michael, 26 Dec 2026): "Ella is 6, loves climbing and can't have
/// nuts" becomes her profile. A tag it adds is learned, so it follows the learning switches and keeps
/// where it came from (rule 6). It only adds: nothing already in a profile is changed or removed.
public struct ProfileBuild: Sendable, Hashable {
    public static let tool = "profiles.build"
    public static let maxTags = 40

    public var name: String
    /// The profile it adds to, or nil for someone new.
    public var existing: FamilyProfile?
    public var stage: FamilyProfile.Stage
    public var birthMonth: Int?
    public var birthYear: Int?
    public var tags: [FamilyProfile.Field: [String]]
    /// Lines it couldn't use, said on the card so nothing goes missing without a word.
    public var leftOut: [String]

    public enum Problem: Error, Equatable, Sendable {
        case noName, nothing, allergy(String)

        /// What went wrong, to follow "The brain".
        public var reason: String {
            switch self {
            case .noName: "left out who the profile is for"
            case .nothing: "left out what to put in the profile"
            // Never dropped or cut short: a missing allergy is worse than no profile.
            case .allergy(let text): "wrote an allergy Inglenook can't keep as it is: \(ProposalSentence.clean(text)). Add it by hand in Settings, People"
            }
        }
    }

    /// Reads a proposal: `person`, and `text` with one line for each kind of thing, such as
    /// "allergies: nuts, eggs".
    public init(from arguments: [String: String], profiles: ProfileBook, now: Date, calendar: Calendar) throws {
        let who = ProfileText.oneLine(arguments["person"] ?? "")
        existing = profiles.resolve(who)
        name = existing?.name ?? who
        // A label nobody has, or one the shield left behind, is not a name.
        guard name.contains(where: \.isLetter), name.count <= FamilyProfile.maxNameLength, !name.contains("["),
              existing != nil || name.range(of: #"^(?:adult|child) [a-z]{1,2}$"#, options: [.regularExpression, .caseInsensitive]) == nil else {
            throw Problem.noName
        }
        var stage: FamilyProfile.Stage?
        var month: Int?, year: Int?
        var tags: [FamilyProfile.Field: [String]] = [:]
        var leftOut: [String] = []
        var room = Self.maxTags
        for line in (arguments["text"] ?? "").split(whereSeparator: { $0.isNewline || $0 == ";" }).map(String.init) {
            let line = ProfileText.oneLine(line).replacingOccurrences(of: #"^[-•*]\s+"#, with: "", options: .regularExpression)
            guard !line.isEmpty else { continue }
            let parts = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            let key = ProfileText.folded(parts[0])
            let value = parts.count > 1 ? parts[1] : ""
            if key.contains("allerg") || key.contains("intoleran") {
                let named = parts.count > 1 ? value : line.replacingOccurrences(of: #"^.*?\b(?:to|:)\s+"#, with: "", options: [.regularExpression, .caseInsensitive])
                for allergy in Self.list(named) {
                    guard allergy.count <= ProfileTag.maxLength else { throw Problem.allergy(allergy) }
                    tags[.allergies, default: []].append(allergy)
                }
            } else if let field = Self.field(key), parts.count > 1 {
                for tag in Self.list(value) {
                    guard tag.count <= ProfileTag.maxLength, room > 0 else { leftOut.append(tag); continue }
                    tags[field, default: []].append(tag)
                    room -= 1
                }
            } else if key == "stage" || (parts.count == 1 && (key == "child" || key == "adult")) {
                stage = FamilyProfile.Stage(rawValue: ProfileText.folded(parts.count > 1 ? value : key))
            } else if key == "age", let age = Int(value.prefix { $0.isNumber }), (0...120).contains(age) {
                // Only the year is kept, so this is the age all this year.
                year = calendar.component(.year, from: now) - age
            } else if key == "born" || key == "birthday", let born = Self.born(value, now: now, calendar: calendar) {
                month = born.month
                year = born.year
            } else {
                leftOut.append(line)
            }
        }
        if let existing {
            stage = existing.stage
            // What is already there stays.
            if existing.birthYear != nil { month = nil; year = nil }
            for field in FamilyProfile.Field.allCases {
                let had = Set(existing.tags(field).map { ProfileText.folded($0.text) })
                tags[field] = tags[field]?.filter { !had.contains(ProfileText.folded($0)) }
            }
        }
        var seen = Set<String>()
        for field in FamilyProfile.Field.allCases {
            let kept = (tags[field] ?? []).filter { seen.insert(field.rawValue + ProfileText.folded($0)).inserted }
            tags[field] = kept.isEmpty ? nil : kept
        }
        let grownUp = year.map { calendar.component(.year, from: now) - $0 >= 18 } ?? true
        self.stage = stage ?? (grownUp ? .adult : .child)
        birthMonth = month
        birthYear = year
        self.tags = tags
        self.leftOut = leftOut
        guard existing == nil || !tags.isEmpty || year != nil else { throw Problem.nothing }
    }

    private static func field(_ key: String) -> FamilyProfile.Field? {
        switch key {
        case "likes", "like", "loves", "interests", "hobbies": .likes
        case "dislikes", "dislike", "hates": .dislikes
        case "food", "foods", "diet": .food
        case "access", "access needs": .access
        case "memberships", "membership": .memberships
        default: nil
        }
    }

    /// "nuts, eggs and milk" is three things. "None" is nothing, and never says there are no allergies:
    /// only a person can say that (`noKnownAllergies`).
    static func list(_ text: String) -> [String] {
        text.replacingOccurrences(of: #",?\s+and\s+"#, with: ",", options: [.regularExpression, .caseInsensitive])
            .split(separator: ",").compactMap { part in
                let tag = ProfileText.oneLine(String(part)).trimmingCharacters(in: CharacterSet(charactersIn: " ."))
                let nothing = ["", "none", "no", "nothing", "n/a", "unknown", "not given", "none known", "not said"]
                let folded = ProfileText.folded(tag)
                return nothing.contains(folded) || folded.hasPrefix("no known") || folded.hasPrefix("no allerg") ? nil : tag
            }
    }

    /// "2020-06", "2020-06-14" or "2020". The day is never kept.
    private static func born(_ text: String, now: Date, calendar: Calendar) -> (month: Int?, year: Int)? {
        let numbers = text.split(separator: "-").map { Int($0) }
        let thisYear = calendar.component(.year, from: now)
        guard let first = numbers.first, let year = first, (thisYear - 120...thisYear).contains(year) else { return nil }
        let month = numbers.count > 1 ? numbers[1].flatMap { (1...12).contains($0) ? $0 : nil } : nil
        return (month, year)
    }

    /// The card: "Add a profile for Ella: a child, born 2020. Allergies: nuts. Likes: climbing".
    public func sentence(now: Date, calendar: Calendar) -> String {
        var parts: [String] = []
        let born = birthYear.map { year in
            birthMonth.map { ", born \(CaptureReader.months[$0 - 1].capitalized) \(year)" } ?? ", born \(year)"
        } ?? ""
        if existing == nil {
            parts.append("Add a profile for \(ProposalSentence.clean(name)): \(stage == .child ? "a child" : "an adult")\(born)")
        } else {
            parts.append("Add to \(ProposalSentence.clean(name))'s profile\(born)")
        }
        for field in FamilyProfile.Field.allCases {
            guard let list = tags[field] else { continue }
            // Every allergy is named, however many. The rest are cut to a few.
            let most = field == .allergies ? list.count : 8
            let shown = list.prefix(most).map(ProposalSentence.clean).joined(separator: ", ")
            parts.append("\(field.name): \(shown)" + (list.count > most ? " and \(list.count - most) more" : ""))
        }
        if !leftOut.isEmpty { parts.append("Left out: \(leftOut.prefix(3).map(ProposalSentence.clean).joined(separator: ", "))") }
        if tags[.allergies] != nil { parts.append("Check the allergies are right and none is missing") }
        return parts.joined(separator: ". ")
    }

    /// Adds it to the book. Returns the profile's id and how it was before, for Undo.
    public func apply(to book: inout ProfileBook, source: LearningSource, learnedBy: String?,
                      now: Date) throws -> (id: FamilyProfile.ID, before: FamilyProfile?) {
        var next = book
        let profile: FamilyProfile
        if let existing, let now = next.profile(existing.id) {
            profile = now
        } else {
            profile = try next.addProfile(named: name, stage: stage, now: now)
        }
        if let index = next.people.firstIndex(where: { $0.id == profile.id }), let birthYear, next.people[index].birthYear == nil {
            next.people[index].birthYear = birthYear
            next.people[index].birthMonth = birthMonth
        }
        for field in FamilyProfile.Field.allCases {
            for tag in tags[field] ?? [] {
                try next.addTag(tag, to: field, for: profile.id, source: source, learnedBy: learnedBy, now: now)
            }
        }
        let before = book.profile(profile.id)
        book = next
        return (profile.id, before)
    }
}
