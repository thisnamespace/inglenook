import Foundation

// Something to make at home (Michael, 30 Dec 2026): easy crafts from what is in already, so nobody has to go
// shopping first. A set written for Inglenook, picked by plain code from who is home, the time there is, the mess
// anyone will put up with and what the family has in. No brain and no network (rule 12). `CraftSafety` holds the
// rules by age, for these and for one a brain thinks of.

/// Something a craft needs, that a family can say it usually has in.
public enum CraftMaterial: String, Codable, Sendable, CaseIterable, Identifiable {
    case paper, card, crayons, paint, brushes, glue, tape, scissors, string, wool, chalk
    case boxes, tubes, eggBoxes, newspaper, magazines, bottle, paperPlates, foil, sponge, cottonWool, socks, torch
    case flour, salt, oil, foodColouring, bicarbonate, vinegar, washingUpLiquid, pasta, fruit, yoghurt, biscuits, icingSugar
    case leaves, sticks, stones

    public var id: String { rawValue }

    /// As it reads in a list, and on the shopping list.
    public var name: String {
        switch self {
        case .crayons: "crayons or pens"
        case .boxes: "cardboard boxes"
        case .tubes: "loo roll tubes"
        case .eggBoxes: "egg boxes"
        case .magazines: "old magazines"
        case .bottle: "a plastic bottle"
        case .paperPlates: "paper plates"
        case .cottonWool: "cotton wool"
        case .socks: "old socks"
        case .torch: "a torch"
        case .foodColouring: "food colouring"
        case .bicarbonate: "bicarbonate of soda"
        case .washingUpLiquid: "washing up liquid"
        case .pasta: "dried pasta"
        case .icingSugar: "icing sugar"
        case .oil: "cooking oil"
        case .yoghurt: "plain yoghurt"
        case .biscuits: "plain biscuits"
        default: rawValue
        }
    }

    /// Other ways to say it.
    var words: [String] {
        switch self {
        case .paper: ["paper", "drawing paper", "plain paper"]
        case .card: ["card", "coloured card"]
        case .crayons: ["crayons", "pens", "felt tips", "felt pens", "pencils", "colouring pencils", "crayons or pens"]
        case .paint: ["paint", "paints", "poster paint"]
        case .brushes: ["brushes", "paintbrushes", "paint brushes"]
        case .glue: ["glue", "glue sticks", "a glue stick", "pva", "pva glue"]
        case .tape: ["tape", "sticky tape", "sellotape", "masking tape"]
        case .scissors: ["scissors", "safety scissors"]
        case .boxes: ["boxes", "cardboard boxes", "cardboard", "a box"]
        case .tubes: ["tubes", "loo roll tubes", "loo rolls", "toilet roll tubes", "cardboard tubes", "kitchen roll tubes"]
        case .newspaper: ["newspaper", "newspapers", "old newspaper"]
        case .magazines: ["magazines", "old magazines"]
        case .bottle: ["a plastic bottle", "plastic bottles", "plastic bottle"]
        case .sponge: ["sponge", "sponges", "a sponge"]
        case .socks: ["socks", "old socks"]
        case .torch: ["a torch", "torch"]
        case .foil: ["foil", "tin foil", "kitchen foil"]
        case .bicarbonate: ["bicarbonate of soda", "bicarbonate", "bicarb", "baking soda"]
        case .washingUpLiquid: ["washing up liquid", "washing-up liquid"]
        default: [rawValue, name]
        }
    }

    public enum Group: String, CaseIterable, Identifiable, Sendable {
        case drawing, saved, kitchen, outside

        public var id: String { rawValue }
        public var label: String {
            switch self {
            case .drawing: "Drawing and sticking"
            case .saved: "Round the house"
            case .kitchen: "From the kitchen"
            case .outside: "From outside"
            }
        }
    }

    public var group: Group {
        switch self {
        case .paper, .card, .crayons, .paint, .brushes, .glue, .tape, .scissors, .string, .wool, .chalk: .drawing
        case .boxes, .tubes, .eggBoxes, .newspaper, .magazines, .bottle, .paperPlates, .foil, .sponge, .cottonWool, .socks, .torch: .saved
        case .flour, .salt, .oil, .foodColouring, .bicarbonate, .vinegar, .washingUpLiquid, .pasta, .fruit, .yoghurt, .biscuits, .icingSugar: .kitchen
        case .leaves, .sticks, .stones: .outside
        }
    }

    /// Picked up or saved rather than bought, so it is never put on a shopping list.
    public var isBought: Bool { group != .outside && ![.boxes, .tubes, .eggBoxes, .newspaper, .magazines, .bottle, .socks].contains(self) }

    /// The one meant, as a person or a brain writes it: "some PVA glue".
    public static func named(_ text: String) -> CraftMaterial? {
        var line = ProfileText.folded(text).trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        for lead in ["some ", "any ", "the ", "our ", "more "] where line.hasPrefix(lead) { line = String(line.dropFirst(lead.count)) }
        return allCases.first { $0.words.contains(line) || $0.name == line }
    }
}

