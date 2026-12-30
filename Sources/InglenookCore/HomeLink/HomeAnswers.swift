import Foundation

// What the home says back when an ability is run (30 Dec 2026). An answer comes in a few fixed shapes, so the app can show
// and say any of them without knowing what they are about: a line, a list, one thing with a picture, a picture with a
// question, a figure, how far along something is, and a week. A shape this version doesn't know is passed over and said to
// be missing. A picture is a JPEG or a PNG inside the sealed answer, never an address to get one from.
//
// Answers are held in memory while they are looked at, and go when they are closed or Inglenook locks. None is kept.

/// A picture inside an answer.
public struct HomePicture: Sendable, Hashable {
    /// One picture, and every picture in an answer together. Asked for larger, one comes by itself.
    public static let most = 150_000, mostTogether = 180_000

    public let data: Data

    /// Nil for anything but a JPEG or a PNG of a size to show.
    public init?(_ data: Data) {
        let isJPEG = data.starts(with: [0xFF, 0xD8, 0xFF]), isPNG = data.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        guard isJPEG || isPNG, data.count <= Self.most else { return nil }
        self.data = data
    }

    init?(text: String) {
        guard text.utf8.count <= Self.most * 4 / 3 + 4, let data = HomeLinkSeal.data(text) else { return nil }
        self.init(data)
    }
}

/// One thing in an answer: a film, a download, a photo, a plant.
public struct HomeItem: Decodable, Sendable, Hashable, Identifiable {
    static let longestTitle = 100, longestNote = 200, mostKinds = 5, mostPeople = 12

    public var id: String
    public var title: String
    public var note: String?
    public var picture: HomePicture?
    /// Whose profile it was, by the home's id for them. Left out when it is everybody's.
    public var whose: String?
    /// What kind of thing it is, as somebody would say they like it: "space films".
    public var kinds: [String]
    /// The age it is for, such as 7.
    public var age: Int?
    public var minutes: Int?
    /// "2026-08-14".
    public var day: String?
    /// The last day, for something that lasts, such as a suggested album.
    public var until: String?
    public var place: String?
    /// How many it stands for.
    public var count: Int?
    /// Who the home knows is in a photo, by its ids for them.
    public var people: [HomePerson]
    /// For a photo: "photo", or what else it is, such as "screenshot". Anything but "photo" is never shown.
    public var type: String?
    /// For a photo: it is in an album both adults share.
    public var shared: Bool

    enum CodingKeys: String, CodingKey { case id, title, note, picture, whose, kinds, age, minutes, day, until, place, count, people, type, shared }

    public init(id: String, title: String, note: String? = nil, picture: HomePicture? = nil, whose: String? = nil, kinds: [String] = [], age: Int? = nil,
                minutes: Int? = nil, day: String? = nil, until: String? = nil, place: String? = nil, count: Int? = nil, people: [HomePerson] = [],
                type: String? = nil, shared: Bool = false) {
        self.id = id
        self.title = title
        self.note = note
        self.picture = picture
        self.whose = whose
        self.kinds = kinds
        self.age = age
        self.minutes = minutes
        self.day = day
        self.until = until
        self.place = place
        self.count = count
        self.people = people
        self.type = type
        self.shared = shared
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func words(_ key: CodingKeys, _ most: Int) -> String? {
            let line = HomeLinkText.line(((try? c.decodeIfPresent(String.self, forKey: key)) ?? nil) ?? "", most: most)
            return line.isEmpty ? nil : line
        }
        func day(_ key: CodingKeys) -> String? {
            let text = (try? c.decodeIfPresent(String.self, forKey: key)) ?? nil
            return text.flatMap { HomeAnswer.isDay($0) ? $0 : nil }
        }
        id = try c.decode(String.self, forKey: .id)
        title = words(.title, Self.longestTitle) ?? ""
        note = words(.note, Self.longestNote)
        picture = ((try? c.decodeIfPresent(String.self, forKey: .picture)) ?? nil).flatMap { HomePicture(text: $0) }
        whose = (try? c.decodeIfPresent(String.self, forKey: .whose)) ?? nil
        kinds = ((try? c.decodeIfPresent([Lenient<String>].self, forKey: .kinds)) ?? []).compactMap(\.value)
            .map { HomeLinkText.line($0, most: 24).lowercased() }.filter { !$0.isEmpty }.prefix(Self.mostKinds).map { $0 }
        age = ((try? c.decodeIfPresent(Int.self, forKey: .age)) ?? nil).flatMap { (0...21).contains($0) ? $0 : nil }
        minutes = ((try? c.decodeIfPresent(Int.self, forKey: .minutes)) ?? nil).flatMap { (1...10_000).contains($0) ? $0 : nil }
        self.day = day(.day)
        until = day(.until)
        place = words(.place, 60)
        count = ((try? c.decodeIfPresent(Int.self, forKey: .count)) ?? nil).flatMap { (0...1_000_000).contains($0) ? $0 : nil }
        people = ((try? c.decodeIfPresent([Lenient<HomePerson>].self, forKey: .people)) ?? []).compactMap(\.value)
            .map { HomePerson(id: $0.id, name: HomeLinkText.line($0.name, most: 40)) }.filter { HomeAbility.isID($0.id) }.prefix(Self.mostPeople).map { $0 }
        type = words(.type, 20)?.lowercased()
        shared = ((try? c.decodeIfPresent(Bool.self, forKey: .shared)) ?? nil) ?? false
        guard (1...HomeAbility.longestID).contains(id.utf8.count), !title.isEmpty || picture != nil || day(.day) != nil else { throw HomeLinkError.unreadable }
    }
}

