import Foundation

/// The short line at the top of Today that says what matters on the day on show: "3 things on",
/// "Piano lesson and Vet clash at 16:30", "2 to-dos overdue". Each part opens what it names.
/// Plain code, no brain (rule 12), worked out each time from what was read live: nothing is kept
/// (rule 6).
///
/// The numbers are always the day on show. Today also says what is overdue, since that is about
/// now; a day to come says what is due on it instead. A day that has passed says nothing: there
/// is nothing left to act on.
public enum TodaySummary {
    /// What a part opens.
    public enum Target: Sendable, Hashable {
        /// The day's events, in the list below.
        case events
        /// One event, to read: the earlier of a clash.
        case event(id: String)
        /// To do, at what is overdue.
        case overdue
        /// The day's own to-dos, in the list below.
        case due
        /// The week of meals.
        case meals
        /// Bills and renewals.
        case bills
    }

    public struct Part: Sendable, Hashable, Identifiable {
        public let text: String
        public let target: Target
        /// True for a clash or something overdue: what is waiting for you, in ember beside its words.
        public let needsYou: Bool
        public var id: String { text }

        public init(text: String, target: Target, needsYou: Bool = false) {
            self.text = text
            self.target = target
            self.needsYou = needsYou
        }
    }

    /// A title longer than this is not named in the clash part: the person's name says it instead.
    public static let longestTitle = 24

    /// The parts for one day, in the order they are said. Empty when there is nothing to say, and
    /// then the line is not shown at all.
    /// - Parameter time: how a time is written, so the device's 12 or 24 hour setting decides.
    /// - Parameter needs: what the day's events need packing (`EventNeeds`).
    /// - Parameter dinner: what is planned for the evening.
    /// - Parameter bills: what is inside its notice, said on today only. No amounts.
    public static func parts(day: Date, now: Date, events: [FamilyEvent], clashes: [Clash],
                             reminders: [FamilyReminder], needs: [EventNeed] = [], dinner: String? = nil, bills: [DueLine] = [],
                             calendar: Calendar, time: (Date) -> String) -> [Part] {
        let relative = WeekStrip.relative(day, now: now, calendar: calendar)
        guard relative != .earlier, relative != .yesterday else { return [] }
        let onDay = WeekStrip.events(events, on: day, calendar: calendar)
        var parts: [Part] = []

        if !onDay.isEmpty {
            parts.append(Part(text: onDay.count == 1 ? "1 thing on" : "\(onDay.count) things on", target: .events))
        }

        let ids = Set(onDay.map(\.id))
        let dayClashes = clashes
            .filter { ids.contains($0.first.id) && ids.contains($0.second.id) }
            .sorted { (overlap($0), $0.id) < (overlap($1), $1.id) }
        if let first = dayClashes.first {
            parts.append(Part(text: clashText(first, count: dayClashes.count, time: time),
                              target: .event(id: first.first.id), needsYou: true))
        }

        if relative == .today {
            let overdue = ToDoBoardBuilder.build(now: now, reminders: reminders, calendar: calendar).overdueCount
            if overdue > 0 {
                parts.append(Part(text: overdue == 1 ? "1 to-do overdue" : "\(overdue) to-dos overdue",
                                  target: .overdue, needsYou: true))
            }
        } else {
            let due = WeekStrip.reminders(reminders, on: day, calendar: calendar).count
            if due > 0 {
                parts.append(Part(text: due == 1 ? "1 to-do due" : "\(due) to-dos due", target: .due))
            }
        }
        if let first = needs.first {
            // One event's things, the first few of a long list; more than one event, how many, since the line stays short.
            parts.append(needs.count == 1
                ? Part(text: "Pack \(Recipients.list(EventNeeds.few(first.items))) for \(shortTitle(first.title) ?? "it")", target: .event(id: first.id))
                : Part(text: "\(needs.count) events need packing for", target: .events))
        }
        if let dinner, let title = shortTitle(dinner) {
            parts.append(Part(text: "\(title) for dinner", target: .meals))
        }
        if relative == .today, let first = bills.first {
            parts.append(Part(text: bills.count == 1 ? first.text : "\(bills.count) bills or renewals coming up", target: .bills))
        }
        return parts
    }

    /// All the parts as one sentence each, for VoiceOver and for a preview: "3 things on. 2 to-dos overdue."
    public static func sentence(_ parts: [Part]) -> String {
        parts.map { "\($0.text)." }.joined(separator: " ")
    }

    /// When two events start to overlap: the later start.
    static func overlap(_ clash: Clash) -> Date { max(clash.first.start, clash.second.start) }

    /// "Piano lesson and Vet clash at 16:30", "Ella has a clash at 16:30" when a title is too long
    /// to name, or "2 clashes, the first at 16:30".
    static func clashText(_ clash: Clash, count: Int, time: (Date) -> String) -> String {
        let at = time(overlap(clash))
        guard count == 1 else { return "\(count) clashes, the first at \(at)" }
        if let first = shortTitle(clash.first.title), let second = shortTitle(clash.second.title) {
            return "\(first) and \(second) clash at \(at)"
        }
        return "\(EventRowStyle.name(for: clash.person)) has a clash at \(at)"
    }

    /// A title as a few words: up to its first comma or colon ("Vet, Percy's rabbit's check" is
    /// "Vet"). Nil when it is still too long to read in a line.
    static func shortTitle(_ title: String) -> String? {
        let head = title.split(whereSeparator: { $0 == "," || $0 == ":" || $0.isNewline }).first.map(String.init) ?? title
        let words = head.trimmingCharacters(in: .whitespaces)
        guard !words.isEmpty, words.count <= longestTitle else { return nil }
        return words
    }
}
