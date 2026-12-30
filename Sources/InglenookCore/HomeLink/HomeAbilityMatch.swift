import Foundation

// Which of the home's abilities a question is for, by plain code on this phone (30 Dec 2026). The phrases come from the
// home, so a new ability is understood the day it is there with no update. They are only words to compare with: nothing in
// one is followed. Where two or three could be meant, Apple's model on this device may choose among them, by number, and
// nothing else may. Neither can bring about more than the ability chosen, which is checked as any other
// (`HomeAbilityGate`).

public enum HomeAbilityMatch: Sendable, Equatable {
    case none
    /// Plainly this one, with what the words said it needs.
    case one(HomeAbility, HomeValues)
    /// One of these, most likely first, for the model on this device or the person to choose from.
    case perhaps([HomeAbility])

    static let longest = 200, mostToChoose = 5

    /// Looks through the abilities that are on.
    public static func read(_ text: String, in list: [HomeAbility], now: Date, calendar: Calendar) -> HomeAbilityMatch {
        let said = words(text)
        guard !said.isEmpty, text.count <= longest, !HomeAbilityRules.isSecureOrder(text) else { return .none }
        var best: (ability: HomeAbility, values: HomeValues, score: Int)?
        var near: [(ability: HomeAbility, score: Double)] = []
        for ability in list {
            var closest = 0.0
            for phrase in ability.phrases + [ability.name] {
                if let found = fit(phrase, said, ability, now: now, calendar: calendar) {
                    if found.score > (best?.score ?? -1) { best = (ability, found.values, found.score) }
                } else {
                    closest = max(closest, likeness(phrase, said))
                }
            }
            if closest >= 0.6 { near.append((ability, closest)) }
        }
        if let best { return .one(best.ability, best.values) }
        guard !near.isEmpty else { return .none }
        let ranked = near.sorted { a, b in a.score == b.score ? a.ability.id < b.ability.id : a.score > b.score }
        return .perhaps(ranked.prefix(mostToChoose).map { $0.ability })
    }

    /// Whether words are about photos, so that they are never passed on to a brain off this device when the home can't
    /// answer.
    public static func isAboutPhotos(_ text: String) -> Bool {
        let plain = " " + HomeAbilityRules.plain(text) + " "
        guard plain.range(of: " (?:photos?|pictures?|pics?|album|albums|photographs?) ", options: .regularExpression) != nil else { return false }
        return plain.range(of: "^ (?:please )?(?:show|find|look|see|get|any|do we have|have we got|where are|can (?:i|we|you)|what|our|photos?|pictures?|pics?|let s|make|suggest|remember)\\b", options: .regularExpression) != nil
    }

    // MARK: Words

    /// Without the words around a question that say nothing: "can you", "please", "the".
    static func words(_ text: String) -> [String] { HomeSpeech.plain(text).split(separator: " ").map(String.init) }

    private static let filler: Set<String> = ["a", "an", "is", "are", "of", "to", "for", "on", "in", "at", "me", "us", "we", "i", "you", "it", "do", "does", "there", "any", "some", "and", "show",
                                              "tell", "about", "have", "has", "with", "that", "this", "s", "what's", "whats", "what", "how", "can", "could", "will", "shall", "should", "get", "got"]

    /// Words most questions have, which say nothing of what one is about. Beside `filler`, for telling a phrase's own words.
    private static let common: Set<String> = ["who", "whose", "when", "where", "why", "which", "did", "was", "were", "been", "be", "am", "would", "may", "might", "must", "not", "if", "or",
                                              "but", "so", "as", "by", "from", "up", "out", "he", "she", "they", "him", "her", "his", "them", "their", "please", "now", "then", "today", "need",
                                              "want", "know", "say", "said", "think", "give", "let", "put", "ask", "help", "find", "look", "search"]

    private enum Piece: Equatable {
        case word(String)
        case need(String)
    }