/// A picture with a question about it. The home says what isn't known, and the app puts the words to it (`HomePhotoWords`).
public struct HomeQuestion: Sendable, Hashable, Identifiable {
    public enum About: String, Sendable, CaseIterable { case who, place = "where", what }

    public var about: About
    /// The photo it is about.
    public var photo: HomeItem
    /// How many people in it the home doesn't know.
    public var unknown: Int
    /// Whether one of those may be a child. Taken as yes unless the home says no.
    public var mayBeAChild: Bool

    public var id: String { photo.id }

    public init(about: About, photo: HomeItem, unknown: Int = 0, mayBeAChild: Bool = true) {
        self.about = about
        self.photo = photo
        self.unknown = unknown
        self.mayBeAChild = mayBeAChild
    }
}

public struct HomeFigure: Sendable, Hashable {
    public var name: String
    public var value: Double
    public var unit: String
    public var note: String?

    public init(name: String, value: Double, unit: String = "", note: String? = nil) {
        self.name = name
        self.value = value
        self.unit = unit
        self.note = note
    }

    /// "12.4 kWh".
    public var words: String { HomeAnswer.number(value) + (unit.isEmpty ? "" : unit == "%" ? "%" : " " + unit) }
}

public struct HomeProgress: Sendable, Hashable {
    public var name: String
    /// 0 to 100.
    public var done: Int
    public var note: String?

    public init(name: String, done: Int, note: String? = nil) {
        self.name = name
        self.done = done
        self.note = note
    }
}

public struct HomeWeekDay: Sendable, Hashable, Identifiable {
    public var day: String
    public var items: [HomeItem]
    public var id: String { day }

    public init(day: String, items: [HomeItem]) {
        self.day = day
        self.items = items
    }
}

/// One part of an answer.
public enum HomeShape: Sendable, Hashable {
    case line(String)
    case list(String?, [HomeItem])
    case thing(HomeItem)
    case question(HomeQuestion)
    case figure(HomeFigure)
    case progress(HomeProgress)
    case week(String?, [HomeWeekDay])

    public static let names = ["line", "list", "thing", "question", "figure", "progress", "week"]
    static let mostItems = 40, mostInADay = 10
}

extension HomeShape: Decodable {
    private enum Keys: String, CodingKey { case shape = "is", text, title, items, item, about, photo, unknown, child, name, value, unit, note, done, days }

    private struct Day: Decodable {
        var day: String
        var items: [Lenient<HomeItem>]?
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        func words(_ key: Keys, _ most: Int) -> String? {
            let line = HomeLinkText.line(((try? c.decodeIfPresent(String.self, forKey: key)) ?? nil) ?? "", most: most)
            return line.isEmpty ? nil : line
        }
        func must<Value>(_ value: Value?) throws -> Value {
            guard let value else { throw HomeLinkError.unreadable }
            return value
        }
        switch try c.decode(String.self, forKey: .shape) {
        case "line":
            self = .line(try must(words(.text, 400)))
        case "list":
            let items = try c.decode([Lenient<HomeItem>].self, forKey: .items).compactMap(\.value)
            self = .list(words(.title, 60), HomeAnswer.once(items, most: Self.mostItems))
        case "thing":
            self = .thing(try c.decode(HomeItem.self, forKey: .item))
        case "question":
            let about = try must(HomeQuestion.About(rawValue: try c.decode(String.self, forKey: .about)))
            let unknown = ((try? c.decodeIfPresent(Int.self, forKey: .unknown)) ?? nil) ?? 0
            let child = ((try? c.decodeIfPresent(Bool.self, forKey: .child)) ?? nil) ?? true
            self = .question(HomeQuestion(about: about, photo: try c.decode(HomeItem.self, forKey: .photo), unknown: min(max(unknown, 0), 100), mayBeAChild: child))
        case "figure":
            let value = try c.decode(Double.self, forKey: .value)
            guard value.isFinite, abs(value) < 1e12 else { throw HomeLinkError.unreadable }
            self = .figure(HomeFigure(name: try must(words(.name, 60)), value: value, unit: words(.unit, 12) ?? "", note: words(.note, HomeItem.longestNote)))
        case "progress":
            let done = try c.decode(Double.self, forKey: .done)
            guard done.isFinite else { throw HomeLinkError.unreadable }
            self = .progress(HomeProgress(name: try must(words(.name, HomeItem.longestTitle)), done: Int(min(max(done, 0), 100)), note: words(.note, HomeItem.longestNote)))
        case "week":
            let read = try c.decode([Lenient<Day>].self, forKey: .days).compactMap(\.value)
            var days: [HomeWeekDay] = []
            for day in read where days.count < 7 && HomeAnswer.isDay(day.day) && !days.contains(where: { $0.day == day.day }) {
                days.append(HomeWeekDay(day: day.day, items: HomeAnswer.once((day.items ?? []).compactMap(\.value), most: Self.mostInADay)))
            }
            guard !days.isEmpty else { throw HomeLinkError.unreadable }
            self = .week(words(.title, 60), days.sorted { $0.day < $1.day })
        default:
            throw HomeLinkError.unreadable
        }
    }

