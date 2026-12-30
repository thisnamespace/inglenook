import Foundation

// "Can you fix my calendar? There's lots of clashes and duplicate calendars" (Michael, 30 Dec 2026). A brain
// is shown a week of events and no calendar's name, so it could only say it saw nothing. Inglenook can see
// all of it, so plain code answers: which calendars hold the same events, what is in one calendar twice and
// what overlaps, over the next three months, and what to do about each. No brain is asked and nothing is
// sent. Read live, held for the one turn, and nothing kept (rule 6).

/// A question about what is wrong with the calendar. Taken only when every word of it is understood, as
/// `DiaryQuestion` is, so "fix the dentist in my calendar" goes on to the brain.
public struct CalendarCheckQuestion: Sendable, Equatable {
    /// Only what overlaps was asked about: "any clashes?".
    public var onlyClashes: Bool
    /// The days it names. Nil for the next three months.
    public var days: DateInterval?
    /// Whose, in the family's own spelling.
    public var person: String?

    public init(onlyClashes: Bool = false, days: DateInterval? = nil, person: String? = nil) {
        self.onlyClashes = onlyClashes
        self.days = days
        self.person = person
    }

    public static let months = 3

    private static func set(_ words: String) -> Set<String> { Set(words.split(separator: " ").map(String.init)) }

    private static let calendars = set("calendar calendars diary diaries schedule schedules")
    private static let entries = set("event events entry entries appointment appointments everything")
    private static let clashing = set("clash clashes clashing conflict conflicts conflicting overlap overlaps overlapping")
    private static let doubled = set("twice duplicate duplicates duplicated duplication doubled doubles doubling")
    /// These say it only with a calendar in the question: "two copies" alone could be of anything.
    private static let maybeDoubled = set("copy copies same double")
    private static let tidying = set("fix fixed fixing tidy tidied tidying clean cleaned cleaning sort sorted sorting declutter organise organize mess messy muddle muddled wrong")
    /// Words that may sit round those without changing what is asked.
    private static let small = set("""
        a an the my our your this that these those it its is are was were be been am do does did have has had having got get getting keep keeps \
        seem seems look looks looking see seeing seen show shows showing appear appears there here s m re ve ll t d don isn aren doesn why what whats \
        how where when who which can could would should will you i we me us they please help need needs want wants to with and or but so of in on for from at \
        as all any anything some something nothing lots lot loads load many much too very really full every up out off again still now today ok okay hi hey hello \
        think sure also just about if going things thing get rid remove delete find check quite bit problem problems issue issues booked booking bookings \
        different several more than one two three once time times next few coming
        """)

    /// - Parameter people: the family's names, and what else each is called.
    public static func read(_ text: String, people: [String: [String]] = [:], now: Date, calendar: Calendar) -> CalendarCheckQuestion? {
        guard text.count <= 300 else { return nil }
        var line = " " + split(text).joined(separator: " ") + " "
        var person: String?
        for (name, called) in people.sorted(by: { $0.key < $1.key }) {
            for form in ([name] + called).sorted(by: { $0.count > $1.count }) {
                let spoken = " " + split(form).joined(separator: " ") + " "
                guard spoken.count > 2, line.contains(spoken) else { continue }
                guard person == nil || person == name else { return nil }
                person = name
                line = line.replacingOccurrences(of: spoken, with: " ")
            }
        }
        let words = line.split(separator: " ").map(String.init)
        let known = calendars.union(entries).union(clashing).union(doubled).union(maybeDoubled).union(tidying).union(small)
            .union(DiaryQuestion.dayWords)
        guard !words.isEmpty, words.allSatisfy({ known.contains($0) || DiaryQuestion.isDayNumber($0) }) else { return nil }
        func has(_ these: Set<String>) -> Bool { words.contains { these.contains($0) } }

        let aboutCalendar = has(calendars)
        // "Am I double booked?" is a clash. "Everything is doubled" isn't.
        let clashes = has(clashing) || (words.contains("double") && !Set(words).isDisjoint(with: ["booked", "booking", "bookings"]))
        let copies = has(doubled) && (aboutCalendar || has(entries))
            || !clashes && has(maybeDoubled) && (aboutCalendar || words.contains("events") || words.contains("event"))
        let tidies = has(tidying) && aboutCalendar
        guard clashes || copies || tidies else { return nil }

        let named = AskDates.ranges(in: line, now: now, calendar: calendar)
        guard named.count <= 1, named.first.map({ $0.end > now }) ?? true else { return nil }
        return CalendarCheckQuestion(onlyClashes: clashes && !copies && !tidies, days: named.first, person: person)
    }

