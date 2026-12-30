import Foundation

// Keeping a room warm while someone stays, from one day to another (30 Dec 2026). An adult asks for it on a form and
// confirms it with one tap. The home does it, inside its own limits, and puts the heating back after. It says nothing about
// who is staying: a room, two days and a temperature.
//
// It says when someone will be there, and when they won't, so it is shown on its own screen and nowhere else: never in a
// notification, on the Board or a widget, and no brain is told of it.

public struct HomeStayRoom: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var name: String
    /// What the home lets it be set to.
    public var min: Double
    public var max: Double

    public init(id: String, name: String, min: Double, max: Double) {
        self.id = id
        self.name = name
        self.min = min
        self.max = max
    }

    var isSensible: Bool { !id.isEmpty && id.utf8.count <= 64 && !name.isEmpty && min.isFinite && max.isFinite && min >= 5 && max <= 35 && min < max }
}

/// A room being kept warm, or that will be. Both days are included.
public struct HomeStay: Codable, Sendable, Hashable, Identifiable {
    public static let mostRooms = 5, longest = 60, farthest = 366

    public var room: String
    public var from: String
    public var until: String
    public var temperature: Double

    public var id: String { room }

    /// Made from the form. It refuses in words what the home would refuse.
    public static func make(room: HomeStayRoom, from: Date, until: Date, temperature: Double, in stays: HomeStays, now: Date, calendar: Calendar) throws -> HomeStay {
        let first = calendar.startOfDay(for: from), last = calendar.startOfDay(for: until), today = calendar.startOfDay(for: now)
        func days(_ start: Date, _ end: Date) -> Int { calendar.dateComponents([.day], from: start, to: end).day ?? .max }
        guard stays.rooms.contains(room) else { throw HomeRefusal("Your home has changed, so nothing was done. Look again.") }
        guard first >= today else { throw HomeRefusal("Choose a first day from today on.") }
        guard last >= first else { throw HomeRefusal("The last day comes before the first.") }
        guard days(first, last) <= longest else { throw HomeRefusal("A room can be kept warm for up to \(longest) days.") }
        guard days(today, first) <= farthest else { throw HomeRefusal("That's too far ahead. Choose a day within a year.") }
        guard temperature.isFinite, (room.min...room.max).contains(temperature) else {
            throw HomeRefusal("\(room.name) can be set from \(HomeCommand.number(room.min)) to \(HomeCommand.number(room.max)) degrees.")
        }
        guard stays.stay(in: room.id) != nil || stays.stays.count < mostRooms else { throw HomeRefusal("Your home can do this for \(mostRooms) rooms at a time.") }
        return HomeStay(room: room.id, from: MealDay.stamp(first, calendar: calendar), until: MealDay.stamp(last, calendar: calendar),
                        temperature: (temperature * 10).rounded() / 10)
    }

    /// "Spare room at 19.5 degrees, from Fri 8 Jan to Mon 11 Jan."
    public func sentence(in stays: HomeStays, calendar: Calendar) -> String {
        let name = stays.rooms.first { $0.id == room }?.name ?? "A room"
        let first = HomeLinkFridge.dayText(from, calendar: calendar), last = HomeLinkFridge.dayText(until, calendar: calendar)
        return "\(name) at \(HomeCommand.number(temperature)) degrees, " + (from == until ? "on \(first)." : "from \(first) to \(last).")
    }
}

public struct HomeStays: Decodable, Sendable, Equatable {
    public var rooms: [HomeStayRoom]
    public var stays: [HomeStay]
    public var result: HomeResult?

    enum CodingKeys: String, CodingKey { case rooms, stays = "visitors", result }

    public init(rooms: [HomeStayRoom], stays: [HomeStay]) {
        self.rooms = rooms
        self.stays = stays
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rooms = Array(try c.decode([Lenient<HomeStayRoom>].self, forKey: .rooms).compactMap(\.value)
            .map { HomeStayRoom(id: $0.id, name: HomeLinkText.line($0.name, most: 40), min: $0.min, max: $0.max) }.filter(\.isSensible).prefix(60))
        stays = Array(((try? c.decodeIfPresent([Lenient<HomeStay>].self, forKey: .stays)) ?? []).compactMap(\.value).prefix(20))
        result = try? c.decodeIfPresent(HomeResult.self, forKey: .result)
    }

    public func stay(in room: String) -> HomeStay? { stays.first { $0.room == room } }
}

/// One change to a stay. Each is somebody's own tap.
public enum HomeStayChange: Sendable, Equatable {
    case add(HomeStay)
    /// Over now, by the room.
    case end(String)

    struct Body: Codable, Sendable {
        var once: String?
        var add: HomeStay?
        var end: String?
    }

    private func body(once: String?) -> Body {
        switch self {
        case .add(let stay): Body(once: once, add: stay)
        case .end(let room): Body(once: once, end: room)
        }
    }

    public var key: String { HomeLinkSeal.hash((try? HomeLink.json().encode(body(once: nil))) ?? Data()) }

    public func plain(once: String) throws -> Data { try HomeLink.json().encode(body(once: once)) }

    public static func read() -> Data { Data("{}".utf8) }

    /// Whether the home now has it as it was asked for. "Done" is said only then.
    public func isSeen(in stays: HomeStays) -> Bool {
        switch self {
        case .add(let stay): stays.stay(in: stay.room) == stay
        case .end(let room): stays.stay(in: room) == nil
        }
    }
}
