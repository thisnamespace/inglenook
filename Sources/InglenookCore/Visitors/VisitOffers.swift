import Foundation

// What plain code notices about people who visit, each an offer and never a guess acted on: an event whose
// title holds their name, a day they often come on, and something bought for them more than once. Events are
// read live and never kept: an answer is kept by the visitor and the day, and a usual day as the fact alone.

/// Whether a title names someone, as "Gran for lunch" does and "Lunch at Gran's" doesn't.
enum VisitMention {
    private struct Word {
        let folded: String
        let capital: Bool
        /// "Gran's".
        let possessive: Bool
    }

    /// Before a name, these say you are going to them or speaking to them, and not that they are coming.
    private static let going: Set<String> = ["at", "to", "call", "ring", "phone", "text", "email", "message", "visit", "visiting", "see",
                                             "seeing", "from", "by"]
    /// After "Gran's", these make it "Gran is".
    private static let coming: Set<String> = ["coming", "here", "visiting", "visit", "staying", "stay", "over", "arriving", "arrives", "popping"]
    /// A title about someone's day, and not about them coming.
    private static let occasions: Set<String> = ["birthday", "bday", "anniversary"]

    private static func words(_ text: String) -> [Word] {
        text.split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "'" && $0 != "\u{2019}" }).compactMap { raw in
            var word = raw.replacingOccurrences(of: "\u{2019}", with: "'").trimmingCharacters(in: CharacterSet(charactersIn: "'"))
            var possessive = false
            if word.lowercased().hasSuffix("'s") {
                word = String(word.dropLast(2))
                possessive = true
            }
            guard !word.isEmpty else { return nil }
            return Word(folded: ProfileText.folded(word), capital: word.first?.isUppercase == true, possessive: possessive)
        }
    }

    static func says(_ name: String, isComingIn title: String) -> Bool {
        let wanted = words(name).map(\.folded), said = words(title)
        guard !wanted.isEmpty, wanted.joined().count >= NameMask.shortestName, said.count >= wanted.count,
              !said.contains(where: { occasions.contains($0.folded) }) else { return false }
        // A name that is a word too, such as Robin or Gran, needs its capital.
        let needsCapital = wanted.count == 1 && NameMask.isAlsoAWord(wanted[0])
        return (0...(said.count - wanted.count)).contains { start in
            let here = said[start..<(start + wanted.count)]
            guard here.map(\.folded) == wanted, !needsCapital || said[start].capital else { return false }
            if start > 0, going.contains(said[start - 1].folded) { return false }
            guard here.last?.possessive == true else { return true }
            let next = start + wanted.count
            return next < said.count && coming.contains(said[next].folded)
        }
    }
}

/// "Is Gran coming on Saturday?": an event in the calendar with a visitor's name in its title.
public struct VisitOffer: Sendable, Hashable, Identifiable {
    public var visitorID: Visitor.ID
    public var name: String
    public var day: String
    /// Minutes after midnight, for an event with a time.
    public var arrives: Int?
    /// The last day, for an event over several.
    public var lastDay: String?
    /// The event's title, read live and shown with the question. Never kept.
    public var title: String

    public var id: String { key }
    var key: String { Self.key(visitorID, day) }

    /// By the visitor and the day alone, so nothing of the event is kept.
    static func key(_ visitor: Visitor.ID, _ day: String) -> String { "coming|\(visitor.uuidString)|\(day)" }

    static func day(ofKey key: String) -> String? {
        let parts = key.split(separator: "|")
        return parts.count == 3 && parts[0] == "coming" ? String(parts[2]) : nil
    }
}

/// Something learned, to keep or not: a day they often come on, or a thing to always have in.
public struct VisitorSuggestion: Sendable, Hashable, Identifiable {
    public enum What: Sendable, Hashable {
        case usualDay(UsualDay)
        case haveIn(String, times: Int)
    }

