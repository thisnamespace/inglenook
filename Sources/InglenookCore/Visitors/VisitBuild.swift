import Foundation

/// "Gran's coming on Saturday", said in Ask: a proposal to put the visit down, which always waits for a tap.
/// Confirming it only says when they are coming. The shopping, the meals and the allergy check are then
/// offered by plain code on the home day and their page, as for a visit put down by hand.
///
/// A brain is shown no visitor, so it only passes on the name it was given. Someone who isn't in People who
/// visit is refused and never added by a brain.
public struct VisitBuild: Sendable, Hashable {
    public static let tool = "visits.add"

    public var visitor: Visitor
    public var day: String

    public enum Problem: Error, Equatable, Sendable {
        case noName, unknown(String), badDay, dayGone

        /// What went wrong, to follow "The brain".
        public var reason: String {
            switch self {
            case .noName: "left out who is coming"
            case .unknown(let name): "named \(ProposalSentence.clean(name)), who isn't in Settings, People and invites, People who visit. Add them there first"
            case .badDay: "left out which day they're coming, or sent one Inglenook can't use"
            case .dayGone: "sent a day that has gone"
            }
        }
    }

    public init(from arguments: [String: String], book: VisitorBook, now: Date, calendar: Calendar) throws {
        let name = ProfileText.oneLine(arguments["name"] ?? "")
        guard !name.isEmpty else { throw Problem.noName }
        guard let visitor = book.resolve(name) else { throw Problem.unknown(name) }
        let day = ProfileText.oneLine(arguments["day"] ?? "")
        guard let date = MealDay.date(day, calendar: calendar),
              let furthest = calendar.date(byAdding: .day, value: Visit.furthestAhead, to: now), date <= furthest else { throw Problem.badDay }
        guard day >= MealDay.stamp(now, calendar: calendar) else { throw Problem.dayGone }
        self.visitor = visitor
        self.day = day
    }

    /// "Put down that Gran is coming on Sat 9 Jan".
    public func sentence(calendar: Calendar) -> String {
        "Put down that \(ProposalSentence.clean(visitor.name)) is coming on \(ProposedDate.when(day, calendar: calendar))"
    }

    /// Said after Confirm. Nothing about allergies or what they like: these words may be in a conversation a
    /// cloud brain sees.
    public func done(calendar: Calendar) -> String {
        "\(ProposalSentence.clean(visitor.name)) is down for \(ProposedDate.when(day, calendar: calendar)). What to get ready is on their page, and on the home screen in the days before."
    }
}
