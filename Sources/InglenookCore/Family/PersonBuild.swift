import Foundation

/// "Ask AI to build it" for a person (Michael, 27 Dec 2026): a sentence, such as "Percy, born May 2019,
/// loves dinosaurs, allergic to peanuts", becomes a profile in People, or more for someone already
/// there. The brain is shown only that sentence, and what it drafts always waits for a tap (rule 4).
///
/// It only adds. Someone already there keeps their name and stage, and their birth month and year
/// once set; they only gain tags. The tags are the family's own words, typed by them, so they are
/// not marked as learned (Michael's default for question 73).
public struct PersonBuild: Sendable, Hashable {
    /// The fields a build may fill: never access needs, memberships or notes.
    public static let fields: [FamilyProfile.Field] = [.allergies, .food, .likes, .dislikes]

    public var name: String
    /// The profile it adds to, when the name or label is someone already there.
    public var existing: FamilyProfile?
    /// Nil for someone already there: their stage is left as it is.
    public var stage: FamilyProfile.Stage?
    public var birthMonth: Int?
    public var birthYear: Int?
    /// Only tags they don't have yet, as many as there is room for.
    public var tags: [FamilyProfile.Field: [String]]

    public enum Problem: Error, Equatable, Sendable {
        case noName, full, badStage(String), nothing, allergy(String)

        /// What went wrong, to follow "The brain".
        public var reason: String {
            switch self {
            case .noName: "left out their name"
            case .full: "added someone when People already has \(ProfileBook.maxProfiles), the most it keeps"
            case .badStage(""): "left out whether they are an adult or a child"
            case .badStage(let stage): "said they are \(ProposalSentence.clean(stage)), not an adult or a child"
            // Never cut short or left out: a missing allergy is worse than no profile.
            case .allergy(let text): "wrote an allergy Inglenook can't keep as it is: \(ProposalSentence.clean(text)). Add it by hand in Settings, People and invites"
            case .nothing: "sent nothing that isn't on the profile already"
            }
        }
    }

    /// Reads a proposal. A name or a label such as "Child B" for someone already there adds to them.
    public init(from arguments: [String: String], profiles: ProfileBook, now: Date = Date(), calendar: Calendar = .current) throws {
        let given = String(ProfileText.oneLine(arguments["name"] ?? "").prefix(FamilyProfile.maxNameLength))
            .trimmingCharacters(in: .whitespaces)
        if let known = profiles.resolve(given) {
            existing = known
            name = known.name
        } else {
            // A label for nobody would become someone called "Child C".
            guard !given.isEmpty, !given.contains("["), !Self.isLabel(given) else { throw Problem.noName }
            guard profiles.people.count < ProfileBook.maxProfiles else { throw Problem.full }
            name = given
            let words = ProfileText.folded(arguments["stage"] ?? "")
            switch words {
            case "adult", "grown-up", "grown up", "grownup": stage = .adult
            case "child", "kid", "baby", "teenager", "teen": stage = .child
            default: throw Problem.badStage(String(ProfileText.oneLine(arguments["stage"] ?? "").prefix(40)))
            }
        }
        if existing?.birthYear == nil && existing?.birthMonth == nil,
           let born = Self.born(arguments["born"] ?? "", now: now, calendar: calendar) {
            birthYear = born.year
            birthMonth = born.month
        }
        var tags: [FamilyProfile.Field: [String]] = [:]
        for field in Self.fields {
            let had = existing?.tags(field) ?? []
            var seen = Set(had.map { ProfileText.folded($0.text) })
            let room = max(0, FamilyProfile.maxTagsPerField - had.count)
            let wanted = Self.lines(arguments[field.rawValue] ?? "").filter { seen.insert(ProfileText.folded($0)).inserted }
            if field == .allergies, let lost = wanted.first(where: { $0.count > ProfileTag.maxLength }) ?? wanted.dropFirst(room).first {
                throw Problem.allergy(lost)
            }
            let new = wanted.prefix(room).map { String($0.prefix(ProfileTag.maxLength)).trimmingCharacters(in: .whitespaces) }
            if !new.isEmpty { tags[field] = Array(new) }
        }
        self.tags = tags
        if existing != nil, tags.isEmpty, birthYear == nil { throw Problem.nothing }
    }