    public var visitorID: Visitor.ID
    public var name: String
    public var what: What

    public var id: String { key }

    var key: String {
        switch what {
        case .usualDay(let day): "day|\(visitorID.uuidString)|\(day.weekday)"
        case .haveIn(let thing, _): "thing|\(visitorID.uuidString)|\(GroceryBuilder.key(for: thing))"
        }
    }

    /// The question, with where it came from.
    /// - Parameter weekdays: the days' names in the calendar's order, Sunday first.
    public func sentence(weekdays: [String]) -> String {
        switch what {
        case .usualDay(let day):
            let label = weekdays.indices.contains(day.weekday - 1) ? weekdays[day.weekday - 1] : "that day"
            return "\(name) often comes on a \(label): \(day.count) times lately, going by the visits here and the names in your calendar. Remember that?"
        case .haveIn(let thing, let times):
            return "\(thing) went on the shopping list for \(times) of \(name)'s visits. Add it to the things to have in?"
        }
    }
}

extension VisitorBook {
    /// The fewest different days that make a pattern, as days out and check-ins need more than a chance or two.
    public static let fewestDays = 3
    /// How far back the calendar is looked at for a usual day.
    public static let lookBackDays = 90

    /// Events that may mean someone is coming, soonest first, one for each visitor and day. Never one
    /// answered already, over, cancelled or declined.
    /// - Parameter events: without any marked Only me (`Vault.visitOffers`).
    /// - Parameter family: the family's names. A visitor's short name that is also one of these isn't looked for.
    public func offers(in events: [FamilyEvent], family: [String], now: Date, calendar: Calendar) -> [VisitOffer] {
        guard !people.isEmpty else { return [] }
        let today = MealDay.stamp(now, calendar: calendar)
        var found: [String: VisitOffer] = [:]
        for event in events.sorted(by: { ($0.start, $0.id) < ($1.start, $1.id) }) where event.takesTime {
            let day = MealDay.stamp(event.start, calendar: calendar)
            guard day >= today else { continue }
            for visitor in people where names(of: visitor, family: family).contains(where: { VisitMention.says($0, isComingIn: event.title) }) {
                let last = Self.lastDay(of: event, calendar: calendar)
                let parts = calendar.dateComponents([.hour, .minute], from: event.start)
                let offer = VisitOffer(visitorID: visitor.id, name: visitor.name, day: day,
                                       arrives: event.isAllDay ? nil : (parts.hour ?? 0) * 60 + (parts.minute ?? 0),
                                       lastDay: last > day ? last : nil, title: event.title)
                guard found[offer.key] == nil, !answered.contains(offer.key),
                      !visits.contains(where: { $0.visitorID == visitor.id && $0.covers(day) }) else { continue }
                found[offer.key] = offer
            }
        }
        return found.values.sorted { ($0.day, $0.name, $0.key) < ($1.day, $1.name, $1.key) }
    }

    /// An all-day event ends at midnight, or a second before it: its last day is the one before that.
    static func lastDay(of event: FamilyEvent, calendar: Calendar) -> String {
        MealDay.stamp(max(event.start, event.end.addingTimeInterval(-1)), calendar: calendar)
    }

    private func names(of visitor: Visitor, family: [String]) -> [String] {
        let taken = Set(family.map(ProfileText.folded) + people.filter { $0.id != visitor.id }.flatMap { other in
            [ProfileText.folded(other.name)] + (Visitor.shortName(of: other.name).map { [ProfileText.folded($0)] } ?? [])
        })
        let short = Visitor.shortName(of: visitor.name).flatMap { taken.contains(ProfileText.folded($0)) ? nil : $0 }
        return [visitor.name] + (short.map { [$0] } ?? [])
    }

