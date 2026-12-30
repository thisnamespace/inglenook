import Foundation

// "What could we do on Saturday?" (Michael, 26 Dec 2026): answered by plain code from who is free in the
// calendar, their ages and likes, and the weather, with ideas for home and nearby that need no look-up.
// Places to go, with the drive, are Days out's, opened from under the answer. No brain sees any of it, and
// a question it doesn't wholly understand goes on as before.

public struct FreeTimeQuestion: Sendable, Hashable {
    public var start: Date
    public var end: Date
    /// Named in the question, as `FamilyProfile` ids. Empty for whoever is free.
    public var who: [UUID]

    private static let openings = [
        "what could we do", "what can we do", "what shall we do", "what should we do", "what might we do",
        "what could i do", "what can i do", "where could we go", "where can we go", "where shall we go", "where should we go",
        "something to do", "give me something to do", "give us something to do", "any ideas", "have you got any ideas",
        "ideas", "what is a good thing to do", "help us find something to do", "find us something to do", "suggest something to do",
        "suggest something", "any ideas what to do", "any ideas what we could do"
    ]
    /// Words that say nothing more about when or who.
    private static let filler: Set<String> = [
        "on", "for", "in", "at", "the", "this", "next", "with", "together", "all", "as", "a", "family", "kids", "children", "please", "and",
        "to", "do", "us", "me", "our", "free", "nice", "fun", "out", "coming", "whole", "day", "some", "of", "it", "is", "if", "raining", "rains"
    ]
    private static let times: Set<String> = ["morning", "afternoon", "evening", "tonight", "lunchtime"]
    private static let days: Set<String> = ["today", "tomorrow", "weekend", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]

    /// The shortest time worth an idea, in minutes.
    static let shortest = 45

    public static func read(_ text: String, people: [FamilyProfile] = [], now: Date, calendar: Calendar) -> FreeTimeQuestion? {
        guard text.count <= 120, text.filter({ $0 == "?" }).count <= 1 else { return nil }
        let line = text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "what's", with: "what is")
            .replacingOccurrences(of: "whats ", with: "what is ")
            .split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
        guard let opening = openings.filter({ line == $0 || line.hasPrefix($0 + " ") }).max(by: { $0.count < $1.count }) else { return nil }
        let left = line.dropFirst(opening.count).split(separator: " ").map(String.init)
        var who: [UUID] = []
        for word in left {
            if let person = people.first(where: { named($0, word) }) {
                if !who.contains(person.id) { who.append(person.id) }
            } else if !filler.contains(word), !times.contains(word), !days.contains(word) {
                return nil
            }
        }
        // "What can we do?" may be about whatever was just talked about. With a day in it, or "something to do", it is this.
        let said = Set(left)
        guard !said.isDisjoint(with: days.union(times)) || opening.hasSuffix("something to do") else { return nil }

        // One day, not two: for "this weekend", the first of it that has time left. With no day named, today or tomorrow.
        let today = calendar.startOfDay(for: now)
        let range = AskDates.ranges(in: left.joined(separator: " "), now: now, calendar: calendar).first
        if let range, range.end <= now { return nil }
        let first = max(range?.start ?? today, today)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: first) ?? first
        let after = range.map { tomorrow < $0.end } ?? said.isDisjoint(with: ["tonight"])
        guard let time = window(said, on: first, now: now, calendar: calendar)
                ?? (after ? window(said, on: tomorrow, now: now, calendar: calendar) : nil) else { return nil }
        return FreeTimeQuestion(start: time.start, end: time.end, who: who)
    }

    private static func named(_ person: FamilyProfile, _ word: String) -> Bool {
        ([person.name] + person.alsoCalled).contains { name in
            let folded = ProfileText.folded(name)
            return folded == word || folded.split(separator: " ").first.map(String.init) == word
        }
    }

    /// The part of the day asked about, from now if it has begun. Nil when too little of it is left.
    private static func window(_ said: Set<String>, on day: Date, now: Date, calendar: Calendar) -> DateInterval? {
        let (opens, closes): (Int, Int) = said.contains("morning") ? (9, 12) : said.contains("lunchtime") ? (12, 14)
            : said.contains("afternoon") ? (13, 17) : !said.isDisjoint(with: ["evening", "tonight"]) ? (17, 20) : (10, 16)
        // Asked about today with no part of it named: what is left of it, into the early evening.
        let open = calendar.isDate(day, inSameDayAs: now) && said.isDisjoint(with: times)
        guard let from = calendar.date(bySettingHour: opens, minute: 0, second: 0, of: day),
              let to = calendar.date(bySettingHour: open ? 18 : closes, minute: 0, second: 0, of: day) else { return nil }
        // To the next quarter of an hour, as people say a time.
        let quarter = 15.0 * 60
        let soon = Date(timeIntervalSinceReferenceDate: (now.timeIntervalSinceReferenceDate / quarter).rounded(.up) * quarter)
        let start = max(from, soon)
        return to.timeIntervalSince(start) >= Double(shortest) * 60 ? DateInterval(start: start, end: to) : nil
    }
}

