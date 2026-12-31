import Foundation

// The sentence at the top of Home (30 Dec 2026): the most important thing next, in plain words. "Leave by 08:20 for
// Ella's school", "Percy's swimming at 16:00", "Tomorrow starts with the dentist". Read live and kept nowhere, by plain
// code with no brain (rule 12).

public struct HomeHeadline: Sendable, Equatable {
    public let title: String
    /// A second line of its own, such as "Percy at 09:10. Leave by 08:45." Nil by day, when the weather has the line.
    public let line: String?
    /// The event it is about, for a tap to open. Nil when it is about none.
    public let eventID: String?
    /// The day it is about, where that isn't today.
    public let day: Date?

    init(_ title: String, line: String? = nil, eventID: String? = nil, day: Date? = nil) {
        self.title = title
        self.line = line
        self.eventID = eventID
        self.day = day
    }

    /// - Parameters:
    ///   - events: what Home holds for the week, or nil where the calendar can't be read: not read is not free.
    ///   - leaveBy: when to leave for an event, by its id, where it is known.
    ///   - me: whose Home it is, so their own events don't carry their name.
    ///   - time: how a time is written, so the device's 12 or 24 hour setting decides.
    public init(moment: HomeMoment, events: [FamilyEvent]?, leaveBy: [String: Date] = [:], me: String? = nil, now: Date, calendar: Calendar,
                time: (Date) -> String) {
        guard let events else {
            self.init(Self.greeting(moment, now: now, calendar: calendar))
            return
        }
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let isSmallHours = moment == .quiet && HomeMoment.minutes(now, calendar) < HomeMoment.morningFrom
        let onToday = WeekStrip.events(events, on: today, calendar: calendar)
        if moment != .quiet {
            let coming = Self.next(onToday, leaveBy: leaveBy, me: me, now: now, time: time)
            if let next = coming ?? Self.onNow(onToday, until: Self.midday(tomorrow), me: me, now: now, time: time) {
                self = next
                return
            }
        } else if let late = Self.onNow(onToday.filter { isSmallHours || $0.end > tomorrow },
                                        until: (isSmallHours ? today : tomorrow).addingTimeInterval(Double(HomeMoment.morningFrom) * 60),
                                        me: me, now: now, time: time) {
            // Once it is quiet it is about tomorrow, but for what runs on over midnight.
            self = late
            return
        }
        guard moment != .day else {
            self = Self.quietDay(onToday, until: Self.midday(tomorrow))
            return
        }
        let day = isSmallHours ? today : tomorrow
        self = Self.start(of: day, named: isSmallHours ? "Today" : "Tomorrow", events: WeekStrip.events(events, on: day, calendar: calendar),
                          leaveBy: leaveBy, isNight: moment == .quiet, time: time)
    }

    /// Something still going after this goes on all day, whatever its times say: a week away isn't "until 17:00".
    private static func midday(_ day: Date) -> Date { day.addingTimeInterval(12 * 3_600) }

    /// Whichever has to be acted on first: leaving for one thing can come before another starts.
    private static func next(_ today: [FamilyEvent], leaveBy: [String: Date], me: String?, now: Date, time: (Date) -> String) -> HomeHeadline? {
        let timed = today.filter { !$0.isAllDay && $0.takesTime }
        func acts(_ event: FamilyEvent) -> Date { leaveBy[event.id].map { max($0, now) } ?? event.start }
        let coming = timed.filter { $0.start > now }.min { (acts($0), $0.start, $0.id) < (acts($1), $1.start, $1.id) }
        guard let coming else { return nil }
        let what = subject(coming, me: me)
        guard let leave = leaveBy[coming.id] else { return HomeHeadline("\(capitalised(what)) at \(time(coming.start))", eventID: coming.id) }
        return HomeHeadline(leave > now ? "Leave by \(time(leave)) for \(what)" : "Time to go to \(what)", eventID: coming.id)
    }

    /// What is on now, whichever day it began on, and ends first: "Swimming until 00:30".
    private static func onNow(_ today: [FamilyEvent], until last: Date, me: String?, now: Date, time: (Date) -> String) -> HomeHeadline? {
        let on = today.filter { !$0.isAllDay && $0.takesTime && $0.start <= now && $0.end > now && $0.end <= last }
        guard let first = on.min(by: { ($0.end, $0.id) < ($1.end, $1.id) }) else { return nil }
        return HomeHeadline("\(capitalised(subject(first, me: me))) until \(time(first.end))", eventID: first.id)
    }

