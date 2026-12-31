import Foundation

// Questions about the weather, read and answered by plain code from Apple Weather (Michael, 27 Dec
// 2026). No brain and no web search, so the answer comes in about the time of one look-up. A question
// with no place in it is about home. Anything this isn't sure of is nil, and Ask answers it as before.

/// "What's the weather in Leeds tomorrow?", "Will it rain on Saturday?", "Do I need a coat?"
public struct WeatherQuestion: Sendable, Hashable {
    public enum About: Sendable, Hashable { case general, rain }

    /// The place named, as it was said. Nil for home.
    public var place: String?
    /// The start of each day asked about, today or later, in order. Never empty.
    public var days: [Date]
    public var about: About

    public init(place: String? = nil, days: [Date], about: About = .general) {
        self.place = place
        self.days = days
        self.about = about
    }

    /// The most days one answer covers.
    public static let maxDays = 7

    // MARK: Words

    /// Words that are about the weather whatever is beside them.
    static let firm: Set<String> = ["weather", "weather's", "forecast", "raining", "rain", "rainy", "umbrella", "drizzle",
                                    "drizzling", "snow", "snowing", "snowy", "sunny", "windy", "foggy", "frosty", "icy"]
    /// Words that are about the weather only when nothing else in the question is about anything else.
    static let loose: Set<String> = ["temperature", "degrees", "cold", "hot", "warm", "chilly", "wet", "dry", "coat", "jacket",
                                     "raincoat", "wellies", "sun", "wind", "cloudy", "freezing", "mild"]
    static let rain: Set<String> = ["raining", "rain", "rainy", "umbrella", "drizzle", "drizzling", "wet", "dry", "raincoat", "wellies"]
    /// Words a question about the weather is asked with, which say nothing more.
    static let filler: Set<String> = [
        "what", "what's", "whats", "is", "it", "it's", "its", "the", "a", "an", "of", "like", "how", "how's", "hows", "going",
        "gonna", "will", "be", "do", "does", "i", "we", "you", "need", "tell", "me", "know", "check", "give", "us", "should",
        "take", "bring", "wear", "my", "our", "any", "chance", "please", "outside", "out", "currently", "right", "now", "to",
        "look", "looking", "expected", "get", "there", "for", "in", "at", "on", "can", "could", "then", "still", "very", "today's",
        "tomorrow's", "weekend's", "week's", "s", "local", "here", "home", "near", "round", "around", "area", "today", "want"
    ]
    static let whenWords: Set<String> = [
        "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "today", "tonight", "tomorrow",
        "weekend", "week", "morning", "afternoon", "evening", "night", "later", "now", "day", "days", "few", "couple",
        "next", "this", "coming", "rest", "after", "january", "february", "march", "april", "june", "july", "august",
        "september", "october", "november", "december"
    ]
    static let months: Set<String> = ["january", "february", "march", "april", "may", "june", "july", "august", "september",
                                      "october", "november", "december"]
    static let homeWords: Set<String> = ["here", "home", "outside", "my", "our", "area", "town", "house", "local", "me", "us", "the"]
    static let beforePlace: Set<String> = ["in", "at", "near", "around", "for", "round"]
    static let joining: Set<String> = ["on", "at", "for", "this", "next", "the", "in", "by", "over", "right", "during"]

    /// The question, or nil when it isn't plainly about the weather.
    /// - Parameter last: the weather question just answered, so "and tomorrow?" and "what about
    ///   Leeds?" carry on from it.
    public static func read(_ question: String, after last: WeatherQuestion? = nil, now: Date = Date(),
                            calendar: Calendar = .current) -> WeatherQuestion? {
        let text = WebSearchIntent.strippedOpening(SearchShield.normalised(question).trimmingCharacters(in: .whitespacesAndNewlines))
        let bare = text.lowercased().trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
        // "Search the web for the weather" asks for the web, and "Add rain cover to my list" isn't a question.
        guard !bare.isEmpty, !WebSearchIntent.asksForTheWeb(question), !WebSearchIntent.isCommand(bare),
              !WebSearchIntent.isOwnDay(bare) else { return nil }
        if let last, let more = followUp(text, bare: bare, last: last, now: now, calendar: calendar) { return more }

        let words = SearchShield.words(in: text)
        let lower = words.map { $0.lowercased() }
        let isFirm = lower.contains(where: firm.contains)
        guard words.count >= 2 || lower.first == "weather" || lower.first == "forecast",
              isFirm || lower.contains(where: loose.contains) else { return nil }
        guard let found = place(in: words, firm: isFirm), let days = days(in: bare, now: now, calendar: calendar) else { return nil }
        return WeatherQuestion(place: found.town, days: days, about: lower.contains(where: rain.contains) ? .rain : .general)
    }

