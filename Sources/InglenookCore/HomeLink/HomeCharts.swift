import Foundation

// The sticker charts on the children's frames at home, for a linked adult's own phone (30 Dec 2026). They belong to the
// home: Home Assistant keeps them, and this phone reads them when someone looks and keeps none of it. They aren't the
// chores in Reminders or the stars Inglenook keeps, and nothing is copied from one to the other.
//
// One child at a time. Nothing here adds children up or puts one beside another, and a day with no sticker is never
// mentioned. No brain is told any of it.

/// One chore on a chart, with the week's stickers, Monday first.
public struct HomeChartChore: Codable, Sendable, Hashable {
    public var text: String
    /// The last sticker given for each day, or nil.
    public var week: [String?]
    /// It earns a sticker each time, and not only one a day.
    public var often: Bool
    /// How many stickers each day has.
    public var many: [Int]

    public init(text: String, week: [String?] = [], often: Bool = false, many: [Int] = []) {
        self.text = text
        self.week = Self.seven(week, nil)
        self.often = often
        self.many = Self.seven(many, 0)
    }

    enum CodingKeys: String, CodingKey { case text, week, often, many }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let text = HomeLinkText.line(try c.decode(String.self, forKey: .text), most: 60)
        guard !text.isEmpty else { throw HomeLinkError.unreadable }
        self.init(text: text, week: (try? c.decodeIfPresent([String?].self, forKey: .week)) ?? [],
                  often: (try? c.decodeIfPresent(Bool.self, forKey: .often)) ?? false,
                  many: (try? c.decodeIfPresent([Int].self, forKey: .many)) ?? [])
    }

    private static func seven<Value>(_ values: [Value], _ none: Value) -> [Value] {
        Array((values + Array(repeating: none, count: 7)).prefix(7))
    }
}

/// Something a child is saving stickers for.
public struct HomePresent: Codable, Sendable, Hashable {
    public static let fewest = 3, mostStickers = 30, most = 6, longest = 40

    /// The home's own. Nil for a new one.
    public var id: String?
    public var name: String
    public var goal: Int

    public init(id: String? = nil, name: String, goal: Int) {
        self.id = id
        self.name = name
        self.goal = goal
    }
}

/// One child's chart, as the home answered.
public struct HomeChart: Decodable, Sendable, Hashable, Identifiable {
    public var id: String
    public var name: String
    /// This week's days, Monday first, as "2026-12-28".
    public var days: [String]
    public var today: String
    public var chores: [HomeChartChore]
    /// Swapped out since, with stickers on them this week.
    public var before: [HomeChartChore]
    /// Chores they have had, to swap back in.
    public var known: [String]
    public var theme: String
    public var goal: Int
    /// Every sticker on the way to the present, oldest first.
    public var path: [String]
    /// Picked most, first.
    public var liked: [String]
    public var presents: [HomePresent]

    enum CodingKeys: String, CodingKey { case id, name, days, today, chores, before, known, theme, goal, path, liked, presents }

    private struct Known: Decodable { var text: String }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func list<Value: Decodable>(_ key: CodingKeys, _ type: Value.Type, _ most: Int) -> [Value] {
            Array(((try? c.decodeIfPresent([Lenient<Value>].self, forKey: key)) ?? []).compactMap(\.value).prefix(most))
        }
        id = try c.decode(String.self, forKey: .id)
        name = HomeLinkText.line(try c.decode(String.self, forKey: .name), most: 40)
        days = list(.days, String.self, 7)
        today = (try? c.decodeIfPresent(String.self, forKey: .today)) ?? days.last ?? ""
        chores = list(.chores, HomeChartChore.self, 20)
        before = list(.before, HomeChartChore.self, 40)
        known = list(.known, Known.self, 40).map { HomeLinkText.line($0.text, most: 60) }.filter { !$0.isEmpty }
        theme = (try? c.decodeIfPresent(String.self, forKey: .theme)) ?? ""
        goal = min(max((try? c.decodeIfPresent(Int.self, forKey: .goal)) ?? 10, 1), 200)
        path = list(.path, String.self, 400)
        liked = list(.liked, String.self, 12)
        presents = list(.presents, HomePresent.self, 20).map { HomePresent(id: $0.id, name: HomeLinkText.line($0.name, most: 60), goal: $0.goal) }
        guard !id.isEmpty, id.utf8.count <= 64, !name.isEmpty else { throw HomeLinkError.unreadable }
    }

    // MARK: What a screen shows

    /// The days a sticker can be for: this week's up to today.
    public var openDays: [String] { days.filter { $0 <= today } }

    public struct Row: Sendable, Hashable, Identifiable {
        public var text: String
        /// The last one given that day.
        public var sticker: String?
        public var many: Int
        public var often: Bool
        /// False for one swapped out since: its sticker can only be taken back.
        public var isOnTheChart: Bool
        public var id: String { text }

        /// Another can be given on that day.
        public var takesAnother: Bool { isOnTheChart && often && many > 0 && many < HomeChart.mostADay }
    }

    static let mostADay = 8

    /// The chores for one day. One with no sticker is only a chore: nothing says so.
    public func rows(on day: String) -> [Row] {
        guard let index = days.firstIndex(of: day) else { return [] }
        let now = chores.map { Row(text: $0.text, sticker: $0.week[index], many: $0.many[index], often: $0.often, isOnTheChart: true) }
        let gone = before.filter { $0.week[index] != nil }.map { Row(text: $0.text, sticker: $0.week[index], many: $0.many[index], often: false, isOnTheChart: false) }
        return now + gone
    }

    /// What they are saving for now.
    public var present: HomePresent? { presents.first }
    public var isEarned: Bool { path.count >= goal }

    /// "4 of 10 stickers towards Swimming."
    public var pathLine: String {
        let what = present.map { " towards \($0.name)" } ?? ""
        return isEarned ? "All \(goal) stickers\(what)." : "\(path.count) of \(goal) stickers\(what)."
    }
}