/// Something to do at home or close by, that needs nothing looked up.
struct FreeTimeIdea: Sendable, Hashable {
    /// After "you could": "bake something together".
    let words: String
    /// The ages it suits a child at. An adult is never ruled out by these.
    var ages: ClosedRange<Int> = 0...17
    var outdoors = false
    /// Nobody to amuse but yourselves.
    var adultsOnly = false
    var minutes = 45
    /// The least warm it should be outside, in degrees.
    var warmest: Int?
    /// Words in a like or a dislike that mean it. Whole words, lower case.
    let about: Set<String>

    static let all: [FreeTimeIdea] = [
        .init(words: "bake something together", ages: 3...17, minutes: 60, about: ["baking", "cooking", "cakes", "cake", "biscuits"]),
        .init(words: "make pizza from scratch", ages: 3...17, minutes: 75, about: ["cooking", "pizza", "food"]),
        .init(words: "play a board game or cards", ages: 5...17, about: ["games", "game", "cards", "chess", "puzzles"]),
        .init(words: "build a den with blankets", ages: 2...10, minutes: 30, about: ["dens", "den", "building", "camping"]),
        .init(words: "paint or draw at the table", ages: 2...13, about: ["art", "painting", "drawing", "crafts", "colouring"]),
        .init(words: "build something big from bricks", ages: 4...14, minutes: 60, about: ["lego", "bricks", "building", "models"]),
        .init(words: "watch a film with popcorn", ages: 3...17, minutes: 120, about: ["films", "film", "movies", "cinema"]),
        .init(words: "set a treasure hunt round the house", ages: 3...11, about: ["treasure", "pirates", "puzzles", "clues"]),
        .init(words: "read a story aloud, taking turns", ages: 4...12, minutes: 30, about: ["books", "reading", "stories"]),
        .init(words: "put on a puppet or magic show", ages: 4...11, about: ["magic", "shows", "puppets", "acting", "theatre"]),
        .init(words: "have a kitchen disco", ages: 2...10, minutes: 30, about: ["music", "dancing", "dance", "singing"]),
        .init(words: "do a jigsaw", ages: 3...17, about: ["jigsaws", "jigsaw", "puzzles"]),
        .init(words: "try a science experiment in the kitchen", ages: 5...13, about: ["science", "experiments", "space", "volcanoes"]),
        .init(words: "go out on bikes or scooters", ages: 4...17, outdoors: true, minutes: 60, about: ["cycling", "bikes", "bike", "scooters", "scooting"]),
        .init(words: "take a ball to the park", ages: 3...17, outdoors: true, minutes: 60, about: ["football", "sport", "sports", "rugby", "cricket", "ball"]),
        .init(words: "go for a walk with a list of things to find", ages: 3...11, outdoors: true, minutes: 60, about: ["nature", "walks", "walking", "outdoors", "woods", "birds"]),
        .init(words: "take a picnic somewhere green", outdoors: true, minutes: 90, warmest: 14, about: ["picnics", "picnic", "outdoors"]),
        .init(words: "go to the playground", ages: 1...11, outdoors: true, minutes: 60, about: ["playground", "playgrounds", "swings", "slides", "park"]),
        .init(words: "plant something in a pot or the garden", ages: 3...17, outdoors: true, warmest: 8, about: ["gardening", "garden", "flowers", "plants"]),
        .init(words: "play with water in the garden", ages: 1...10, outdoors: true, warmest: 20, about: ["water", "swimming"]),
        .init(words: "go and see the ducks", ages: 0...7, outdoors: true, about: ["animals", "ducks", "birds"]),
        .init(words: "go for a long walk and stop for coffee", outdoors: true, adultsOnly: true, minutes: 90, about: ["walks", "walking", "coffee", "outdoors", "nature"]),
        .init(words: "cook something you've never made", adultsOnly: true, minutes: 75, about: ["cooking", "food", "baking"]),
        .init(words: "put a record on and read for an hour", adultsOnly: true, minutes: 60, about: ["books", "reading", "music"])
    ]
}

public enum FreeTimeAnswer {
    static let show = 3

