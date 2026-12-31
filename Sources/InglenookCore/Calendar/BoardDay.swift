import Foundation

/// The Board's layout as data: what is on now, what comes next, the rest of today and tomorrow
/// in time order for the whole family, and each person's next thing and open reminders.
/// Plain code, no brain (rule 12), worked out from what was read live (rule 6).
public struct BoardDay: Sendable, Equatable {
    /// One family member's strip: what they do next and what they still have to do.
    public struct Person: Sendable, Equatable, Identifiable {
        /// Nil for Everyone: untagged calendars and lists.
        public var name: String?
        /// Their first event still to come or still going, today or tomorrow.
        public var next: FamilyEvent?
        /// Open reminders, overdue and today's first, at most `BoardDay.remindersShown`.
        public var reminders: [FamilyReminder]
        /// How many more open reminders they have than are listed.
        public var moreReminders: Int

        public var id: String { name ?? "" }
    }

    public static let remindersShown = 4

    /// Timed events that have started and not ended.
    public var onNow: [FamilyEvent]
    /// The timed events that start next today: every one sharing the earliest start still to come.
    public var next: [FamilyEvent]
    /// Everything today that has not ended, all-day events first, then by start.
    public var today: [FamilyEvent]
    /// Today without what is on now, which On now says already.
    public var restOfToday: [FamilyEvent] {
        let said = Set(onNow.map(\.id))
        return today.filter { !said.contains($0.id) }
    }
    /// Everything tomorrow, all-day events first, then by start. An event that began today and
    /// runs into tomorrow is in `today` and here.
    public var tomorrow: [FamilyEvent]
    /// The family in the order given, each of them there with nothing on too, then Everyone if anything is for everyone.
    public var people: [Person]

    public var hasEvents: Bool { !today.isEmpty || !tomorrow.isEmpty }

    public static func build(now: Date, events: [FamilyEvent], reminders: [FamilyReminder], people: [String],
                             calendar: Calendar) -> BoardDay {
        let startOfToday = calendar.startOfDay(for: now)
        let startOfTomorrow = calendar.date(byAdding: .day, value: 1, to: startOfToday) ?? startOfToday
        let endOfTomorrow = calendar.date(byAdding: .day, value: 2, to: startOfToday) ?? startOfTomorrow
        func inOrder(_ list: [FamilyEvent]) -> [FamilyEvent] {
            list.sorted { a, b in
                if a.isAllDay != b.isAllDay { return a.isAllDay }
                if a.start != b.start { return a.start < b.start }
                return a.title < b.title
            }
        }
        let live = events.filter { $0.end > now && $0.start < endOfTomorrow }
        let today = inOrder(live.filter { $0.start < startOfTomorrow })
        // An event that runs into tomorrow is on both days, as it is on Today and the widget.
        let tomorrow = inOrder(live.filter { $0.end > startOfTomorrow })
        let timed = today.filter { !$0.isAllDay }
        let onNow = timed.filter { $0.start <= now }
        let coming = timed.filter { $0.start > now }
        let next = coming.filter { $0.start == coming.first?.start }

        let open = reminders.filter { !$0.isDone }
        func strip(_ name: String?, always: Bool = false) -> Person? {
            // A timed event before an all-day one: "next" is something to be at.
            let theirs = (today + tomorrow).filter { name.map($0.isFor) ?? $0.people.isEmpty }
            let nextEvent = theirs.first { !$0.isAllDay } ?? theirs.first
            let mine = open.filter { $0.person == name }.sorted { a, b in
                switch (a.due, b.due) {
                case let (x?, y?): x != y ? x < y : a.title < b.title
                case (_?, nil): true
                case (nil, _?): false
                case (nil, nil): a.title < b.title
                }
            }
            guard always || nextEvent != nil || !mine.isEmpty else { return nil }
            return Person(name: name, next: nextEvent, reminders: Array(mine.prefix(remindersShown)),
                          moreReminders: max(0, mine.count - remindersShown))
        }
        // Someone tagged on an event or a list but no longer among the family's people still shows.
        var names: [String] = people
        for extra in (live.flatMap(\.people) + open.compactMap(\.person)).sorted() where !names.contains(extra) {
            names.append(extra)
        }
        let family = Set(people)
        let strips = names.compactMap { strip($0, always: family.contains($0)) } + [strip(nil)].compactMap { $0 }
        return BoardDay(onNow: onNow, next: next, today: today, tomorrow: tomorrow, people: strips)
    }

    /// The line over what comes next: "Next, in 25 minutes", or "Next" when there is nothing to count down to.
    public static func nextHeading(_ next: [FamilyEvent], now: Date, calendar: Calendar) -> String {
        guard let first = next.first, let countdown = DayTimeline.countdown(first, now: now, calendar: calendar),
              countdown.hasPrefix("In ") else { return "Next" }
        return "Next, in " + countdown.dropFirst(3)
    }
}
