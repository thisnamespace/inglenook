import Foundation

/// "Ask AI to build it" for a bill or renewal (Michael, 27 Dec 2026): a sentence, such as "car
/// insurance renews on 3 March", becomes a reminder in Bills and renewals with Inglenook's note on
/// its kind. The brain is shown only that sentence, and what it drafts passes `ActionValidator`
/// before anything is written (rule 4).
///
/// No price: no brain sees one, so none is declared and the note has none. The family adds it in
/// Bills and renewals if they want it counted.
public struct BillBuild: Sendable, Hashable {
    /// The kinds kept in Bills and renewals. Loans and waits have lists of their own.
    public static let kinds: [DueKind] = DueKind.allCases.filter { $0.list == .renewals }

    public var title: String
    public var kind: DueKind
    /// The next day it is due, at the start of that day.
    public var due: Date
    /// How often it comes round: as said, or the kind's own. A passport and a trial happen once.
    public var repeats: ReminderRepeat

    public enum Problem: Error, Equatable, Sendable {
        case noTitle, badKind(String), noDate(String), past(String), already

        /// What went wrong, to follow "The brain".
        public var reason: String {
            switch self {
            case .noTitle: "left out what the bill or renewal is"
            case .badKind(""): "left out what kind of bill or renewal it is"
            case .badKind(let kind): "said it is \(ProposalSentence.clean(kind)), which isn't a kind Bills and renewals keeps"
            case .noDate(""): "left out the day it is due"
            case .noDate(let words): "gave \(ProposalSentence.clean(words)) as the day it is due, which Inglenook can't read"
            case .past(let words): "gave \(ProposalSentence.clean(words)) as the day it is due, which has gone. Give the next one"
            case .already: "proposed a bill or renewal that is already there"
            }
        }
    }

    /// Reads a proposal. Anything it isn't given, such as a price, is left out.
    public init(from arguments: [String: String], now: Date = Date(), calendar: Calendar = .current) throws {
        title = ReminderDraft(title: ProfileText.oneLine(arguments["title"] ?? "")).cleanTitle
        guard title.contains(where: { $0.isLetter || $0.isNumber }) else { throw Problem.noTitle }

        let said = String(ProfileText.oneLine(arguments["kind"] ?? "").prefix(40))
        guard let kind = Self.kind(said) else { throw Problem.badKind(said) }
        self.kind = kind

        let words = String(ProfileText.oneLine(arguments["due"] ?? "").prefix(40))
        guard !words.isEmpty else { throw Problem.noDate("") }
        guard let day = ProposedDate.parse(words, timeZone: calendar.timeZone).map({ calendar.startOfDay(for: $0) }) else {
            throw Problem.noDate(words)
        }
        guard day >= calendar.startOfDay(for: now) else { throw Problem.past(words) }
        due = day

        switch kind {
        case .passport, .trial: repeats = .never
        default: repeats = Self.repeats(arguments["repeats"] ?? "") ?? DueRules.repeats(for: DueExtras(kind: kind))
        }
    }

    /// One of the kinds in Bills and renewals, by its name or its label.
    static func kind(_ words: String) -> DueKind? {
        let wanted = ProfileText.folded(words)
        guard !wanted.isEmpty else { return nil }
        if wanted == "free trial" { return .trial }
        if wanted == "other renewal" { return .renewal }
        return kinds.first { $0.rawValue == wanted || ProfileText.folded($0.label) == wanted }
    }

    /// Weekly, monthly, quarterly or yearly, or nil for anything else.
    static func repeats(_ words: String) -> ReminderRepeat? {
        switch ProfileText.folded(ProfileText.oneLine(words)) {
        case "weekly", "every week": .weekly
        case "monthly", "every month": .monthly
        case "quarterly", "every 3 months", "every three months": .quarterly
        case "yearly", "annually", "every year": .yearly
        default: nil
        }
    }

    /// The reminder it becomes, due on a day with no time.
    public var draft: ReminderDraft {
        ReminderDraft(title: title, due: due, dueHasTime: false, repeats: repeats)
    }

    /// Inglenook's note on it: its kind, and for a subscription the service's name. Never a price.
    public var extras: DueExtras {
        DueExtras(kind: kind, service: kind == .subscription ? title : nil)
    }

    /// True when Bills and renewals already has an open one with this title.
    public func isAlready(in reminders: [FamilyReminder]) -> Bool {
        let wanted = ProfileText.folded(title)
        return reminders.contains {
            !$0.isDone && DueList.named($0.listTitle) == .renewals && ProfileText.folded($0.title) == wanted
        }
    }

    /// The card: "Add Car insurance to Bills and renewals: insurance, runs out Wed 3 Mar 2027, every year."
    public func sentence(calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "EEE d MMM yyyy"
        let often = repeats == .never ? "" : ", \(repeats.label.lowercased())"
        let what = kind == .mot ? kind.label : kind.label.lowercased()
        return "Add \(ProposalSentence.clean(title)) to Bills and renewals: \(what), "
            + "\(kind.verb.ahead) \(formatter.string(from: due))\(often)."
    }
}