    /// Everything in it that is a thing.
    public var items: [HomeItem] {
        switch self {
        case .line, .figure, .progress: []
        case .list(_, let items): items
        case .thing(let item): [item]
        case .question(let question): [question.photo]
        case .week(_, let days): days.flatMap(\.items)
        }
    }

    /// The same with some of its things taken out. Nil when nothing is left of it.
    func keeping(_ keeps: (HomeItem) -> Bool) -> HomeShape? {
        switch self {
        case .line, .figure, .progress:
            return self
        case .list(let title, let items):
            let left = items.filter(keeps)
            return left.isEmpty && !items.isEmpty ? nil : .list(title, left)
        case .thing(let item):
            return keeps(item) ? self : nil
        case .question(let question):
            return keeps(question.photo) ? self : nil
        case .week(let title, let days):
            return .week(title, days.map { HomeWeekDay(day: $0.day, items: $0.items.filter(keeps)) })
        }
    }

    /// The same without any picture.
    func withoutPictures() -> HomeShape {
        func plain(_ item: HomeItem) -> HomeItem {
            var item = item
            item.picture = nil
            return item
        }
        switch self {
        case .line, .figure, .progress: return self
        case .list(let title, let items): return .list(title, items.map(plain))
        case .thing(let item): return .thing(plain(item))
        case .question(var question):
            question.photo = plain(question.photo)
            return .question(question)
        case .week(let title, let days): return .week(title, days.map { HomeWeekDay(day: $0.day, items: $0.items.map(plain)) })
        }
    }
}

/// Everything the home said to one `do`.
public struct HomeAnswer: Decodable, Sendable, Equatable {
    public static let mostShapes = 6

    public var shapes: [HomeShape]
    /// Where the rest starts, to ask for more. Nil when this is all of it.
    public var next: Int?
    /// For a change: how it went.
    public var result: HomeResult?
    /// Some of it couldn't be read here, or was over the limits.
    public var isPartial: Bool

    enum CodingKeys: String, CodingKey { case shapes = "show", next, result }

    public init(shapes: [HomeShape] = [], next: Int? = nil, result: HomeResult? = nil, isPartial: Bool = false) {
        self.shapes = shapes
        self.next = next
        self.result = result
        self.isPartial = isPartial
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let all = ((try? c.decodeIfPresent([Lenient<HomeShape>].self, forKey: .shapes)) ?? nil) ?? []
        var read = Array(all.compactMap(\.value).prefix(Self.mostShapes))
        // Over the limit for them all together, none of the pictures is drawn. The words still are.
        let pictures = read.flatMap(\.items).compactMap { $0.picture?.data.count }.reduce(0, +)
        if pictures > HomePicture.mostTogether { read = read.map { $0.withoutPictures() } }
        shapes = read
        next = ((try? c.decodeIfPresent(Int.self, forKey: .next)) ?? nil).flatMap { (1...100_000).contains($0) ? $0 : nil }
        result = (try? c.decodeIfPresent(HomeResult.self, forKey: .result)) ?? nil
        isPartial = read.count < all.count || pictures > HomePicture.mostTogether
        // Something that is neither an answer nor how a change went isn't taken for either.
        guard c.contains(.shapes) || result != nil else { throw HomeLinkError.unreadable }
    }

    /// The next page of the same answer, put after this one.
    public func adding(_ more: HomeAnswer) -> HomeAnswer {
        var whole = more
        guard case .list(let title, let before)? = shapes.last, case .list(_, let after)? = more.shapes.first else {
            whole.shapes = Array((shapes + more.shapes).prefix(Self.mostShapes))
            return whole
        }
        whole.shapes = Array(shapes.dropLast()) + [.list(title, Self.once(before + after, most: 200))] + Array(more.shapes.dropFirst())
        whole.isPartial = isPartial || more.isPartial
        return whole
    }

    /// Each id once, and no more than so many.
    static func once(_ items: [HomeItem], most: Int) -> [HomeItem] {
        var seen = Set<String>()
        return Array(items.filter { seen.insert($0.id).inserted }.prefix(most))
    }

    /// A day written as "2026-12-30", that there is.
    static func isDay(_ text: String) -> Bool {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard text.utf8.count == 10, parts.count == 3, parts.map(\.count) == [4, 2, 2],
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]) else { return false }
        return (1900...2200).contains(year) && (1...12).contains(month) && (1...31).contains(day)
    }

    /// 12.4 as "12.4", 12.0 as "12".
    static func number(_ value: Double) -> String {
        let rounded = (value * 10).rounded() / 10
        return rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)
    }
}