    /// "Child B", "Adult A": the labels a cloud brain is shown in place of names.
    static func isLabel(_ name: String) -> Bool {
        name.range(of: #"^(?i:adult|child) [A-Z]{1,2}$"#, options: .regularExpression) != nil
    }

    /// The year and, if given, the month, from yyyy-MM or yyyy. A whole date gives its month only,
    /// since Inglenook never keeps the day (README, Profiles). Nil for anything else, before 1900 or
    /// still to come.
    static func born(_ text: String, now: Date, calendar: Calendar) -> (year: Int, month: Int?)? {
        let line = ProfileText.oneLine(text)
        guard let match = line.range(of: #"^\d{4}(-\d{1,2}(-\d{1,2})?)?$"#, options: .regularExpression) else { return nil }
        let parts = line[match].split(separator: "-").compactMap { Int($0) }
        guard let year = parts.first else { return nil }
        let month = parts.count > 1 ? parts[1] : nil
        if let month, !(1...12).contains(month) { return nil }
        let thisYear = calendar.component(.year, from: now)
        let thisMonth = calendar.component(.month, from: now)
        guard year >= 1900, year < thisYear || (year == thisYear && (month ?? 1) <= thisMonth) else { return nil }
        return (year, month)
    }

    private static let nothing: Set<String> = ["none", "no", "nothing", "n/a", "na", "nil", "unknown", "not given", "not known", "none known"]

    /// One tag on each line, or separated by commas when it is all on one. Each is a word or two,
    /// cut to `ProfileTag.maxLength` by `init`. "Fish and chips" stays one.
    static func lines(_ text: String) -> [String] {
        let rows = text.split(whereSeparator: { $0.isNewline || $0 == ";" }).map(String.init)
        let parts = rows.count == 1 ? rows[0].split(separator: ",").map(String.init) : rows
        return parts.compactMap { part in
            let tag = ProfileText.oneLine(part)
                .replacingOccurrences(of: #"^(?:[-•*]|\d{1,3}[.)])\s+"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: CharacterSet(charactersIn: " ,."))
            guard tag.contains(where: { $0.isLetter || $0.isNumber }) else { return nil }
            // "None" is nothing to add, and never says there are no allergies: only a person can say that.
            let folded = ProfileText.folded(tag)
            return nothing.contains(folded) || folded.hasPrefix("no known") || folded.hasPrefix("no allerg") ? nil : tag
        }
    }

    /// The card: "Add Percy to People: a child, born May 2019. Allergies: peanuts and sesame. Likes ..."
    /// Every allergy is named in full, never "and 2 more": a wrong one is the thing to catch.
    public var sentence: String {
        func list(_ names: [String], all: Bool = false) -> String {
            let shown = (all ? names : Array(names.prefix(5))).map(ProposalSentence.clean)
            return names.count > shown.count ? shown.joined(separator: ", ") + " and \(names.count - shown.count) more" : Recipients.list(shown)
        }
        let who = ProposalSentence.clean(name)
        var about: [String] = []
        if let stage { about.append(stage == .child ? "a child" : "an adult") }
        if let birthYear {
            let month = birthMonth.map { Self.monthName($0) + " " } ?? ""
            about.append("born \(month)\(birthYear)")
        }
        var parts = [existing == nil ? "Add \(who) to People" + (about.isEmpty ? "" : ": " + about.joined(separator: ", "))
                                     : "Add to \(who)'s profile" + (about.isEmpty ? "" : ": " + about.joined(separator: ", "))]
        if let allergies = tags[.allergies] { parts.append("Allergies: \(list(allergies, all: true))") }
        if let food = tags[.food] { parts.append("Food: \(list(food))") }
        if let likes = tags[.likes] { parts.append("Likes \(list(likes))") }
        if let dislikes = tags[.dislikes] { parts.append("Dislikes \(list(dislikes))") }
        return parts.joined(separator: ". ")
    }

    private static func monthName(_ month: Int) -> String {
        let names = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October",
                     "November", "December"]
        return names[min(max(month, 1), 12) - 1]
    }

    /// Adds it to the book: to the profile it names, or as a new one. Returns the profile's id and
    /// how it was before, nil if it is new, for Undo.
    public func apply(to book: inout ProfileBook, now: Date = Date()) throws -> (id: FamilyProfile.ID, before: FamilyProfile?) {
        let before: FamilyProfile?
        let id: FamilyProfile.ID
        if let existing {
            guard let current = book.profile(existing.id) else { throw ProfileError.noSuchPerson(name) }
            before = current
            id = current.id
        } else {
            guard book.people.count < ProfileBook.maxProfiles else { throw Problem.full }
            do {
                id = try book.addProfile(named: name, stage: stage ?? .adult, now: now).id
            } catch ProfileError.tooManyProfiles {
                throw Problem.full
            }
            before = nil
        }
        guard let index = book.people.firstIndex(where: { $0.id == id }) else { throw ProfileError.noSuchPerson(name) }
        if let birthYear, book.people[index].birthYear == nil, book.people[index].birthMonth == nil {
            book.people[index].birthYear = birthYear
            book.people[index].birthMonth = birthMonth
        }
        for field in Self.fields {
            for text in tags[field] ?? [] {
                do {
                    // The family's own words: no learning source (question 73's default).
                    if try book.addTag(text, to: field, for: id, source: nil, now: now) != nil, field == .allergies {
                        book.people[index].noKnownAllergies = false
                    }
                } catch ProfileError.tooManyTags {
                    break
                }
            }
        }
        return (id, before)
    }
}