/// A sticker of the family's own, kept by the home.
public struct HomeOwnSticker: Codable, Sendable, Hashable, Identifiable {
    /// As the home takes one: a small PNG, at most this big either way and in all.
    public static let side = 512, mostBytes = 180_000, most = 60, longestName = 30

    public var id: String
    public var name: String

    /// The name the home knows one of this phone's drawings by. It is the drawing's own, so sending it again changes it and
    /// doesn't add another.
    public static func id(for drawing: UUID) -> String { "own-" + drawing.uuidString.lowercased() }

    static func isOne(_ id: String) -> Bool {
        id.hasPrefix("own-") && (12...44).contains(id.utf8.count) && id.dropFirst(4).utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }
    }
}

/// Every chart, and what can go on one.
public struct HomeCharts: Decodable, Sendable, Equatable {
    /// As the home has them set up, which is no order of merit.
    public var children: [HomeChart]
    /// The names of the stickers the home can draw.
    public var stickers: Set<String>
    public var own: [HomeOwnSticker]
    public var themes: [String]
    public var result: HomeResult?

    enum CodingKeys: String, CodingKey { case children, stickers, own, themes, result }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        children = Array(try c.decode([Lenient<HomeChart>].self, forKey: .children).compactMap(\.value).prefix(12))
        stickers = Set(((try? c.decodeIfPresent([String: [String]].self, forKey: .stickers)) ?? [:]).values.flatMap { $0 })
        own = Array(((try? c.decodeIfPresent([Lenient<HomeOwnSticker>].self, forKey: .own)) ?? []).compactMap(\.value).filter { HomeOwnSticker.isOne($0.id) }
            .map { HomeOwnSticker(id: $0.id, name: HomeLinkText.line($0.name, most: 60)) }.prefix(HomeOwnSticker.most))
        themes = (try? c.decodeIfPresent([String].self, forKey: .themes)) ?? []
        result = try? c.decodeIfPresent(HomeResult.self, forKey: .result)
    }

    public func chart(_ id: String) -> HomeChart? { children.first { $0.id == id } }

    /// Whether the home can put it on a chart.
    public func draws(_ sticker: String) -> Bool { stickers.contains(sticker) || own.contains { $0.id == sticker } }

    /// What VoiceOver says for a sticker on a chart. One nobody knows is drawn as a star.
    public func spoken(_ sticker: String, pack: StickerPack) -> String {
        own.first { $0.id == sticker }?.name ?? (pack.knows(sticker) ? StickerPack.spoken(sticker) : "star")
    }
}

/// One change to the charts. Each is somebody's own tap.
public enum HomeChartChange: Sendable, Equatable {
    case give(child: String, chore: String, sticker: String, day: String)
    case takeBack(child: String, chore: String, day: String)
    case chores(child: String, [String])
    case often(child: String, chore: String, Bool)
    case presents(child: String, [HomePresent])
    /// They have had their present, and start on the next.
    case given(child: String)
    case theme(child: String, String)
    /// One of the family's own, looked at by a grown-up a moment ago.
    case sticker(HomeStickerToSend)
    case forgetSticker(String)

    public static let mostChores = 6, longestChore = 40

    struct Body: Codable, Sendable {
        var once: String?
        var `do`: String
        var child: String?
        var chore: String?
        var sticker: String?
        var day: String?
        var chores: [String]?
        var often: Bool?
        var presents: [HomePresent]?
        var theme: String?
        var id: String?
        var name: String?
        var approved: Bool?
        var png: String?
    }

    private func body(once: String?) -> Body {
        switch self {
        case .give(let child, let chore, let sticker, let day):
            Body(once: once, do: "give", child: child, chore: chore, sticker: sticker, day: day)
        case .takeBack(let child, let chore, let day):
            Body(once: once, do: "take_back", child: child, chore: chore, day: day)
        case .chores(let child, let chores):
            Body(once: once, do: "chores", child: child, chores: chores)
        case .often(let child, let chore, let often):
            Body(once: once, do: "often", child: child, chore: chore, often: often)
        case .presents(let child, let presents):
            Body(once: once, do: "presents", child: child, presents: presents)
        case .given(let child):
            Body(once: once, do: "given", child: child)
        case .theme(let child, let theme):
            Body(once: once, do: "theme", child: child, theme: theme)
        case .sticker(let sticker):
            Body(once: once, do: "sticker", id: sticker.id, name: sticker.name, approved: true, png: HomeLinkSeal.text(sticker.png))
        case .forgetSticker(let id):
            Body(once: once, do: "forget_sticker", id: id)
        }
    }