    /// "And tomorrow?", "What about Leeds?", "How about in York on Saturday?"
    private static func followUp(_ text: String, bare: String, last: WeatherQuestion, now: Date, calendar: Calendar) -> WeatherQuestion? {
        guard let opening = ["and what about", "and how about", "what about", "how about", "and"]
            .first(where: { bare.hasPrefix($0 + " ") }) else { return nil }
        let words = Array(SearchShield.words(in: text).dropFirst(opening.split(separator: " ").count))
        guard !words.isEmpty, words.count <= 7, let found = place(in: words, firm: false) else { return nil }
        let when = words.joined(separator: " ").lowercased()
        let says = saysWhen(when, now: now, calendar: calendar)
        guard says || found.town != nil else { return nil }
        guard let days = says ? days(in: when, now: now, calendar: calendar) : last.days else { return nil }
        return WeatherQuestion(place: found.town ?? last.place, days: days, about: last.about)
    }

    // MARK: Where

    enum Place: Hashable {
        case home
        case named(String)

        var town: String? { if case .named(let town) = self { town } else { nil } }
    }

    /// Home, or the place named. Nil when words are left that aren't about the weather, so "what's
    /// the weather and who's at swimming?" is Ask's.
    static func place(in words: [String], firm: Bool) -> Place? {
        let lower = words.map { $0.lowercased() }
        // A number that isn't a date or a count of days is part of an address, or a time.
        for index in words.indices where Int(lower[index]) != nil {
            let beside = [index - 1, index + 1].filter(words.indices.contains).map { lower[$0] }
            guard beside.contains(where: { months.contains($0) || $0 == "days" || $0 == "day" }) else { return nil }
        }
        var used = [Bool](repeating: false, count: words.count)
        var name: [String] = []
        for index in words.indices where beforePlace.contains(lower[index]) && name.isEmpty {
            var taken: [Int] = []
            var next = index + 1
            while next < words.count, !stops(lower, at: next) {
                taken.append(next)
                next += 1
            }
            guard !taken.isEmpty, !taken.allSatisfy({ homeWords.contains(lower[$0]) || Self.firm.contains(lower[$0]) || loose.contains(lower[$0]) })
            else { continue }
            // Typed without capitals, only "weather in leeds" is surely a place: "hot in the kitchen"
            // and "rain at swimming" are not.
            let capital = taken.contains { words[$0].first?.isUppercase == true }
            guard capital || (firm && lower[index] == "in" && !homeWords.contains(lower[taken[0]])) else { return nil }
            name = taken.map { words[$0] }
            taken.forEach { used[$0] = true }
        }
        // "London weather", "Weather Leeds": what is left, when it is written as a name.
        if name.isEmpty {
            let left = words.indices.filter { !isKnown(lower[$0]) }
            if let first = left.first, let last = left.last, last - first == left.count - 1,
               left.allSatisfy({ words[$0].first?.isUppercase == true }) {
                name = left.map { words[$0] }
                left.forEach { used[$0] = true }
            }
        }
        guard words.indices.allSatisfy({ used[$0] || isKnown(lower[$0]) }) else { return nil }
        guard !name.isEmpty else { return .home }
        // A number is part of an address, and a long run of words isn't a town.
        guard name.count <= 5, let town = SearchArea.cleanTown(name.joined(separator: " ")) else { return nil }
        return .named(town)
    }

    private static func isKnown(_ word: String) -> Bool {
        firm.contains(word) || loose.contains(word) || filler.contains(word) || whenWords.contains(word) || isDayNumber(word)
    }

