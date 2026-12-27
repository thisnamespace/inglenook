import Foundation

/// "Ask AI to build it" for chores (Michael, 26 Dec 2026): "Pip feeds the cat every day and tidies his
/// room on Saturdays" becomes repeating reminders in Pip's list. It only adds.
public struct ChoresBuild: Sendable, Hashable {
    public static let tool = "reminders.chores"
    public static let maxChores = 20

    public struct Chore: Sendable, Hashable {
        public var title: String
        public var repeats: ReminderRepeat
        /// The first day, or the first time when `hasTime`.
        public var first: Date
        public var hasTime: Bool
        public var stars: Int

        public var draft: ReminderDraft { ReminderDraft(title: title, due: first, dueHasTime: hasTime, repeats: repeats) }
    }

    public var person: String
    public var chores: [Chore]
    public var leftOut: Int

    public enum Problem: Error, Equatable, Sendable {
        case noPerson(String), nothing

        /// What went wrong, to follow "The brain".
        public var reason: String {
            switch self {
            case .noPerson(let who): "named someone who isn't in People: \(ProposalSentence.clean(who))"
            case .nothing: "left out the chores"
            }
        }
    }

    /// Reads a proposal: `person`, and `text` with one chore on each line, such as
    /// "Tidy bedroom | weekly | 2027-01-02 | 2 stars".
    /// - Parameter people: the names on calendars and lists, for someone with no profile.
    public init(from arguments: [String: String], profiles: ProfileBook, people: [String], now: Date, calendar: Calendar) throws {
        let who = ProfileText.oneLine(arguments["person"] ?? "")
        // The name on the list comes first: that is the one To do shows chores by.
        let resolved = profiles.resolve(who)?.name ?? who
        guard let person = people.first(where: { ProfileText.folded($0) == ProfileText.folded(resolved) })
                ?? profiles.resolve(who)?.name else { throw Problem.noPerson(who) }
        self.person = person
        var found: [Chore] = []
        for line in (arguments["text"] ?? "").split(whereSeparator: \.isNewline).map(String.init) {
            for chore in Self.read(line, now: now, calendar: calendar)
            where !found.contains(where: { Self.same($0.title, chore.title) && $0.repeats == chore.repeats && $0.first == chore.first }) {
                found.append(chore)
            }
        }
        guard !found.isEmpty else { throw Problem.nothing }
        chores = Array(found.prefix(Self.maxChores))
        leftOut = found.count - chores.count
    }

    static func same(_ a: String, _ b: String) -> Bool { ProfileText.folded(a) == ProfileText.folded(b) }

    /// The chores not already in this person's open reminders.
    public func adding(to open: [FamilyReminder]) -> [Chore] {
        let theirs = open.filter { $0.person.map { Self.same($0, person) } ?? false && !$0.isDone }
        return chores.filter { chore in
            !theirs.contains { Self.same($0.title, chore.title) && $0.repeats == chore.repeats
                && (chore.repeats != .weekly || $0.due.map { Self.weekday($0) == Self.weekday(chore.first) } ?? true) }
        }
    }

    private static func weekday(_ date: Date) -> Int { Calendar.current.component(.weekday, from: date) }