    /// The same for the same change, to know it by if it is tapped again.
    public var key: String { HomeLinkSeal.hash((try? HomeLink.json().encode(body(once: nil))) ?? Data()) }

    /// The message, checked once more against the charts as they are.
    public func plain(once: String, in charts: HomeCharts) throws -> Data {
        try check(in: charts)
        return try HomeLink.json().encode(body(once: once))
    }

    private func check(in charts: HomeCharts) throws {
        func theirs(_ id: String) throws -> HomeChart {
            guard let found = charts.chart(id) else { throw HomeRefusal(HomeResult(ok: false, why: "no_such_child").words) }
            return found
        }
        let changed = HomeRefusal("The chart has changed, so nothing was done. Look again.")
        switch self {
        case .give(let child, let chore, let sticker, let day):
            let chart = try theirs(child)
            guard chart.openDays.contains(day), let row = chart.rows(on: day).first(where: { $0.text == chore && $0.isOnTheChart }) else { throw changed }
            guard charts.draws(sticker) else { throw HomeRefusal("Your home hasn't got that sticker.") }
            guard !row.often || row.many < HomeChart.mostADay else { throw HomeRefusal("That chore has \(HomeChart.mostADay) stickers for that day, the most there's room for.") }
        case .takeBack(let child, let chore, let day):
            guard try theirs(child).rows(on: day).contains(where: { $0.text == chore && $0.sticker != nil }) else { throw changed }
        case .chores(let child, let chores):
            _ = try theirs(child)
            guard !chores.isEmpty else { throw HomeRefusal("Leave at least one chore on the chart.") }
            guard chores.count <= Self.mostChores else { throw HomeRefusal("There's room for \(Self.mostChores) chores on the frame.") }
        case .often(let child, let chore, _):
            guard try theirs(child).chores.contains(where: { $0.text == chore }) else { throw changed }
        case .presents(let child, let presents):
            _ = try theirs(child)
            guard presents.count <= HomePresent.most else { throw HomeRefusal("There's room for \(HomePresent.most) presents.") }
            guard presents.allSatisfy({ !$0.name.isEmpty && (HomePresent.fewest...HomePresent.mostStickers).contains($0.goal) }) else {
                throw HomeRefusal("Each present needs a name, and from \(HomePresent.fewest) to \(HomePresent.mostStickers) stickers.")
            }
        case .given(let child):
            guard try theirs(child).isEarned else { throw changed }
        case .theme(let child, let theme):
            _ = try theirs(child)
            guard charts.themes.contains(theme) else { throw HomeRefusal("Your home hasn't got that theme.") }
        case .sticker:
            break
        case .forgetSticker(let id):
            guard charts.own.contains(where: { $0.id == id }) else { throw changed }
        }
    }

    /// Chores as typed: one line each, none empty and none twice.
    public static func tidied(_ chores: [String]) -> [String] {
        var seen = Set<String>()
        return chores.map { HomeLinkText.line($0, most: longestChore) }.filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }

    /// Presents as typed. One with no name is left out.
    public static func tidied(_ presents: [HomePresent]) -> [HomePresent] {
        presents.map { HomePresent(id: $0.id, name: HomeLinkText.line($0.name, most: HomePresent.longest), goal: $0.goal) }.filter { !$0.name.isEmpty }
    }
}

/// One of the family's own stickers, ready to go. It can be made only from a drawing a grown-up has just said yes to.
public struct HomeStickerToSend: Sendable, Equatable {
    public let id: String
    public let name: String
    public let png: Data

    /// - Parameter approved: the grown-up looked at this drawing on this screen and said to send it.
    public init(_ sticker: DrawnSticker, png: Data, approved: Bool) throws {
        guard approved else { throw HomeRefusal(HomeResult(ok: false, why: "not_approved").words) }
        guard png.starts(with: [0x89, 0x50, 0x4E, 0x47]), png.count <= HomeOwnSticker.mostBytes else { throw HomeRefusal(HomeResult(ok: false, why: "too_big").words) }
        id = HomeOwnSticker.id(for: sticker.id)
        name = HomeLinkText.words(sticker.words, most: HomeOwnSticker.longestName)
        self.png = png
    }
}

public enum HomeChartsAsk {
    struct Picture: Codable, Sendable {
        var `do` = "picture"
        var id: String
    }

    private struct PictureAnswer: Decodable { var picture: String? }

    public static func read() -> Data { Data("{}".utf8) }

    /// One of the family's own, as it will look on the frame. It changes nothing, so it has no word.
    public static func picture(_ id: String) throws -> Data { try HomeLink.json().encode(Picture(id: id)) }

    public static func picture(from plain: Data) throws -> Data? {
        try HomeLinkAnswer.read(PictureAnswer.self, from: plain).picture.flatMap(HomeLinkSeal.data)
    }
}