    private static func isDayNumber(_ word: String) -> Bool {
        word.range(of: #"^\d{1,2}(?:st|nd|rd|th)?$"#, options: .regularExpression) != nil
    }

    /// Where a place's name ends: at a day, or at "on" or "this" before one. So "Stoke on Trent" is whole.
    private static func stops(_ lower: [String], at index: Int) -> Bool {
        let word = lower[index]
        if whenWords.contains(word) || isDayNumber(word) || word == "please" || word == "currently" || word == "like" { return true }
        guard joining.contains(word), index + 1 < lower.count else { return false }
        return whenWords.contains(lower[index + 1]) || isDayNumber(lower[index + 1])
            || (joining.contains(lower[index + 1]) && stops(lower, at: index + 1))
    }

    /// True when the place is the family's own town, so home's saved point is used.
    /// - Parameter address: home as it was typed in Home and travel, whose town counts too.
    public func isAbout(home: String, address: String? = nil) -> Bool {
        guard let place else { return true }
        return ([home] + SearchShield.homeTowns(area: home, address: address))
            .contains { !$0.isEmpty && ProfileText.folded($0) == ProfileText.folded(place) }
    }

    // MARK: When

    private static func saysWhen(_ text: String, now: Date, calendar: Calendar) -> Bool {
        !AskDates.ranges(in: text, now: now, calendar: calendar).isEmpty
            || SearchShield.words(in: text).contains { ["week", "days", "now", "later"].contains($0) }
    }

    /// The days asked about, or nil when they have all gone. Today when none is named.
    static func days(in text: String, now: Date, calendar: Calendar) -> [Date]? {
        let today = calendar.startOfDay(for: now)
        func run(from start: Date, _ count: Int) -> [Date] {
            (0..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
        }
        let words = Set(SearchShield.words(in: text))
        // "This week" is the week ahead, not what is left of it by Sunday.
        if words.contains("week"), words.isDisjoint(with: ["next", "last", "past", "previous"]) { return run(from: today, maxDays) }
        if words.contains("few") || words.contains("couple") || words.contains("days") { return run(from: today, 5) }
        let ranges = AskDates.ranges(in: text, now: now, calendar: calendar)
        guard !ranges.isEmpty else { return run(from: today, 1) }
        var days: [Date] = []
        for range in ranges {
            var day = max(calendar.startOfDay(for: range.start), today)
            while day < range.end, days.count < maxDays {
                if !days.contains(day) { days.append(day) }
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                day = next
            }
        }
        return days.isEmpty ? nil : days.sorted()
    }
}

/// The weather at this moment, as Apple Weather gave it. In memory only.
public struct WeatherNow: Sendable, Hashable {
    /// "Mostly cloudy".
    public let words: String
    /// In whole degrees Celsius.
    public let degrees: Int

    public init(words: String, degrees: Double) {
        self.words = words
        self.degrees = Int(degrees.rounded())
    }
}

/// The answer, in words short enough to say.
public enum WeatherAnswer {
    public static let tooFar = "Apple Weather looks about 10 days ahead, so I can't say for then yet."

    /// - Parameter home: the family's town, when they gave one. A postcode district is said as "at home".
    public static func words(_ question: WeatherQuestion, now: WeatherNow?, forecast: [WeatherDay], home: String,
                             today: Date, calendar: Calendar) -> String {
        let days = question.days.compactMap { WeatherRules.day($0, in: forecast, calendar: calendar) }
        guard let first = days.first else { return tooFar }
        // An area asked about by the start of its postcode is said; home's own never is.
        let place = question.place.map { SearchShield.isPostcodeArea($0) ? "in \($0)" : Self.place($0) } ?? Self.place(home)
        guard days.count == 1 else {
            return place.capitalisedStart + ": " + days.map { "\(name($0.date, today: today, calendar: calendar)), \(line($0))" }
                .joined(separator: ". ") + "."
        }
        let isToday = calendar.isDate(first.date, inSameDayAs: today)
        let day = isToday ? "today" : name(first.date, today: today, calendar: calendar)
        if question.about == .rain {
            let likely = first.rainChance >= 60 ? "Yes, probably." : first.rainChance >= 30 ? "It might rain." : "Rain isn't likely."
            let when = isToday || day == "Tomorrow" ? day.lowercased() : "on " + day
            return "\(likely) There's \(percent(first.rainChance)) chance \(when) \(place), with a high of \(first.high)° and a low of \(first.low)°."
        }
        if isToday, let now {
            let rain = first.rainChance >= 30 ? "There's \(percent(first.rainChance)) chance of rain." : "Rain isn't likely."
            return "It's \(now.degrees)° \(place) now: \(now.words.lowercased()). Today's high is \(first.high)° and the low is \(first.low)°. \(rain)"
        }
        return "\(day.capitalisedStart) \(place): \(line(first))."
    }

    /// "rain, a high of 8° and a low of 3°, with a 70% chance of rain"
    static func line(_ day: WeatherDay) -> String {
        "\(day.words.lowercased()), a high of \(day.high)° and a low of \(day.low)°"
            + (day.rainChance >= 30 ? ", with \(percent(day.rainChance)) chance of rain" : "")
    }

    /// "a 70%" and "an 80%", as they are said.
    static func percent(_ chance: Int) -> String {
        let vowel = chance == 8 || chance == 11 || chance == 18 || (80...89).contains(chance)
        return (vowel ? "an " : "a ") + "\(chance)%"
    }

    static func place(_ name: String) -> String {
        guard let town = SearchArea.cleanTown(name) else { return "at home" }
        // "leeds", typed without its capital.
        return "in " + (town == town.lowercased() ? town.split(separator: " ").map { String($0).capitalisedStart }.joined(separator: " ") : town)
    }

    static func name(_ day: Date, today: Date, calendar: Calendar) -> String {
        let ahead = calendar.dateComponents([.day], from: calendar.startOfDay(for: today), to: calendar.startOfDay(for: day)).day ?? 0
        if ahead == 0 { return "Today" }
        if ahead == 1 { return "Tomorrow" }
        guard ahead < 7 else { return AskDates.day(day, now: today, calendar: calendar) }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "EEEE"
        return formatter.string(from: day)
    }
}

private extension String {
    var capitalisedStart: String { SearchShield.capitalisedFirst(self) }
}

/// "Home is Leeds" and "We live in Leeds", said or typed in Ask: the family's own words, read by
/// plain code, saved as the home area in Settings, People and invites (Michael, 27 Dec 2026).
public enum HomeWords {
    public static let ask = "I don't know where home is yet. Which town is it? You can change it later in Settings, People and invites, Where home is."

    /// The town, or nil when the words don't say one.
    /// - Parameter asked: Inglenook has just asked which town home is, so the town alone will do.
    public static func town(in said: String, asked: Bool = false) -> String? {
        let text = SearchShield.normalised(said).trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
        let opening = #"^(?:(?:my |our )?home is|home's|(?:we|i) live|it's|it is)(?: in| at)? "#
        var name = text
        if let range = text.range(of: opening, options: [.regularExpression, .caseInsensitive]) {
            let said = text[range].lowercased()
            // "It's Leeds" answers the question; on its own it could be about anything.
            guard asked || !said.hasPrefix("it") else { return nil }
            name = String(text[range.upperBound...])
        } else if !asked {
            return nil
        }
        // Each word as a name is written, so "home is where the heart is" isn't a town.
        let small: Set<String> = ["on", "upon", "under", "in", "of", "le", "la", "the", "by", "super", "next", "and"]
        let words = name.split(separator: " ").map(String.init)
        guard (1...5).contains(words.count), words[0].first?.isUppercase == true,
              words.allSatisfy({ $0.first?.isUppercase == true || small.contains($0) }),
              !WebSearchIntent.isCommand(name.lowercased()),
              !["no", "nope", "yes", "yeah", "not", "what", "why", "who", "when", "never", "thanks", "ok", "okay", "sorry", "skip",
                "forget", "leave", "nowhere", "hello", "nothing"].contains(words[0].lowercased().filter(\.isLetter)),
              // "Gran's", but not "King's Lynn", is a person's house.
              !(words.count == 1 && words[0].contains("'")) else { return nil }
        return SearchArea.cleanTown(name)
    }
}