    /// "photos of {who} {when}" in pieces.
    private static func pieces(_ phrase: String) -> [Piece] {
        phrase.replacingOccurrences(of: "{", with: " {").replacingOccurrences(of: "}", with: "} ").split(separator: " ").flatMap { part -> [Piece] in
            if part.hasPrefix("{"), part.hasSuffix("}") { return [.need(String(part.dropFirst().dropLast()))] }
            return words(String(part)).map { .word($0) }
        }
    }

    /// The phrase said in full, with each need's words taken from where they were said. What is left over may only be a day
    /// or a length of time that the ability has a need for.
    private static func fit(_ phrase: String, _ said: [String], _ ability: HomeAbility, now: Date,
                            calendar: Calendar) -> (values: HomeValues, score: Int)? {
        let pieces = pieces(phrase)
        let plainWords = pieces.compactMap { piece -> String? in if case .word(let word) = piece { word } else { nil } }
        // One with no words of its own, such as "what is {it}", would take any question, and one with many gaps would take
        // an age to try.
        guard plainWords.contains(where: { !filler.contains($0) && !common.contains($0) }), pieces.count - plainWords.count <= 2 else { return nil }
        guard let taken = take(pieces[...], said[...], ability, now: now, calendar: calendar) else { return nil }
        var values = taken.values
        if !taken.rest.isEmpty {
            guard let more = extras(taken.rest, ability, given: values, now: now, calendar: calendar) else { return nil }
            values.merge(more) { first, _ in first }
        }
        return (values, plainWords.count * 10 - taken.rest.count)
    }

    /// Matches from the start. A need takes as few words as it can and still leave the rest matching.
    private static func take(_ pieces: ArraySlice<Piece>, _ said: ArraySlice<String>, _ ability: HomeAbility, now: Date,
                             calendar: Calendar) -> (values: HomeValues, rest: [String])? {
        guard let piece = pieces.first else { return ([:], Array(said)) }
        let after = pieces.dropFirst()
        switch piece {
        case .word(let word):
            guard let first = said.first, same(first, word) else { return nil }
            return take(after, said.dropFirst(), ability, now: now, calendar: calendar)
        case .need(let id):
            guard let need = ability.needs.first(where: { $0.id == id }), !said.isEmpty else { return nil }
            // The last piece takes all there is, but for a day it has a need of its own for.
            let counts = after.isEmpty ? Array((1...said.count).reversed()) : Array(1...said.count)
            for count in counts {
                let words = said.prefix(count)
                guard let value = value(words.joined(separator: " "), for: need, now: now, calendar: calendar),
                      var found = take(after, said.dropFirst(count), ability, now: now, calendar: calendar) else { continue }
                found.values[id] = value
                return split(found, words: need, ability, now: now, calendar: calendar)
            }
            return nil
        }
    }

    /// "Ella at the beach last summer" into words taken for a photo: the days come out of the words when the ability takes
    /// days.
    private static func split(_ found: (values: HomeValues, rest: [String]), words need: HomeNeed, _ ability: HomeAbility, now: Date,
                              calendar: Calendar) -> (values: HomeValues, rest: [String]) {
        guard need.kind == .words, let said = found.values[need.id], ability.needs.contains(where: { $0.kind == .day && found.values[$0.id] == nil }) else { return found }
        let query = PhotoQuery.parse(said, now: now, calendar: calendar)
        guard let phrase = query.datePhrase, let from = query.from else { return found }
        var values = found.values
        let left = said.replacingOccurrences(of: phrase, with: " ").split(separator: " ").map(String.init)
        let trimmed = left.last.map { ["from", "in", "on", "at", "during"].contains($0) } == true ? Array(left.dropLast()) : left
        if trimmed.isEmpty { values[need.id] = nil } else { values[need.id] = trimmed.joined(separator: " ") }
        for (id, day) in days(ability, from: from, until: query.until, calendar: calendar) where values[id] == nil { values[id] = day }
        return (values, found.rest)
    }

    /// The day needs an ability has, filled from a stretch of days: "from" and "until", or the one.
    private static func days(_ ability: HomeAbility, from: Date, until: Date?, calendar: Calendar) -> HomeValues {
        let last = until.flatMap { calendar.date(byAdding: .day, value: -1, to: $0) } ?? from
        var values: HomeValues = [:]
        for need in ability.needs where need.kind == .day {
            values[need.id] = MealDay.stamp(need.id == "until" ? max(last, from) : from, calendar: calendar)
        }
        return values
    }