    private static func split(_ text: String) -> [String] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// The days to look at.
    public func span(now: Date, calendar: Calendar) -> DateInterval {
        if let days { return days }
        let start = calendar.startOfDay(for: now)
        return DateInterval(start: start, end: calendar.date(byAdding: .month, value: Self.months, to: start) ?? start)
    }
}

/// What a look through the calendar found.
public struct CalendarCheck: Sendable, Equatable {
    /// A calendar, named so that two called the same can be told apart.
    public struct Named: Sendable, Hashable {
        public var id: String
        public var title: String
    }

    /// Two calendars that hold the same events, and which of them to hide.
    public struct Doubled: Sendable, Equatable, Identifiable {
        public var hide: Named
        public var keep: Named
        /// How many events are in both, each day of a repeating one counted.
        public var shared: Int
        public var id: String { hide.id }
    }

    /// Two events of one person's that overlap, once however often they repeat.
    public struct Overlap: Sendable, Equatable, Identifiable {
        public var clash: Clash
        /// How many times they overlap in the days looked at.
        public var times: Int
        public var id: String { clash.id }
    }

    public var doubled: [Doubled] = []
    /// Spare copies of an event, beyond those in a doubled calendar, which Tidy can delete.
    public var extras = 0
    /// Calendars with nothing in them for a year either side, which Tidy can remove.
    public var unused = 0
    public var overlaps: [Overlap] = []
    /// What was looked at.
    public var events = 0
    public var calendars = 0
    /// No event with a time belongs to anyone, so none can be said to clash.
    public var nobodySet = false

    public init() {}

    /// Two calendars are the same when at least this many events, and this share of the smaller, are in both.
    static let enough = HolidayCalendars.minimumShared
    static let share = HolidayCalendars.minimumShare

    /// - Parameters:
    ///   - events: every event in the days asked about, each shown once with its copies (`SameEvent.merge`).
    ///   - calendars: the device's calendars, with their accounts.
    ///   - findings: what Tidy found, for the extras and the unused calendars.
    ///   - personTags: calendar identifier to person, from the vault.
    public static func look(_ question: CalendarCheckQuestion, events all: [FamilyEvent], calendars: [TidyCalendar], findings: TidyFindings,
                            personTags: [String: String], defaultCalendarID: String? = nil, now: Date, calendar: Calendar) -> CalendarCheck {
        let events = all.filter { $0.end > now }
        var check = CalendarCheck()
        check.events = events.count
        check.calendars = Set(events.flatMap { $0.inCalendars.map(\.calendarID) }).count
        check.nobodySet = events.contains { !$0.isAllDay && $0.takesTime } && !events.contains { !$0.isAllDay && !$0.people.isEmpty }
        check.overlaps = overlaps(in: events, person: question.person)
        check.doubled = doubled(events, calendars: calendars, personTags: personTags, defaultCalendarID: defaultCalendarID)
        let hidden = Set(check.doubled.map(\.hide.id))
        check.extras = findings.duplicates.reduce(0) { count, set in
            // Copies in a calendar about to be hidden are said already.
            count + max(0, ([set.kept] + set.extras).filter { !hidden.contains($0.calendarID) }.count - 1)
        }
        check.unused = findings.staleCalendars.count
        return check
    }

    /// Each pair of a person's events that overlap, the soonest first.
    static func overlaps(in events: [FamilyEvent], person: String?) -> [Overlap] {
        struct Pair: Hashable { let person: String, titles: Set<String> }
        var order: [Pair] = []
        var found: [Pair: Overlap] = [:]
        let clashes = ClashDetector.clashes(in: events).filter { person == nil || $0.person == person }
            .sorted { ($0.second.start, $0.person, $0.id) < ($1.second.start, $1.person, $1.id) }
        for clash in clashes {
            let pair = Pair(person: clash.person, titles: [SameEvent.tidied(clash.first.title), SameEvent.tidied(clash.second.title)])
            if found[pair] == nil { order.append(pair) }
            found[pair, default: Overlap(clash: clash, times: 0)].times += 1
        }
        return order.compactMap { found[$0] }
    }