public enum CraftMess: Int, Codable, Sendable, CaseIterable, Identifiable, Comparable {
    case clean, little, lots

    public var id: Int { rawValue }
    public static func < (lhs: CraftMess, rhs: CraftMess) -> Bool { lhs.rawValue < rhs.rawValue }

    /// How it reads on a card.
    public var label: String {
        switch self {
        case .clean: "No mess"
        case .little: "Some mess"
        case .lots: "Lots of mess"
        }
    }
}

/// Something to make.
public struct Craft: Codable, Sendable, Hashable, Identifiable {
    public static let mostSteps = 6

    public var id: String
    public var name: String
    /// The youngest it is written for, and the oldest who tends to enjoy it.
    public var youngest: Int
    public var oldest: Int
    public var minutes: Int
    public var mess: CraftMess
    public var isOutdoors: Bool
    public var needs: [CraftMaterial]
    /// Anything else, in words: only a brain's idea has these.
    public var alsoNeeds: [String]
    public var steps: [String]
    /// What a grown-up must do, beyond what `CraftSafety` adds for cutting and heat.
    public var grownUp: String?
    /// It is made to be eaten.
    public var isFood: Bool
    /// The brain that thought of it. Nil for Inglenook's own.
    public var by: String?

    public init(id: String, name: String, ages: ClosedRange<Int>, minutes: Int, mess: CraftMess, isOutdoors: Bool = false, needs: [CraftMaterial],
                alsoNeeds: [String] = [], steps: [String], grownUp: String? = nil, isFood: Bool = false, by: String? = nil) {
        self.id = id
        self.name = name
        youngest = ages.lowerBound
        oldest = ages.upperBound
        self.minutes = minutes
        self.mess = mess
        self.isOutdoors = isOutdoors
        self.needs = needs
        self.alsoNeeds = alsoNeeds
        self.steps = Array(steps.prefix(Self.mostSteps))
        self.grownUp = grownUp
        self.isFood = isFood
        self.by = by
    }

    /// "Paper, crayons or pens and tape."
    public var needWords: String {
        let all = Recipients.list(needs.map(\.name) + alsoNeeds)
        return all.isEmpty ? "Nothing." : all.prefix(1).uppercased() + all.dropFirst() + "."
    }

    /// Every word of it, for the safety rules to read.
    var allWords: String { ([name] + needs.map(\.name) + alsoNeeds + steps + [grownUp ?? ""]).joined(separator: ". ") }
}

/// One that was made, for "How was it?" and so it isn't offered again too soon.
public struct CraftMade: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var craft: String
    public var name: String
    /// "2027-05-01".
    public var day: String
    public var rating: OutingRating?
    /// Answered or skipped: it is asked once.
    public var asked: Bool

    public init(id: UUID = UUID(), craft: String, name: String, day: String, rating: OutingRating? = nil, asked: Bool = false) {
        self.id = id
        self.craft = craft
        self.name = name
        self.day = day
        self.rating = rating
        self.asked = asked
    }
}

/// What the family has in, what they have made and what they kept. With the days out, in the vault.
public struct CraftBook: Codable, Sendable, Equatable {
    public static let mostMade = 200
    public static let mostKept = 60

    /// They have said what is usually in, so ideas can go by it.
    public private(set) var hasSaid = false
    public private(set) var have: [CraftMaterial] = []
    /// The most mess anyone will put up with.
    public var mostMess = CraftMess.little
    /// Newest last.
    public private(set) var made: [CraftMade] = []
    /// A brain's ideas, kept on a tap.
    public private(set) var kept: [Craft] = []

    public init() {}

    enum CodingKeys: String, CodingKey { case hasSaid, have, mostMess, made, kept }

