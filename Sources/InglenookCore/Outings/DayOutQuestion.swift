import Foundation

// "What shall we do on Saturday?", "Something small today" and "What can we do at home this afternoon?"
// (Michael, 30 Dec 2026), and what is said next: "Plan that one", "The next", "Something smaller". Read by plain
// code, and only when every word of it is understood. The day and the people are `FreeTimeQuestion`'s.

public struct DayOutQuestion: Sendable, Hashable {
    public var time: FreeTimeQuestion
    /// Said in the question. Nil when it wasn't, and then the time there is decides.
    public var size: DayOutSize?

    /// Shorter than this, or later in the day, isn't offered a whole day out.
    static let wholeDay = 180
    static let lastStart = 14

    /// Words that ask for something small, longest first.
    private static let sizes: [(words: String, size: DayOutSize, keeps: String)] = [
        ("something small to do", .nearby, "something to do"), ("something to do at home", .home, "something to do"),
        ("for an hour or so", .nearby, ""), ("for an hour or two", .nearby, ""), ("an hour nearby", .nearby, ""), ("for an hour", .nearby, ""),
        ("without going out", .home, ""), ("without going far", .nearby, ""), ("in the house", .home, ""), ("round here", .nearby, ""),
        ("around here", .nearby, ""), ("near home", .nearby, ""), ("close to home", .nearby, ""), ("close by", .nearby, ""), ("nearby", .nearby, ""),
        ("at home", .home, ""), ("indoors", .home, "")
    ]

    public static func read(_ text: String, people: [FamilyProfile] = [], now: Date, calendar: Calendar) -> DayOutQuestion? {
        guard text.count <= 120 else { return nil }
        var line = text.lowercased(), size: DayOutSize?
        for entry in sizes {
            let pattern = "\\b" + entry.words + "\\b"
            guard line.range(of: pattern, options: .regularExpression) != nil else { continue }
            line = line.replacingOccurrences(of: pattern, with: entry.keeps, options: .regularExpression)
            size = size ?? entry.size
        }
        if let time = FreeTimeQuestion.read(line, people: people, now: now, calendar: calendar) { return DayOutQuestion(time: time, size: size) }
        // "What can we do at home?" is about now. On its own, "What can we do?" could be about anything.
        guard size != nil else { return nil }
        let today = line.replacingOccurrences(of: "?", with: "") + " today"
        return FreeTimeQuestion.read(today, people: people, now: now, calendar: calendar).map { DayOutQuestion(time: $0, size: size) }
    }

    /// Long enough, and early enough, for somewhere to go.
    public func isBig(calendar: Calendar) -> Bool {
        size == nil && time.end.timeIntervalSince(time.start) >= Double(Self.wholeDay) * 60 && calendar.component(.hour, from: time.start) <= Self.lastStart
    }
}

/// What was said to "Shall I plan that one, or hear the next?".
public enum DayOutReply: Sendable, Hashable {
    case plan, next, smaller, stop

    private static let phrases: [DayOutReply: Set<String>] = [
        .plan: ["yes", "yes please", "yeah", "yep", "ok", "okay", "sure", "go on then", "sounds good", "that sounds good", "plan it", "plan that", "plan that one",
                "plan this one", "yes plan it", "yes plan that", "yes plan that one", "that one", "go with that", "go with that one", "go with this one", "we will do that",
                "lets do that", "lets do that one", "lets go there", "do that one"],
        .next: ["no", "next", "next one", "the next", "the next one", "hear the next", "hear the next one", "no the next one", "no the next", "another", "another one",
                "anything else", "what else", "something else", "not that one", "no something else"],
        .smaller: ["something smaller", "something small", "something nearer", "something nearby", "something at home", "nobody wants a big day"],
        .stop: ["never mind", "leave it", "none of them", "none of those", "stop", "no thanks", "no thank you", "not now", "that is all"]
    ]

    public static func read(_ said: String) -> DayOutReply? {
        guard said.count <= 60 else { return nil }
        var words = said.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "that's", with: "that is")
            .replacingOccurrences(of: "we'll", with: "we will").replacingOccurrences(of: "'", with: "")
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
        if words.count > 1, words.last == "please", words != ["yes", "please"] { words.removeLast() }
        let line = words.joined(separator: " ")
        return phrases.first { $0.value.contains(line) }?.key
    }
}