    /// Calendars that hold much the same events. The one kept is never the one hidden for another. Two that
    /// belong to different people are each their own, however alike.
    static func doubled(_ events: [FamilyEvent], calendars: [TidyCalendar], personTags: [String: String],
                        defaultCalendarID: String?) -> [Doubled] {
        var held: [String: Int] = [:]
        var shared: [String: [String: Int]] = [:]
        for event in events {
            let ids = Set(event.inCalendars.map(\.calendarID))
            for id in ids {
                held[id, default: 0] += 1
                for other in ids where other != id { shared[id, default: [:]][other, default: 0] += 1 }
            }
        }
        let facts = Dictionary(calendars.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        func title(_ id: String) -> String {
            facts[id]?.title ?? events.flatMap(\.inCalendars).first(where: { $0.calendarID == id })?.calendarTitle ?? "A calendar"
        }
        func named(_ id: String) -> Named {
            let own = title(id)
            let isAlone = !shared.keys.contains { $0 != id && title($0) == own }
            let account = facts[id]?.accountTitle ?? ""
            return Named(id: id, title: isAlone || account.isEmpty ? own : "\(own) (\(account))")
        }
        // Worth keeping first: the one new events go in, then a person's own, one that can be changed, the fullest.
        func worth(_ id: String) -> (Int, Int, Int, Int) {
            (id == defaultCalendarID ? 0 : 1, personTags[id] == nil ? 1 : 0, facts[id]?.mayChangeContents == true ? 0 : 1, -(held[id] ?? 0))
        }
        let ordered = shared.keys.sorted { first, second in
            let (a, b) = (worth(first), worth(second))
            return a == b ? (title(first), first) < (title(second), second) : a < b
        }
        var result: [Doubled] = []
        var hidden = Set<String>()
        for keep in ordered where !hidden.contains(keep) {
            for hide in ordered where hide != keep && !hidden.contains(hide) && !result.contains(where: { $0.keep.id == hide }) {
                let both = shared[keep]?[hide] ?? 0
                let smaller = min(held[keep] ?? 0, held[hide] ?? 0)
                guard both >= enough, Double(both) >= share * Double(smaller) else { continue }
                if let theirs = personTags[hide], !theirs.isEmpty, theirs != personTags[keep] { continue }
                result.append(Doubled(hide: named(hide), keep: named(keep), shared: both))
                hidden.insert(hide)
            }
        }
        return result
    }

    public var isClear: Bool { doubled.isEmpty && extras == 0 && unused == 0 && overlaps.isEmpty }
}

/// The words for what a look through the calendar found, and what to do about it.
public enum CalendarCheckAnswer {
    static let most = 3

    /// - Parameter aloud: said, with nobody looking.
    public static func words(_ question: CalendarCheckQuestion, _ check: CalendarCheck, aloud: Bool = false, now: Date, calendar: Calendar) -> String {
        var lines: [String] = []
        if !question.onlyClashes { lines += doubled(check, aloud: aloud) }
        lines += overlaps(question, check, now: now, calendar: calendar)
        if !question.onlyClashes {
            if check.extras > 0 {
                let extra = check.extras == 1 ? "event is" : "events are"
                lines.append("\(check.extras) \(check.doubled.isEmpty ? "" : "other ")\(extra) in twice. Tidy can delete the spare copies, once you've picked them.")
            }
            if check.unused > 0 {
                let them = check.unused == 1 ? "it" : "them"
                lines.append("\(TidyRules.count(check.unused, "calendar has", "calendars have")) had nothing in \(them) for a year. Tidy can remove \(them).")
            }
        }
        // With nobody set, whether anything clashes can't be told, and that is said below.
        let nothing = question.onlyClashes ? check.overlaps.isEmpty && !check.nobodySet : check.isClear
        if nothing { lines.append(looked(question, check, now: now, calendar: calendar)) }
        // Asked only about clashes, and there is more to know.
        if question.onlyClashes, let first = check.doubled.first {
            lines.append("\(first.hide.title) and \(first.keep.title) hold the same events, though. Ask me to tidy your calendar and I'll help.")
        }
        if check.nobodySet {
            lines.append("I can only tell a clash once I know whose each calendar is, and none has a person yet.")
        }
        // Out loud the question comes last, so that a yes is for it.
        if aloud, !question.onlyClashes, !check.doubled.isEmpty { lines.append("Shall I hide \(check.doubled.count == 1 ? "one" : "the spares")?") }
        return lines.joined(separator: lines.count > 2 && !aloud ? "\n" : " ")
    }

