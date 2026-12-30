import Foundation

/// The day said in under a minute, for a morning with no hands free: the weather if it is on, who is where, what to
/// bring, when to leave and one line about dinner. Plain code (rule 12), from what is read live, and with nothing in it
/// that the whole room may not hear: it is given the events other people may see (`Vault.eventsForOthers`).
public enum MorningTalk {
    /// About 50 seconds, at the 150 words a minute a voice reads.
    public static let mostWords = 125
    static let mostPeople = 5
    static let mostEach = 2

    /// The parts, in the order they are said.
    ///
    /// Trouble on the way is said just before when to leave, since it is why (`WayNews`). It has sources of its own,
    /// each off by default. News would go straight after the weather. It isn't built: it needs a new channel (rule 1),
    /// which waits for Michael's decision.
    public enum Part: String, CaseIterable, Sendable {
        case hello, weather, people, bring, way, leave, dinner
    }

    /// What the day is made from. Everything but the events may be missing, and then isn't mentioned.
    public struct Day: Sendable {
        public var events: [FamilyEvent]
        /// The family in their own order, so each is said in turn.
        public var people: [String]
        public var facts: [MemoryItem]
        public var weather: WeatherDay?
        /// Leave-by times by event id.
        public var leaveBy: [String: Date]
        /// Trouble on the way to today's events, a line for each (`WayNews.morning`). Empty when there is none.
        public var way: [String]
        public var dinner: String?

        public init(events: [FamilyEvent], people: [String] = [], facts: [MemoryItem] = [], weather: WeatherDay? = nil,
                    leaveBy: [String: Date] = [:], way: [String] = [], dinner: String? = nil) {
            self.events = events
            self.people = people
            self.facts = facts
            self.weather = weather
            self.leaveBy = leaveBy
            self.way = way
            self.dinner = dinner
        }
    }

    public static func words(_ day: Day, now: Date, calendar: Calendar) -> String {
        let start = calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? now
        // What is over isn't news.
        let ahead = day.events.filter { $0.takesTime && $0.start < end && $0.end > now }
            .sorted { ($0.isAllDay ? 0 : 1, $0.start, $0.id) < ($1.isAllDay ? 0 : 1, $1.start, $1.id) }
        var parts: [Part: [String]] = [:]
        parts[.hello] = ["Good morning. It's \(NudgeBuilder.dayName(now, calendar))."]
        parts[.weather] = day.weather.map { [weather($0)] }
        parts[.people] = ahead.isEmpty ? ["Nothing on today."] : people(ahead, order: day.people, from: start, to: end, calendar)
        parts[.bring] = bring(ahead, day, now: now, calendar)
        parts[.way] = Array(day.way.prefix(2))
        parts[.leave] = leave(ahead, day.leaveBy, now: now, calendar)
        if let dinner = day.dinner.map(BriefingBuilder.short), !dinner.isEmpty { parts[.dinner] = ["\(dinner) for dinner."] }

        // Too long for a minute: who is where gives way first, since the rest is what can't wait.
        while count(parts) > mostWords, let lines = parts[.people], lines.count > 1 {
            let left = lines.last?.hasPrefix("And there's more") == true ? Array(lines.dropLast(2)) : Array(lines.dropLast())
            parts[.people] = left + ["And there's more on Home."]
            if left.count <= 1 { break }
        }
        return Part.allCases.flatMap { parts[$0] ?? [] }.joined(separator: " ")
    }

    static func count(_ parts: [Part: [String]]) -> Int {
        parts.values.joined().reduce(0) { $0 + $1.split(separator: " ").count }
    }

    private static func weather(_ day: WeatherDay) -> String {
        "\(day.words), \(day.high) degrees at most" + (day.rainChance >= 30 ? ", and a \(day.rainChance)% chance of rain." : ".")
    }

    /// "Ella has Ballet at 16:00 at Church hall." One sentence each, then what is everyone's.
    private static func people(_ events: [FamilyEvent], order: [String], from start: Date, to end: Date, _ calendar: Calendar) -> [String] {
        var names = order.filter { name in events.contains { $0.isFor(name) } }
        for name in events.flatMap(\.people) where !names.contains(name) { names.append(name) }
        var lines = names.prefix(mostPeople).map { name -> String in
            let theirs = events.filter { $0.isFor(name) }
            return "\(name) has \(list(theirs, from: start, to: end, calendar))."
        }
        let everyone = events.filter(\.people.isEmpty)
        if !everyone.isEmpty { lines.append("\(names.isEmpty ? "There's" : "For everyone, there's") \(list(everyone, from: start, to: end, calendar)).") }
        return lines
    }

    private static func list(_ events: [FamilyEvent], from start: Date, to end: Date, _ calendar: Calendar) -> String {
        var said = events.prefix(mostEach).map { event -> String in
            var words = BriefingBuilder.short(event.title)
            switch EventDayTime.between(start, end, for: event) {
            case .allDay: words += " all day"
            case .until(let time): words += " until \(BriefingBuilder.time(time, calendar))"
            case .from(let time): words += " from \(BriefingBuilder.time(time, calendar))"
            case .within(let time, _): words += " at \(BriefingBuilder.time(time, calendar))"
            }
            let place = (event.location ?? "").split(whereSeparator: { $0.isNewline || $0 == "," }).first.map(String.init)?
                .trimmingCharacters(in: .whitespaces) ?? ""
            if !place.isEmpty, place.count <= 40, !SameEvent.tidied(event.title).contains(SameEvent.tidied(place)) { words += ", \(place)" }
            return words
        }
        if events.count > mostEach { said.append("\(events.count - mostEach) more") }
        return said.count < 2 ? said.joined() : said.dropLast().joined(separator: ", then ") + ", then " + (said.last ?? "")
    }

    private static func bring(_ events: [FamilyEvent], _ day: Day, now: Date, _ calendar: Calendar) -> [String]? {
        let needs = EventNeeds.needs(on: now, events: events, facts: day.facts, people: day.people, calendar: calendar)
        let lines = needs.prefix(2).map { "Ready for \(BriefingBuilder.short($0.title)): \(Recipients.list(EventNeeds.few($0.items)))." }
        return lines.isEmpty ? nil : lines
    }

    /// The first one still to come: one time is what a morning needs.
    private static func leave(_ events: [FamilyEvent], _ times: [String: Date], now: Date, _ calendar: Calendar) -> [String]? {
        let next = events.compactMap { event in times[event.id].map { (event: event, at: $0) } }.filter { $0.at > now }.min { $0.at < $1.at }
        if let next { return ["\(LeaveByPlanner.label(next.at, calendar: calendar)) for \(BriefingBuilder.short(next.event.title))."] }
        guard let first = events.compactMap({ event in event.beThereBy(calendar: calendar).map { (event: event, at: $0) } }).filter({ $0.at > now })
            .min(by: { $0.at < $1.at }) else { return nil }
        return ["Be there by \(BriefingBuilder.time(first.at, calendar)) for \(BriefingBuilder.short(first.event.title))."]
    }
}