    /// One line. The title comes first and the rest may be in any order. A line for several days of
    /// the week is one chore for each, since Reminders is asked for one day at a time.
    static func read(_ line: String, now: Date, calendar: Calendar) -> [Chore] {
        var parts = line.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        guard !parts.isEmpty else { return [] }
        let title = ReminderDraft(title: parts.removeFirst().replacingOccurrences(of: #"^(?:[-•*]|\d{1,2}[.)])\s+"#, with: "", options: .regularExpression)).cleanTitle
        guard title.contains(where: \.isLetter) else { return [] }
        let today = calendar.startOfDay(for: now)
        var repeats: ReminderRepeat?
        var days: [Int] = []
        var day: Date?
        var time: (Int, Int)?
        var stars = 1
        for part in parts {
            let text = part.lowercased()
            let named = Self.weekdays(in: text)
            if let match = text.range(of: #"\b\d{4}-\d{2}-\d{2}\b"#, options: .regularExpression) {
                let numbers = text[match].split(separator: "-").compactMap { Int($0) }
                day = calendar.date(from: DateComponents(year: numbers[0], month: numbers[1], day: numbers[2]))
            }
            if !named.isEmpty { days = named }
            if let kind = Self.repeats(text) {
                repeats = kind
            } else if text.contains("star") || Int(text) != nil {
                stars = min(max(Int(text.filter(\.isNumber)) ?? 1, 1), StarBook.maxStarsPerChore)
            }
            if let match = text.range(of: #"\b([01]?\d|2[0-3]):[0-5]\d\b"#, options: .regularExpression) {
                let numbers = text[match].split(separator: ":").compactMap { Int($0) }
                time = (numbers[0], numbers[1])
            }
        }
        func at(_ day: Date) -> Date {
            guard let time else { return day }
            return calendar.date(bySettingHour: time.0, minute: time.1, second: 0, of: day) ?? day
        }
        guard days.isEmpty else {
            // From the first such day on or after the one given, or today.
            let start = max(day ?? today, today)
            let ahead = calendar.component(.weekday, from: start)
            let kind = repeats == .fortnightly ? ReminderRepeat.fortnightly : .weekly
            return days.compactMap { target in
                calendar.date(byAdding: .day, value: (target - ahead + 7) % 7, to: start).map {
                    Chore(title: title, repeats: kind, first: at($0), hasTime: time != nil, stars: stars)
                }
            }.sorted { $0.first < $1.first }
        }
        let kind = repeats ?? .never
        return [Chore(title: title, repeats: kind, first: at(Self.next(day ?? today, kind, from: today, calendar)), hasTime: time != nil, stars: stars)]
    }

    /// The first day from today on that keeps the pattern of a first day already gone.
    private static func next(_ day: Date, _ repeats: ReminderRepeat, from today: Date, _ calendar: Calendar) -> Date {
        guard day < today else { return day }
        let step: (Calendar.Component, Int)? = switch repeats {
        case .weekly: (.day, 7)
        case .fortnightly: (.day, 14)
        case .monthly: (.month, 1)
        case .quarterly: (.month, 3)
        case .yearly: (.year, 1)
        case .never, .daily, .other: nil
        }
        guard let step else { return today }
        for count in 1...600 {
            if let date = calendar.date(byAdding: step.0, value: step.1 * count, to: day), date >= today { return date }
        }
        return today
    }

    private static func repeats(_ text: String) -> ReminderRepeat? {
        if text.contains("fortnight") || text.contains("2 weeks") || text.contains("two weeks") { return .fortnightly }
        if text.contains("daily") || text.contains("every day") || text.contains("each day") { return .daily }
        if text.contains("weekly") || text.contains("every week") || text.contains("each week") { return .weekly }
        if text.contains("quarter") || text.contains("3 months") { return .quarterly }
        if text.contains("month") { return .monthly }
        if text.contains("year") { return .yearly }
        if text.contains("once") || text.contains("never") { return .never }
        return nil
    }

    private static func weekdays(in text: String) -> [Int] {
        if text.contains("weekdays") || text.contains("school day")
            || text.range(of: #"\bmon(?:day)?\s*(?:to|-)\s*fri(?:day)?\b"#, options: .regularExpression) != nil { return [2, 3, 4, 5, 6] }
        if text.contains("weekend") { return [7, 1] }
        let names = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]
        return names.enumerated().compactMap { index, name in
            text.range(of: "\\b\(name)(?:s|rs|sday|nesday|rsday|urday|day)?s?\\b", options: .regularExpression) == nil ? nil : index + 1
        }
    }

    /// "every Saturday", "every day at 07:30", "once, today".
    public static func when(_ chore: Chore, now: Date, calendar: Calendar) -> String {
        let day = Bills.text(chore.first, "EEEE", calendar)
        let date = calendar.isDate(chore.first, inSameDayAs: now) ? "today" : Bills.text(chore.first, "EEEE d MMMM", calendar)
        let time = chore.hasTime ? " at \(Bills.text(chore.first, "HH:mm", calendar))" : ""
        let pattern = switch chore.repeats {
        case .daily: "every day"
        case .weekly: "every \(day)"
        case .fortnightly: "every 2 weeks from \(date)"
        case .monthly: "every month from \(date)"
        case .quarterly: "every 3 months from \(date)"
        case .yearly: "every year from \(date)"
        case .never, .other: "once, \(date)"
        }
        return pattern + time
    }

    /// The card: "Give Pip 2 chores. Feed the cat: every day. Tidy his room: every Saturday, 2 stars".
    public func sentence(now: Date, calendar: Calendar) -> String {
        let lines = chores.map { chore in
            "\(ProposalSentence.clean(chore.title)): \(Self.when(chore, now: now, calendar: calendar))"
                + (chore.stars > 1 ? ", \(chore.stars) stars" : "")
        }
        let count = chores.count == 1 ? "a chore" : "\(chores.count) chores"
        return (["Give \(ProposalSentence.clean(person)) \(count)"] + lines
            + (leftOut > 0 ? ["\(leftOut) more were left out: add those afterwards"] : [])).joined(separator: ". ")
    }
}
