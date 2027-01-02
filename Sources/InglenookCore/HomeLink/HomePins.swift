import Foundation

// A picture someone chooses to pin to the screens at home: a flyer, a school note, a drawing (Michael's decision, 28 Dec
// 2026). One at a time, from an adult's own linked phone, and only once its home has ticked that phone for it.
//
// - The picture is drawn again and rebuilt as pixels only (`PlainJPEG`), so nothing of where or when it was taken goes.
// - It goes at the person's tap, under the exact picture, with what plain checks on this phone found in it.
// - This phone keeps no copy and no list. What is pinned is read from the home when someone looks.
// - No brain is shown a picture, its name or the words on it, on this device or off it.

/// A picture fit to go: small enough for one message, and pixels only. Not `Codable` on purpose, so there is no way to
/// put one in the vault, a copy or another device's section.
public struct HomePinPicture: Sendable, Hashable, Identifiable {
    /// How it may be drawn: a longer side in pixels, and how finely it is saved.
    public struct Drawing: Sendable, Hashable {
        public let side: Int
        public let quality: Double
    }

    public static let longestSide = 1_600
    /// As bytes in text they take a third more, which leaves room for the rest of the message (`HomeLink.maxPlain`).
    public static let mostBytes = 180_000
    /// Tried in turn until one is small enough. Small print keeps its size for longer than its polish.
    public static let drawings = [Drawing(side: 1_600, quality: 0.75), Drawing(side: 1_600, quality: 0.55), Drawing(side: 1_400, quality: 0.5),
                                  Drawing(side: 1_200, quality: 0.45), Drawing(side: 1_000, quality: 0.4), Drawing(side: 800, quality: 0.35),
                                  Drawing(side: 600, quality: 0.3)]

    public let bytes: Data
    public let width: Int
    public let height: Int
    /// A fingerprint of the bytes, so that what was checked, what is shown and what goes are one picture.
    public let id: String

    /// - Parameter jpeg: the picture drawn again by the app. Nil when it is too big, or isn't a plain JPEG.
    public init?(drawn jpeg: Data) {
        guard let plain = PlainJPEG.pixelsOnly(jpeg), plain.bytes.count <= Self.mostBytes, max(plain.width, plain.height) <= Self.longestSide else { return nil }
        bytes = plain.bytes
        width = plain.width
        height = plain.height
        id = HomeLinkSeal.hash(plain.bytes)
    }
}

/// A screen at home a picture can go on.
public struct HomePinScreen: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

/// A picture that is up at home now.
public struct HomePin: Codable, Sendable, Hashable, Identifiable {
    public static let longestTitle = 40, farthest = 366

    public var id: String
    public var title: String?
    /// The last day it is up, as "2027-01-14". Nil until someone takes it down.
    public var until: String?
    /// The screens it is on. Empty when the home has one, or didn't say.
    public var screens: [String]
    /// The name of the phone that pinned it, as the home knows it.
    public var from: String?
    /// This phone may take it down.
    public var canTakeDown: Bool

    enum CodingKeys: String, CodingKey { case id, title, until, screens, from, canTakeDown = "can_take_down" }

    public init(id: String, title: String? = nil, until: String? = nil, screens: [String] = [], from: String? = nil, canTakeDown: Bool = true) {
        self.id = id
        self.title = title
        self.until = until
        self.screens = screens
        self.from = from
        self.canTakeDown = canTakeDown
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func line(_ key: CodingKeys, _ most: Int) -> String? {
            let text = (try? c.decodeIfPresent(String.self, forKey: key)) ?? ""
            let line = HomeLinkText.line(text, most: most)
            return line.isEmpty ? nil : line
        }
        id = try c.decode(String.self, forKey: .id)
        guard !id.isEmpty, id.utf8.count <= 64 else { throw HomeLinkError.unreadable }
        title = line(.title, 60)
        until = line(.until, 10)
        screens = (try? c.decodeIfPresent([String].self, forKey: .screens)) ?? []
        from = line(.from, 60)
        canTakeDown = (try? c.decodeIfPresent(Bool.self, forKey: .canTakeDown)) ?? false
    }

    /// What it is called in the list, and by VoiceOver.
    public var name: String { title ?? "A picture" }