    /// What could be learned about someone, by counting. Nothing with the switch Off, and never what was
    /// answered before or is known already.
    /// - Parameter pastEvents: the calendar's last `lookBackDays`, read live. Only the days are counted, and
    ///   only while this runs.
    public func suggestions(for id: Visitor.ID, pastEvents: [FamilyEvent] = [], family: [String] = [],
                            learning: LearningSettings, now: Date, calendar: Calendar) -> [VisitorSuggestion] {
        guard learning.mode(for: .visits) != .off, let visitor = visitor(id) else { return [] }
        let today = MealDay.stamp(now, calendar: calendar)
        let earliest = calendar.date(byAdding: .day, value: -Self.lookBackDays, to: now).map { MealDay.stamp($0, calendar: calendar) } ?? today
        let names = names(of: visitor, family: family)

        // Each day once, however many events or visits were on it.
        var days = Set(visits.filter { $0.visitorID == id && $0.day <= today && $0.day >= earliest }.map(\.day))
        for event in pastEvents where event.takesTime {
            let day = MealDay.stamp(event.start, calendar: calendar)
            guard day <= today, day >= earliest, names.contains(where: { VisitMention.says($0, isComingIn: event.title) }) else { continue }
            days.insert(day)
        }
        let byWeekday = Dictionary(grouping: days.compactMap { MealDay.date($0, calendar: calendar) }) { calendar.component(.weekday, from: $0) }
        var found: [VisitorSuggestion] = byWeekday.filter { weekday, dates in
            // Often enough, and at least a third of the times they came: someone here every day has no usual day.
            dates.count >= Self.fewestDays && dates.count * 3 >= days.count && !visitor.usualDays.contains { $0.weekday == weekday }
        }.map { weekday, dates in
            VisitorSuggestion(visitorID: id, name: visitor.name, what: .usualDay(UsualDay(weekday: weekday, count: dates.count, addedAt: now)))
        }.sorted { $0.key < $1.key }

        let known = Set(visitor.haveIn.map { GroceryBuilder.key(for: $0.text) })
        var times: [String: (name: String, count: Int)] = [:]
        for visit in visits.filter({ $0.visitorID == id }).sorted(by: { $0.day < $1.day }) {
            for (key, name) in Dictionary(visit.bought.map { (GroceryBuilder.key(for: $0), $0) }, uniquingKeysWith: { first, _ in first }) {
                times[key] = (name, (times[key]?.count ?? 0) + 1)
            }
        }
        found += times.filter { $0.value.count >= 2 && !known.contains($0.key) }.sorted { $0.key < $1.key }
            .map { VisitorSuggestion(visitorID: id, name: visitor.name, what: .haveIn($0.value.name, times: $0.value.count)) }
        return found.filter { !answered.contains($0.key) }
    }

    /// Keeps a suggestion, on the family's tap. The fact goes in, and never what it was counted from.
    public mutating func keep(_ suggestion: VisitorSuggestion, now: Date = Date()) throws {
        switch suggestion.what {
        case .usualDay(let day): addUsualDay(day, for: suggestion.visitorID)
        case .haveIn(let thing, _): try addTag(thing, to: .haveIn, for: suggestion.visitorID, source: .visits, now: now)
        }
        answer(suggestion.key)
    }

    /// Not said again.
    public mutating func dismiss(_ suggestion: VisitorSuggestion) { answer(suggestion.key) }
    public mutating func dismiss(_ offer: VisitOffer) { answer(offer.key) }

    /// The day to start "When?" on: the next of the days they often come, or tomorrow.
    public func likelyDay(for id: Visitor.ID, now: Date, calendar: Calendar) -> String {
        let usual = Set(visitor(id)?.usualDays.map(\.weekday) ?? [])
        let coming = (1...7).compactMap { calendar.date(byAdding: .day, value: $0, to: calendar.startOfDay(for: now)) }
        let date = coming.first { usual.contains(calendar.component(.weekday, from: $0)) } ?? coming.first ?? now
        return MealDay.stamp(date, calendar: calendar)
    }
}