    /// Said once they are: "Family (Google) is hidden in Inglenook."
    public static func hidden(_ titles: [String]) -> String {
        guard !titles.isEmpty else { return "Nothing was hidden." }
        let one = titles.count == 1
        return "Done. \(EventRowStyle.list(titles)) \(one ? "is" : "are") hidden in Inglenook. The Calendar app still shows \(one ? "it" : "them")."
    }

    /// "Two calendars hold the same 14 events: Family and Family (Google). Hide one?"
    private static func doubled(_ check: CalendarCheck, aloud: Bool) -> [String] {
        guard !check.doubled.isEmpty else { return [] }
        var lines = check.doubled.prefix(most).map { pair in
            "Two calendars hold the same \(pair.shared) events: \(pair.keep.title) and \(pair.hide.title)."
        }
        if check.doubled.count > most { lines.append("And \(check.doubled.count - most) more like that.") }
        let one = check.doubled.count == 1
        if !aloud { lines[lines.count - 1] += one ? " Hide one?" : " Hide the spares?" }
        return lines
    }

    /// "3 clashes, the first on Tuesday: Swimming and Football for Ella."
    private static func overlaps(_ question: CalendarCheckQuestion, _ check: CalendarCheck, now: Date, calendar: Calendar) -> [String] {
        guard let first = check.overlaps.first else { return [] }
        let day = DiaryAnswer.dayName(max(first.clash.second.start, now), now: now, calendar: calendar)
        let when = ["today", "tomorrow"].contains(day) ? day : "on \(day)"
        let what = "\(title(first.clash.first)) and \(title(first.clash.second)) for \(first.clash.person)"
        guard check.overlaps.count > 1 else {
            return ["One clash, \(when): \(what)" + (first.times > 1 ? ", and \(TidyRules.count(first.times - 1, "more time", "more times")) after that." : ".")]
        }
        return ["\(check.overlaps.count) clashes, the first \(when): \(what)."]
    }

    /// "Nothing overlaps and nothing is in twice. I looked at 212 events in 9 calendars, from today to Tuesday 30 March."
    private static func looked(_ question: CalendarCheckQuestion, _ check: CalendarCheck, now: Date, calendar: Calendar) -> String {
        let days = question.span(now: now, calendar: calendar)
        let first = DiaryAnswer.dayName(max(days.start, now), now: now, calendar: calendar)
        let last = DiaryAnswer.dayName(days.end.addingTimeInterval(-1), now: now, calendar: calendar)
        let when = first == last ? (["today", "tomorrow"].contains(first) ? first : "on \(first)") : "from \(first) to \(last)"
        let whose = question.person.map { " for \($0)" } ?? ""
        let found = question.onlyClashes ? "Nothing overlaps\(whose)."
            : check.nobodySet ? "Nothing is in twice." : "Nothing overlaps\(whose) and nothing is in twice."
        return "\(found) I looked at \(TidyRules.count(check.events, "event", "events")) in \(TidyRules.count(check.calendars, "calendar", "calendars")), \(when)."
    }

    /// One line, with no full stop of its own to end the sentence early.
    public static func title(_ event: FamilyEvent) -> String {
        let line = event.title.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        return line.isEmpty ? "Something with no title" : line
    }
}

extension HiddenCalendars {
    /// Hides a calendar the person chose to hide, in Inglenook only, though they once showed it again. False
    /// for one that can't be: itself, or in place of one that is hidden too.
    @discardableResult
    public mutating func hide(_ id: String, keeping keeper: String) -> Bool {
        guard id != keeper, hidden[keeper] == nil else { return false }
        // Any hidden in place of this one are now hidden in place of the one kept.
        for (other, kept) in hidden where kept == id { hidden[other] = keeper }
        hidden[id] = keeper
        shownAgain.remove(id)
        // They know: they tapped it.
        toTell.removeAll { $0 == id }
        return true
    }
}