    /// "Comes down after 14 January. On Kitchen. From Robin's iPhone."
    public func about(in pins: HomePins, calendar: Calendar) -> String {
        var lines = [until.map { "Comes down after \(HomePinDay.words($0, calendar: calendar))." } ?? "Up until someone takes it down."]
        let on = pins.screens.filter { screens.contains($0.id) }.map(\.name)
        if !on.isEmpty { lines.append("On \(on.joined(separator: ", ")).") }
        if let from { lines.append("From \(from).") }
        return lines.joined(separator: " ")
    }
}

/// Everything that is up, as the home answered.
public struct HomePins: Decodable, Sendable, Equatable {
    public var pins: [HomePin]
    /// Empty when the home has one screen, or doesn't say.
    public var screens: [HomePinScreen]
    /// How many the home keeps up at once.
    public var most: Int
    public var result: HomeResult?

    enum CodingKeys: String, CodingKey { case pins, screens, most, result }

    public init(pins: [HomePin], screens: [HomePinScreen] = [], most: Int = 12) {
        self.pins = pins
        self.screens = screens
        self.most = most
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        pins = Array(try c.decode([Lenient<HomePin>].self, forKey: .pins).compactMap(\.value).prefix(60))
        let rooms = ((try? c.decodeIfPresent([Lenient<HomePinScreen>].self, forKey: .screens)) ?? []).compactMap(\.value)
        screens = Array(rooms.map { HomePinScreen(id: $0.id, name: HomeLinkText.line($0.name, most: 40)) }
            .filter { !$0.id.isEmpty && $0.id.utf8.count <= 64 && !$0.name.isEmpty }.prefix(20))
        most = min(max((try? c.decodeIfPresent(Int.self, forKey: .most)) ?? 12, 1), 60)
        result = try? c.decodeIfPresent(HomeResult.self, forKey: .result)
    }

    public func pin(_ id: String) -> HomePin? { pins.first { $0.id == id } }
    public var isFull: Bool { pins.count >= most }

    /// The screens to start with: those named in what was asked, such as the kitchen's, or all of them.
    public func screens(namedIn text: String?) -> Set<String> {
        let words = Set((text ?? "").lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init))
        let plain: Set<String> = ["the", "a", "my", "our", "screen", "home", "room", "family", "tablet", "display", "board"]
        let named = screens.filter { screen in
            let own = Set(screen.name.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)).subtracting(plain)
            return !own.isDisjoint(with: words)
        }
        return Set((named.isEmpty ? screens : named).map(\.id))
    }
}

// MARK: How long it is up

public enum HomePinDay {
    /// "14 January", for a day the home or the phone names.
    public static func words(_ stamp: String, calendar: Calendar) -> String {
        guard let day = MealDay.date(stamp, calendar: calendar) else { return stamp }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "d MMMM"
        return formatter.string(from: day)
    }

    /// The last day anything on the picture is about, to offer as the day it comes down. Nil when it names none to come.
    public static func offered(for drafts: [CaptureDraft], now: Date, calendar: Calendar) -> String? {
        let today = calendar.startOfDay(for: now)
        guard let farthest = calendar.date(byAdding: .day, value: HomePin.farthest, to: today) else { return nil }
        let days = drafts.filter(\.isDated).map { draft -> Date in
            // An all-day one may end at the midnight after its last day.
            let last = draft.end > draft.start ? draft.end.addingTimeInterval(-1) : draft.start
            return calendar.startOfDay(for: last)
        }
        return days.filter { $0 >= today && $0 <= farthest }.max().map { MealDay.stamp($0, calendar: calendar) }
    }

    static func isSensible(_ stamp: String, now: Date, calendar: Calendar) -> Bool {
        let today = calendar.startOfDay(for: now)
        guard let day = MealDay.date(stamp, calendar: calendar), let farthest = calendar.date(byAdding: .day, value: HomePin.farthest, to: today) else { return false }
        return day >= today && day <= farthest
    }
}

// MARK: Asked for in words

public enum HomePinWords {
    private static let what = "(?:this|that|it|these|(?:a|the|my|our|this|that)(?: [a-z']+){0,2} (?:picture|photo|flyer|flier|leaflet|letter|note|drawing|poster|page|timetable))"
    private static let place = "(?:kitchen|hall|hallway|lounge|living room|dining room|playroom|landing|fridge|wall|home|house|(?:family|home|big) (?:screen|tablet|display)|screens?)"
    private static let pinning = "\\bpin (?:up )?\(what)(?: up)?\\b(?: (?:to|on|onto|in|at)\\b.{0,20}\\b\(place)\\b)"
    private static let putting = "\\bput (?:up )?\(what)(?: up)? on (?:the |our )?.{0,20}\\b(?:kitchen|hall|hallway|lounge|family|home) (?:screen|tablet|display)\\b"
    private static let bare = "^(?:please )?pin (?:a|this|the|my) (?:picture|photo|flyer|flier|leaflet|letter|note|drawing|poster)(?: at home| up)?(?: please)?[.!?]?$"

