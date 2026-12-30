import Foundation

/// "Ask AI to build it" for a chore (Michael, 27 Dec 2026): a sentence, such as "Sam empties the
/// dishwasher every day", becomes a repeating reminder in that person's list. The brain is shown only
/// that sentence, and what it drafts passes `ActionValidator` before anything is written (rule 4).
///
/// Stars: a brain may suggest a chore's, 1 to 5 (Michael, 27 Dec 2026), and is never shown a star
/// total, a reward or what was earned or traded, so it judges only the job. Left out, the chore earns
/// the usual one, and the card says where to change that.
public struct ChoreBuild: Sendable, Hashable {
    /// How often a chore may come round. Quarterly and yearly are bills, not chores.
    public static let repeatChoices: [ReminderRepeat] = [.daily, .weekly, .fortnightly, .monthly]

    public var title: String
    /// The name on the person's list, as Inglenook tags it. Nil for the usual list, for everyone.
    public var person: String?
    /// True when the person has no Reminders list of their own yet, so confirming it makes one,
    /// named `listTitle`, and tags it with their name as Settings, People and invites does (Michael, 27 Dec 2026).
    public var makesList: Bool
    public var repeats: ReminderRepeat
    /// The first day it is due, at the start of that day.
    public var firstDay: Date
    /// The stars the brain suggested for ticking it, 1 to 5. Nil when it suggested none.
    public var stars: Int?

    public enum Problem: Error, Equatable, Sendable {
        case noTitle, noPerson(String), noRepeat(String), badDay(String), badStars(String), already

        /// What went wrong, to follow "The brain".
        public var reason: String {
            switch self {
            case .noTitle: "left out what the chore is"
            case .noPerson(let name): "named \(ProposalSentence.clean(name)), who isn't one of the family in Settings, People and invites"
            case .noRepeat(""): "left out how often the chore comes round"
            case .noRepeat(let words): "said it comes round \(ProposalSentence.clean(words)), not every day, week, 2 weeks or month"
            case .badDay(let words): "gave \(ProposalSentence.clean(words)) as its first day, which isn't today or a day to come"
            case .badStars(let words): "gave it \(ProposalSentence.clean(words)) stars, not a whole number from 1 to \(StarBook.maxStarsPerChore)"
            case .already: "proposed a chore that is already there"
            }
        }
    }

    /// Reads a proposal.
    /// - Parameters:
    ///   - people: the names that have a list of their own in Reminders, tagged in Settings, People and invites.
    ///   - family: other names Inglenook knows, such as those on a calendar (`Vault.people`). Someone
    ///     here or in `profiles` with no list of their own has one made when the chore is confirmed.
    ///   - profiles: so a label a cloud brain was shown, such as "Child B", finds the person it stands for.
    public init(from arguments: [String: String], people: [String], family: [String] = [], profiles: ProfileBook,
                now: Date = Date(), calendar: Calendar = .current) throws {
        title = ReminderDraft(title: ProfileText.oneLine(arguments["title"] ?? "")).cleanTitle
        guard title.contains(where: { $0.isLetter || $0.isNumber }) else { throw Problem.noTitle }

        let given = String(ProfileText.oneLine(arguments["person"] ?? "").prefix(FamilyProfile.maxNameLength))
            .trimmingCharacters(in: .whitespaces)
        if given.isEmpty {
            person = nil
            makesList = false
        } else {
            let profile = profiles.resolve(given)
            let wanted = ProfileText.folded(profile?.name ?? given)
            if let name = people.first(where: { ProfileText.folded($0) == wanted }) {
                person = name
                makesList = false
            } else if let name = profile?.name ?? family.first(where: { ProfileText.folded($0) == wanted }) {
                person = name
                makesList = true
            } else {
                throw Problem.noPerson(given)
            }
        }

        let often = String(ProfileText.oneLine(arguments["repeats"] ?? "").prefix(40))
        guard let repeats = Self.repeats(often) else { throw Problem.noRepeat(often) }
        self.repeats = repeats

        let today = calendar.startOfDay(for: now)
        let due = String(ProfileText.oneLine(arguments["due"] ?? "").prefix(40))
        if due.isEmpty {
            firstDay = today
        } else {
            guard let day = ProposedDate.parse(due, timeZone: calendar.timeZone).map({ calendar.startOfDay(for: $0) }), day >= today else {
                throw Problem.badDay(due)
            }
            firstDay = day
        }

        let starWords = String(ProfileText.oneLine(arguments["stars"] ?? "").prefix(20)).trimmingCharacters(in: .whitespaces)
        if starWords.isEmpty {
            stars = nil
        } else {
            guard let count = Int(starWords), (1...StarBook.maxStarsPerChore).contains(count) else { throw Problem.badStars(starWords) }
            stars = count
        }
    }

    /// One of the four a chore may have, in the words a brain is told to use or Reminders' own.
    static func repeats(_ words: String) -> ReminderRepeat? {
        switch ProfileText.folded(words) {
        case "daily", "every day", "each day": .daily
        case "weekly", "every week", "each week": .weekly
        case "fortnightly", "every 2 weeks", "every two weeks", "every fortnight", "biweekly": .fortnightly
        case "monthly", "every month", "each month": .monthly
        default: nil
        }
    }

    /// The reminder it becomes: due on a day with no time, so it shows all that day.
    public var draft: ReminderDraft {
        ReminderDraft(title: title, due: firstDay, dueHasTime: false, repeats: repeats)
    }

    /// True when the same person already has an open chore with this title.
    public func isAlready(in reminders: [FamilyReminder]) -> Bool {
        let wanted = ProfileText.folded(title)
        return reminders.contains { reminder in
            !reminder.isDone && reminder.isChore && ProfileText.folded(reminder.title) == wanted
                && ProfileText.folded(reminder.person ?? "") == ProfileText.folded(person ?? "")
        }
    }

    /// The list made for someone with none: "Percy's chores".
    public static func listTitle(for person: String) -> String {
        "\(Possessive.of(ProfileText.oneLine(person))) chores"
    }

    /// The list it goes in when one is made for it. Nil when it goes in a list already there.
    public var newList: String? {
        guard makesList, let person else { return nil }
        return Self.listTitle(for: person)
    }

    /// The stars it earns once added: the brain's suggestion, or the usual one.
    public var earns: Int { stars ?? 1 }

    /// The card: "Add a chore for Sam: Empty the dishwasher, every day from Mon 28 Dec."
    /// - Parameter collectsStars: whether the person collects stars, so the card says what it earns
    ///   and where a chore's stars are set. A suggestion for someone who doesn't collect them is not kept.
    public func sentence(collectsStars: Bool = false, calendar: Calendar = .current) -> String {
        let whose = person.map { " for \(ProposalSentence.clean($0))" } ?? ""
        var line = "Add a chore\(whose): \(ProposalSentence.clean(title)), \(repeats.label.lowercased()) from \(Self.day(firstDay, calendar))."
        if let newList {
            line += " \(ProposalSentence.clean(person ?? "")) has no list in Reminders yet, so this makes one called \(ProposalSentence.clean(newList)), marked as theirs."
        }
        guard collectsStars else { return line }
        let count = earns == 1 ? "1 star" : "\(earns) stars"
        return line + " It earns \(count). Family, To do, Chore stars changes that."
    }

    private static func day(_ date: Date, _ calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "EEE d MMM"
        return formatter.string(from: date)
    }
}