// MARK: Something small

/// Something to do at home or close by, with the same shape as a day out: when, why, what you need, the cost.
/// Nothing is looked up for one.
public struct SmallDay: Sendable, Hashable, Identifiable {
    public let title: String
    public let isOutdoors: Bool
    public let start: Date
    public let minutes: Int
    /// "Sam likes baking", when it came from a like.
    public let because: String?
    public let need: [String]
    /// About food, when someone going has an allergy.
    public let check: String?
    public var id: String { title }

    public static let show = 3

    /// What each idea needs, by its words in `FreeTimeIdea`. Things most homes have, or nothing.
    static let needs: [String: [String]] = [
        "bake something together": ["Flour, butter, sugar and eggs"],
        "make pizza from scratch": ["Bread flour and yeast", "Cheese and tomato"],
        "play a board game or cards": ["A game or a pack of cards"],
        "build a den with blankets": ["Blankets and pegs"],
        "paint or draw at the table": ["Paper, and pens or paint"],
        "build something big from bricks": ["Every brick you have"],
        "watch a film with popcorn": ["Popcorn"],
        "set a treasure hunt round the house": ["Paper for the clues"],
        "read a story aloud, taking turns": ["A good book"],
        "put on a puppet or magic show": ["Socks for puppets"],
        "have a kitchen disco": ["Music"],
        "do a jigsaw": ["A jigsaw"],
        "try a science experiment in the kitchen": ["Bicarbonate of soda and vinegar"],
        "go out on bikes or scooters": ["Bikes or scooters", "Helmets", "Water"],
        "take a ball to the park": ["A ball", "Water"],
        "go for a walk with a list of things to find": ["A list of ten things", "A bag for treasures"],
        "take a picnic somewhere green": ["A picnic and a blanket"],
        "go to the playground": ["Water and snacks"],
        "plant something in a pot or the garden": ["A pot, compost and seeds"],
        "play with water in the garden": ["Bowls and cups", "Towels"],
        "go and see the ducks": ["Oats or peas for the ducks"],
        "go for a long walk and stop for coffee": ["Good shoes"],
        "cook something you've never made": ["A recipe"],
        "put a record on and read for an hour": ["A good book"]
    ]
    private static let food = ["bake", "pizza", "cook", "popcorn", "picnic"]

    /// The ideas for outside close by, or for home, the best first. Wet or cold, nothing outside is offered.
    /// - Parameter skipping: ones shown already, by title.
    public static func ideas(_ size: DayOutSize, for going: [FamilyProfile], start: Date, end: Date, weather: WeatherDay?, skipping: Set<String> = [],
                             calendar: Calendar) -> [SmallDay] {
        let allergies = going.flatMap(\.allergies).map(\.text)
        let found = FreeTimeAnswer.ideas(for: going, start: start, end: end, weather: weather, outdoors: size == .home ? false : true,
                                         most: FreeTimeIdea.all.count, calendar: calendar)
        let days = found.compactMap { idea -> SmallDay? in
            guard let known = FreeTimeIdea.all.first(where: { $0.words == idea.words }) else { return nil }
            let isFood = food.contains { idea.words.contains($0) } && !allergies.isEmpty
            return SmallDay(title: idea.words.prefix(1).uppercased() + idea.words.dropFirst(), isOutdoors: known.outdoors, start: start, minutes: known.minutes,
                            because: idea.because, need: needs[idea.words] ?? [],
                            check: isFood ? "Allergies going: \(Recipients.list(unique(allergies))). Check every packet." : nil)
        }
        return Array(days.filter { !skipping.contains($0.title) }.prefix(show))
    }

    private static func unique(_ words: [String]) -> [String] {
        var seen = Set<String>()
        return words.filter { seen.insert(ProfileText.folded($0)).inserted }
    }

    /// "Take a ball to the park, because Sam likes football. You need a ball."
    public var spoken: String {
        let why = because.map { ", because \($0)" } ?? ""
        let bring = need.first.map { " You need \($0.prefix(1).lowercased() + $0.dropFirst())." } ?? ""
        return "\(title)\(why).\(bring)"
    }
}