    /// "Pin this to the kitchen", "Put this flyer on the kitchen screen". Never a PIN, which is a number.
    public static func asks(_ text: String) -> Bool {
        let line = MealText.oneLine(text).replacingOccurrences(of: "\u{2019}", with: "'")
        return [pinning, putting, bare].contains { CaptureReader.match($0, in: line) != nil }
    }

    public static let answer = "Tap below to choose the picture or take one. You see exactly what goes before it does."
    public static let notAllowed = "Your home doesn't let this phone pin pictures. Someone who looks after it can tick it for this phone in Home Assistant."
}

// MARK: One change

/// A picture ready to go. It can be made only from one the person has just looked at.
public struct HomePinToSend: Sendable, Equatable {
    public let id: String
    public let title: String?
    public let until: String?
    /// Nil when the home names no screens.
    public let screens: [String]?
    public let picture: HomePinPicture

    /// The name the home knows it by. It is made once for each picture, so a second try can't pin it twice.
    public static func id(for draft: UUID) -> String { "pin-" + draft.uuidString.lowercased() }

    /// - Parameter looked: the person saw this very picture and tapped Pin under it.
    public init(_ picture: HomePinPicture, draft: UUID, title: String, until: String?, screens: Set<String>, looked: Bool, in pins: HomePins,
                now: Date, calendar: Calendar) throws {
        guard looked else { throw HomeRefusal("Look at the picture before it goes.") }
        guard !pins.isFull || pins.pin(Self.id(for: draft)) != nil else { throw HomeRefusal("Your home has as many up as it can show. Take one down first.") }
        let chosen = pins.screens.map(\.id).filter { screens.contains($0) }
        guard pins.screens.isEmpty || !chosen.isEmpty else { throw HomeRefusal("Choose a screen for it.") }
        if let until, !HomePinDay.isSensible(until, now: now, calendar: calendar) { throw HomeRefusal("Choose a last day from today on, within a year.") }
        id = Self.id(for: draft)
        let name = HomeLinkText.words(title, most: HomePin.longestTitle)
        self.title = name.isEmpty ? nil : name
        self.until = until
        self.screens = pins.screens.isEmpty ? nil : chosen
        self.picture = picture
    }
}

public enum HomePinChange: Sendable, Equatable {
    case put(HomePinToSend)
    case takeDown(String)

    struct Body: Codable, Sendable {
        var once: String?
        /// Nil for a look at what is up.
        var `do`: String?
        var id: String?
        var title: String?
        var until: String?
        var screens: [String]?
        var jpeg: String?
    }

    private func body(once: String?) -> Body {
        switch self {
        case .put(let pin):
            Body(once: once, do: "put", id: pin.id, title: pin.title, until: pin.until, screens: pin.screens, jpeg: HomeLinkSeal.text(pin.picture.bytes))
        case .takeDown(let id):
            Body(once: once, do: "take_down", id: id)
        }
    }

    /// The same for the same change, to know it by if it is tapped again.
    public var key: String { HomeLinkSeal.hash((try? HomeLink.json().encode(body(once: nil))) ?? Data()) }

    public func plain(once: String) throws -> Data { try HomeLink.json().encode(body(once: once)) }

    /// Whether the home now has it as it was asked for. "Pinned" is said only then.
    public func isSeen(in pins: HomePins) -> Bool {
        switch self {
        case .put(let pin):
            guard let up = pins.pin(pin.id), up.until == pin.until else { return false }
            return pin.screens.map { Set($0) == Set(up.screens) } ?? true
        case .takeDown(let id): return pins.pin(id) == nil
        }
    }

    // MARK: Looking

    private struct PictureAnswer: Decodable { var picture: String? }

    public static func read() -> Data { Data("{}".utf8) }

    /// One that is up, to show in the list. It changes nothing, so it has no word.
    public static func picture(_ id: String) throws -> Data { try HomeLink.json().encode(Body(do: "picture", id: id)) }

    public static func picture(from plain: Data) throws -> Data? {
        try HomeLinkAnswer.read(PictureAnswer.self, from: plain).picture.flatMap(HomeLinkSeal.data)
    }
}