    /// Words after the phrase that say a day or a length of time, and nothing else.
    private static func extras(_ rest: [String], _ ability: HomeAbility, given: HomeValues, now: Date, calendar: Calendar) -> HomeValues? {
        let text = rest.joined(separator: " ")
        if let need = ability.need(.minutes), given[need.id] == nil, let minutes = minutes(text) { return [need.id: String(minutes)] }
        guard ability.need(.day) != nil else { return nil }
        let query = PhotoQuery.parse(text, now: now, calendar: calendar)
        if let from = query.from, query.text.isEmpty, query.labels.isEmpty, query.kinds.isEmpty { return days(ability, from: from, until: query.until, calendar: calendar) }
        guard let day = ahead(text, now: now, calendar: calendar) else { return nil }
        return days(ability, from: day, until: calendar.date(byAdding: .day, value: 1, to: day), calendar: calendar)
    }

    /// "Tomorrow", "tonight": days to come, which a photo's never are.
    private static func ahead(_ text: String, now: Date, calendar: Calendar) -> Date? {
        let today = calendar.startOfDay(for: now)
        switch text.replacingOccurrences(of: "^(?:on|for) ", with: "", options: .regularExpression) {
        case "today", "tonight", "this evening": return today
        case "tomorrow", "tomorrow night": return calendar.date(byAdding: .day, value: 1, to: today)
        default: return nil
        }
    }

    /// "Under 2 hours", "for half an hour", "90 minutes".
    static func minutes(_ text: String) -> Int? {
        guard let found = CaptureReader.match("^(?:(?:in|for|under|about|with|we have|we've got|less than|up to|no more than) )*(?:(half an hour)|(\\d{1,3}|an|one|two|three)(?: and a half)? ?(hours?|hrs?|minutes?|mins?))$", in: text) else { return nil }
        if found.string(1) != nil { return 30 }
        let numbers = ["an": 1, "one": 1, "two": 2, "three": 3]
        guard let said = found.string(2), let count = numbers[said] ?? Int(said), count > 0, let unit = found.string(3) else { return nil }
        let half = text.contains("and a half")
        return unit.hasPrefix("h") ? count * 60 + (half ? 30 : 0) : count
    }

    /// Words as a need takes them. Nil when they can't be that.
    static func value(_ words: String, for need: HomeNeed, now: Date, calendar: Calendar) -> String? {
        switch need.kind {
        case .words: return words
        case .choice: return need.choices.first { same(HomeAbilityRules.plain($0.name), HomeAbilityRules.plain(words)) || $0.id == words }?.id
        case .number: return Int(words).map(String.init)
        case .minutes: return (minutes(words) ?? Int(words)).map(String.init)
        case .day:
            let query = PhotoQuery.parse(words, now: now, calendar: calendar)
            let day = query.text.isEmpty && query.labels.isEmpty ? query.from : nil
            return (ahead(words, now: now, calendar: calendar) ?? day).map { MealDay.stamp($0, calendar: calendar) }
        // An age is the app's to fill in, and a thing is only ever tapped.
        case .age, .thing: return nil
        }
    }

    private static func same(_ a: String, _ b: String) -> Bool {
        a == b || MealText.singular(a) == MealText.singular(b)
    }

    /// How much of a phrase's own words were said, from 0 to 1.
    private static func likeness(_ phrase: String, _ said: [String]) -> Double {
        let own = Set(pieces(phrase).compactMap { piece -> String? in
            if case .word(let word) = piece, !filler.contains(word), !common.contains(word) { return MealText.singular(word) }
            return nil
        })
        guard !own.isEmpty else { return 0 }
        let there = Set(said.map { MealText.singular($0) })
        // One shared word out of one or two says too little by itself.
        let shared = own.intersection(there).count
        guard shared >= 2 || (own.count == 1 && there.subtracting(filler).count <= 2) else { return 0 }
        return Double(shared) / Double(own.count)
    }
}