    /// With nothing more at a set time.
    private static func quietDay(_ today: [FamilyEvent], until last: Date) -> HomeHeadline {
        let on = today.filter(\.takesTime)
        let all = on.filter { $0.isAllDay || $0.end > last }
        guard let first = all.first else { return HomeHeadline(on.isEmpty ? "Nothing on today" : "That's today done") }
        if all.count == 1, let job = bins(first.title) {
            return HomeHeadline("Just the \(job)\(on.count == 1 ? "" : " left") today", eventID: first.id)
        }
        return HomeHeadline(EventRowStyle.shortTitle(first.title), eventID: first.id)
    }

    /// "Recycling goes out" is a job and not what the day is, so it is said as "Just the recycling today".
    private static func bins(_ title: String) -> String? {
        let words = Set(EventNeeds.words(title))
        if words.contains("recycling") { return "recycling" }
        if words.contains("rubbish") { return "rubbish" }
        return words.contains("bins") || words.contains("bin") ? "bins" : nil
    }

    /// How a day starts, for the evening before and the small hours.
    private static func start(of day: Date, named name: String, events: [FamilyEvent], leaveBy: [String: Date], isNight: Bool,
                              time: (Date) -> String) -> HomeHeadline {
        let on = events.filter(\.takesTime)
        guard let first = on.filter({ !$0.isAllDay && $0.start >= day }).min(by: { ($0.start, $0.id) < ($1.start, $1.id) }) else {
            // What only runs on from the night before isn't what the day is.
            guard let all = on.first(where: { $0.isAllDay || $0.end > midday(day) }) else {
                return HomeHeadline("Nothing on \(name.lowercased())", line: isNight ? "Sleep well." : nil, day: day)
            }
            return HomeHeadline("\(name): \(EventRowStyle.shortTitle(all.title))", eventID: all.id, day: day)
        }
        let who = first.people.isEmpty ? "At \(time(first.start))." : "\(EventRowStyle.list(first.people)) at \(time(first.start))."
        let leave = leaveBy[first.id].map { " Leave by \(time($0))." } ?? ""
        return HomeHeadline("\(name) starts with \(withArticle(first.title))", line: who + leave, eventID: first.id, day: day)
    }

    private static func greeting(_ moment: HomeMoment, now: Date, calendar: Calendar) -> String {
        switch moment {
        case .day: calendar.component(.hour, from: now) < 12 ? "Good morning" : "Good afternoon"
        case .evening: "Good evening"
        case .quiet: "Everything can wait until morning"
        }
    }

    // MARK: An event in a sentence

    /// "Ella's school", "Swimming", "Percy's party": whose it is where that is one other person and the title doesn't
    /// say so already.
    static func subject(_ event: FamilyEvent, me: String?) -> String {
        let title = EventRowStyle.shortTitle(event.title)
        guard event.people.count == 1, let who = event.people.first, who != me,
              !EventNeeds.words(event.title).contains(where: { EventNeeds.words(who).contains($0) }) else { return inSentence(title) }
        return "\(who)'s \(inSentence(title))"
    }

    /// The words events are usually made of, which lose their capital in a sentence. Any other keeps it, since it may be a name.
    private static let plainWords: Set<String> = [
        "school", "nursery", "preschool", "playgroup", "college", "work", "swimming", "swim", "dentist", "doctor", "doctors", "vet", "optician", "opticians",
        "physio", "hospital", "haircut", "hairdresser", "football", "rugby", "netball", "hockey", "tennis", "cricket", "gymnastics", "gym", "ballet",
        "dance", "dancing", "drama", "piano", "guitar", "violin", "singing", "choir", "band", "chess", "karate", "judo", "yoga", "running", "run", "walk",
        "park", "breakfast", "lunch", "tea", "dinner", "supper", "drinks", "coffee", "party", "birthday", "assembly", "sports", "homework", "tutor", "tutoring",
        "lesson", "class", "club", "practice", "training", "match", "rehearsal", "meeting", "interview", "appointment", "film", "cinema", "concert", "play"
    ]
    /// Someone you go to see, or somewhere there is one of: "the dentist".
    private static let takesThe: Set<String> = ["dentist", "doctor", "vet", "optician", "hairdresser", "physio", "cinema", "gym"]

    private static func firstWord(_ title: String) -> String { EventNeeds.words(title).first ?? "" }

    static func inSentence(_ title: String) -> String {
        plainWords.contains(firstWord(title)) ? title.prefix(1).lowercased() + title.dropFirst() : title
    }

    private static func withArticle(_ title: String) -> String {
        let short = EventRowStyle.shortTitle(title)
        return (EventNeeds.words(short).count == 1 && takesThe.contains(firstWord(short)) ? "the " : "") + inSentence(short)
    }

    private static func capitalised(_ words: String) -> String { words.prefix(1).uppercased() + words.dropFirst() }
}