    /// A material, or an idea, this build doesn't know is left out and the rest kept.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hasSaid = (try? c.decodeIfPresent(Bool.self, forKey: .hasSaid)) ?? false
        have = (try? c.decodeIfPresent([Lenient<CraftMaterial>].self, forKey: .have))?.compactMap(\.value) ?? []
        mostMess = (try? c.decodeIfPresent(CraftMess.self, forKey: .mostMess)) ?? .little
        made = (try? c.decodeIfPresent([Lenient<CraftMade>].self, forKey: .made))?.compactMap(\.value) ?? []
        kept = (try? c.decodeIfPresent([Lenient<Craft>].self, forKey: .kept))?.compactMap(\.value) ?? []
    }

    public mutating func say(_ material: CraftMaterial, isIn: Bool) {
        hasSaid = true
        have.removeAll { $0 == material }
        if isIn { have.append(material) }
    }

    public mutating func note(_ one: CraftMade) {
        made.append(one)
        if made.count > Self.mostMade { made.removeFirst(made.count - Self.mostMade) }
    }

    public mutating func rate(_ id: CraftMade.ID, _ rating: OutingRating?) {
        guard let index = made.firstIndex(where: { $0.id == id }) else { return }
        made[index].rating = rating
        made[index].asked = true
    }

    public mutating func forget(_ id: CraftMade.ID) { made.removeAll { $0.id == id } }

    /// Keeps a brain's idea. One Inglenook wrote needs no keeping.
    public mutating func keep(_ craft: Craft) {
        guard craft.by != nil else { return }
        kept.removeAll { $0.id == craft.id }
        kept.append(craft)
        if kept.count > Self.mostKept { kept.removeFirst(kept.count - Self.mostKept) }
    }

    public mutating func drop(_ id: Craft.ID) { kept.removeAll { $0.id == id } }

    /// The one to ask "How was it?" about: made earlier today or in the last week, and not asked yet.
    public func toAsk(now: Date, calendar: Calendar) -> CraftMade? {
        let today = MealDay.stamp(now, calendar: calendar), evening = calendar.component(.hour, from: now) >= 17
        guard let oldest = calendar.date(byAdding: .day, value: -7, to: now).map({ MealDay.stamp($0, calendar: calendar) }) else { return nil }
        return made.last { !$0.asked && $0.day >= oldest && ($0.day < today || ($0.day == today && evening)) }
    }
}

// MARK: Picking

/// One idea, with what isn't in.
public struct CraftIdea: Sendable, Hashable, Identifiable {
    public let craft: Craft
    /// What it needs that the family hasn't said is in. Empty when they haven't said.
    public let missing: [CraftMaterial]
    /// The lines that go with it for these children (`CraftSafety`).
    public let safety: [String]
    public var id: Craft.ID { craft.id }

    public init(craft: Craft, missing: [CraftMaterial], safety: [String]) {
        self.craft = craft
        self.missing = missing
        self.safety = safety
    }

    /// "Everything is in.", or "Needs one thing: glue."
    public var missingWords: String {
        let names = missing.map(\.name) + craft.alsoNeeds
        switch names.count {
        case 0: return "Everything is in."
        case 1: return "Needs one thing: \(names[0])."
        default: return "Needs two things: \(Recipients.list(names))."
        }
    }
}

public enum CraftPicker {
    public static let show = 3
    /// More than this to get and it isn't offered: nobody is sent shopping for a craft.
    public static let mostMissing = 2
    static let againAfterDays = 28

    /// Up to three that every child here can do safely, what needs nothing bought first.
    /// - Parameters:
    ///   - children: who is home. Empty for no children in People, where nothing is ruled out by age.
    ///   - skipping: ones shown already, for "Something else".
    public static func ideas(for children: [FamilyProfile], minutes: Int, mess: CraftMess, weather: WeatherDay?, book: CraftBook, skipping: Set<Craft.ID> = [],
                             now: Date, calendar: Calendar) -> [CraftIdea] {
        let today = calendar.startOfDay(for: now), turn = calendar.ordinality(of: .day, in: .era, for: now) ?? 0
        let all = CraftSet.all + book.kept, count = max(all.count, 1)
        let found = all.enumerated().compactMap { index, craft -> (idea: CraftIdea, score: Double, place: Int)? in
            guard !skipping.contains(craft.id), craft.minutes <= minutes, craft.mess <= mess, CraftSafety.suits(craft, children: children, on: now, calendar: calendar) else { return nil }
            if craft.isOutdoors, let weather, weather.rainChance >= 50 || weather.high < 6 { return nil }
            let missing = book.hasSaid ? craft.needs.filter { !book.have.contains($0) } : []
            guard missing.count + craft.alsoNeeds.count <= mostMissing else { return nil }
            var score = Double(missing.count + craft.alsoNeeds.count) * -10
            let before = book.made.filter { $0.craft == craft.id }
            if let last = before.last {
                let isLoved = last.rating == .loved
                if !isLoved, let day = MealDay.date(last.day, calendar: calendar), DueRules.daysBetween(day, today, calendar) < againAfterDays { return nil }
                score += isLoved ? 2 : last.rating == .notForMe ? -6 : -1
            }
            for child in children {
                let age = CraftSafety.age(child, on: now, calendar: calendar)
                // An older one may still like it, but one made for their age comes first.
                if age > craft.oldest { score -= 3 }
                if child.likes.contains(where: { !Set(EventNeeds.words($0.text)).isDisjoint(with: EventNeeds.words(craft.allWords)) }) { score += 2 }
            }
            return (CraftIdea(craft: craft, missing: missing, safety: CraftSafety.lines(for: craft, children: children, on: now, calendar: calendar)), score, (index + turn) % count)
        }
        return found.sorted { $0.score != $1.score ? $0.score > $1.score : $0.place < $1.place }.prefix(show).map(\.idea)
    }
}