    /// The ideas that suit exactly these people, the best first, each with whose like it came from.
    /// - Parameters:
    ///   - outdoors: only ideas for outside, or only for home. Nil for either.
    ///   - most: how many, at most.
    static func ideas(for going: [FamilyProfile], start: Date, end: Date, weather: WeatherDay?, outdoors: Bool? = nil, most: Int = show,
                      calendar: Calendar) -> [(words: String, because: String?)] {
        let minutes = Int(end.timeIntervalSince(start) / 60)
        let children = going.filter { $0.stage == .child }
        // A different few to start from each day, so the same three aren't said every week.
        let turn = calendar.ordinality(of: .day, in: .era, for: start) ?? 0
        let count = FreeTimeIdea.all.count
        let scored = FreeTimeIdea.all.enumerated().compactMap { index, idea -> (words: String, because: String?, score: Double, place: Int)? in
            guard idea.minutes <= minutes, outdoors.map({ $0 == idea.outdoors }) ?? true, !(idea.adultsOnly && !children.isEmpty) else { return nil }
            var score = 0.0
            for child in children {
                // With no birth year, taken for the middle of childhood.
                guard idea.ages.contains(child.age(on: start, calendar: calendar) ?? 7) else { return nil }
            }
            if let weather {
                if idea.outdoors, weather.rainChance >= 50 || idea.warmest.map({ weather.high < $0 }) ?? false { return nil }
                if weather.rainChance < 30, weather.high >= 8 { score += idea.outdoors ? 1.5 : 0 }
            } else if idea.warmest != nil {
                return nil
            }
            var likes: [String] = []
            for person in going {
                if person.dislikes.contains(where: { says($0.text, idea) }) { score -= 5 }
                guard let like = person.likes.first(where: { says($0.text, idea) }) else { continue }
                score += 3
                likes.append("\(person.name) likes \(like.text)")
            }
            guard score > -5 else { return nil }
            return (idea.words, likes.isEmpty ? nil : Recipients.list(likes), score, (index + turn) % count)
        }.sorted { $0.score != $1.score ? $0.score > $1.score : $0.place < $1.place }
        return scored.prefix(most).map { ($0.words, $0.because) }
    }

    private static func says(_ tag: String, _ idea: FreeTimeIdea) -> Bool { !idea.about.isDisjoint(with: EventNeeds.words(tag)) }

    /// - Parameters:
    ///   - free: who the calendar shows as free then, or nil when Inglenook may not read it.
    ///   - people: everyone with a profile.
    public static func words(_ question: FreeTimeQuestion, people: [FamilyProfile], free: [UUID]?, weather: WeatherDay?, now: Date,
                             calendar: Calendar) -> String {
        let asked = people.filter { question.who.isEmpty || question.who.contains($0.id) }
        let able = free.map { ids in asked.filter { ids.contains($0.id) } } ?? asked
        let day = DiaryAnswer.dayName(question.start, now: now, calendar: calendar)
        let on = ["today", "tomorrow"].contains(day) ? day : "on " + day
        let when = "\(on), \(clock(question.start, calendar)) to \(clock(question.end, calendar))"
        var parts: [String] = []
        if asked.isEmpty {
            parts.append("Some ideas \(when).")
        } else if free == nil {
            parts.append("Inglenook can't see the calendar, so this is for \(Recipients.list(asked.map(\.name))) \(when).")
        } else if able.isEmpty {
            parts.append("\(asked.count == 1 ? asked[0].name + " looks" : "Everyone looks") busy \(when).")
        } else if able.count == people.count, able.count > 2 {
            parts.append("Everyone looks free \(when).")
        } else {
            parts.append("\(Recipients.list(able.map(\.name))) \(able.count == 1 ? "looks" : "look") free \(when).")
        }
        if let weather {
            parts.append(weather.rainChance >= 50 ? "Rain is likely, \(weather.high)°." : "\(weather.words), \(weather.high)°.")
        }
        let found = ideas(for: able.isEmpty ? asked : able, start: question.start, end: question.end, weather: weather, calendar: calendar)
        if !found.isEmpty {
            let said = found.map { $0.words + ($0.because.map { " (\($0))" } ?? "") }
            let all = said.count == 1 ? said[0] : said.dropLast().joined(separator: ", ") + " or " + said[said.count - 1]
            parts.append(able.isEmpty && !asked.isEmpty ? "For another time, you could \(all)." : "You could \(all).")
        }
        parts.append("Days out has places to go.")
        return parts.joined(separator: " ")
    }

    private static func clock(_ date: Date, _ calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }
}
