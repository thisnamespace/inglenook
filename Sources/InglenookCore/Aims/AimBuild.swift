import Foundation

/// A family aim a brain suggests, from the conversation or "Ask AI to build it". It always waits for an adult's
/// tap, whatever the grant says, and the card names everything the tap agrees to: what it is, how many times,
/// the last day and who is taking part. A brain is shown no aim and no total, and can't tick, change or end one.
/// Times for the calendar are events of their own, each with its own card.
public struct AimBuild: Sendable, Hashable {
    public static let tool = "aims.add"

    public var title: String
    public var people: [FamilyProfile]
    public var times: Int
    public var ends: String

    public enum Problem: Error, Equatable, Sendable {
        case noTitle, noPerson(String), badTimes(String), badDay(String), already, cannot(AimProblem)

        /// What went wrong, to follow "The brain".
        public var reason: String {
            switch self {
            case .noTitle: "left out what the aim is"
            case .noPerson(""): "left out who is taking part"
            case .noPerson(let name): "named \(ProposalSentence.clean(name)), who isn't one of the family in Settings, People and invites"
            case .badTimes(""): "left out how many times"
            case .badTimes(let words): "said \(ProposalSentence.clean(words)) times, not a whole number from 1 to \(FamilyAim.timesRange.upperBound)"
            case .badDay(let words): "gave \(ProposalSentence.clean(words)) as the last day, which isn't a day in the next year"
            case .already: "suggested an aim you already have"
            case .cannot(.refused(_)): "suggested an aim about weight, food or health, which Inglenook keeps out of family aims"
            case .cannot(.full): "suggested an aim when you already have \(AimBook.most), the most Inglenook keeps"
            case .cannot: "suggested an aim Inglenook can't use"
            }
        }
    }

    private static let everyone: Set<String> = ["", "all", "all of us", "everyone", "everybody", "family", "the family", "the whole family", "us", "we"]

    /// Reads a proposal. Nobody named is everyone in People, and the card then names them.
    public init(from arguments: [String: String], book: AimBook, profiles: ProfileBook, now: Date, calendar: Calendar) throws {
        title = ProfileText.oneLine(arguments["title"] ?? "")
        guard title.contains(where: { $0.isLetter || $0.isNumber }) else { throw Problem.noTitle }

        let named = ProfileText.oneLine(String((arguments["person"] ?? "").prefix(400)))
        if Self.everyone.contains(ProfileText.folded(named)) {
            people = profiles.people
        } else {
            people = try Recipients.split(named).flatMap { name -> [FamilyProfile] in
                if let person = profiles.resolve(name) { return [person] }
                // "Sam and Ella", as one.
                let parts = name.components(separatedBy: " and ").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                let found = parts.compactMap { profiles.resolve($0.hasPrefix("and ") ? String($0.dropFirst(4)) : $0) }
                guard !found.isEmpty, found.count == parts.count else { throw Problem.noPerson(name) }
                return found
            }
        }
        guard !people.isEmpty else { throw Problem.noPerson("") }

        let count = String(ProfileText.oneLine(arguments["times"] ?? "").prefix(20))
        guard let times = Int(count), FamilyAim.timesRange.contains(times) else { throw Problem.badTimes(count) }
        self.times = times

        let due = String(ProfileText.oneLine(arguments["due"] ?? "").prefix(40))
        if due.isEmpty {
            ends = AimIdea.endOfMonth(now: now, calendar: calendar)
        } else {
            guard let day = ProposedDate.parse(due, timeZone: calendar.timeZone) else { throw Problem.badDay(due) }
            ends = MealDay.stamp(day, calendar: calendar)
        }

        let wanted = ProfileText.folded(title)
        guard !book.running(today: MealDay.stamp(now, calendar: calendar)).contains(where: { ProfileText.folded($0.title) == wanted }) else { throw Problem.already }
        // The same checks as one made by hand, before there is a card to tap.
        var trial = book
        do {
            title = try trial.add(title: title, people: people.map(\.id), times: times, ends: ends, now: now, calendar: calendar).title
        } catch let problem as AimProblem {
            throw problem == .dayGone || problem == .tooFar ? Problem.badDay(due) : Problem.cannot(problem)
        }
    }

    /// The card: "Start a family aim: Family walks, 5 times by Sunday 31 January, with Sam, Ella and Percy."
    public func sentence(calendar: Calendar) -> String {
        let count = times == 1 ? "once" : "\(times) times"
        return "Start a family aim: \(ProposalSentence.clean(title)), \(count) by \(AimWords.day(ends, calendar: calendar)), with \(Recipients.list(people.map { ProposalSentence.clean($0.name) }))."
    }

    /// Adds it, once it was confirmed.
    public func apply(to book: inout AimBook, now: Date, calendar: Calendar) throws {
        do {
            try book.add(title: title, people: people.map(\.id), times: times, ends: ends, now: now, calendar: calendar)
        } catch let problem as AimProblem {
            throw Problem.cannot(problem)
        }
    }

    /// Said after Confirm.
    public var done: String { "Started \(ProposalSentence.clean(title)). It's on the home screen, and in Family, To do, Family aims." }
}
