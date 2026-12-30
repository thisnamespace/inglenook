import Foundation

// Controlling the home from an adult's own linked phone (Michael's decision, 30 Dec 2026). The home decides
// what a phone may control and sends that list, sealed: the rooms, the things in them, how each one is and
// what it can do. A phone can ask for nothing that isn't on it. Held in memory only, and gone at a lock.
//
// Things come in two groups, and the types keep them apart:
// - lights, music, heating, blinds and scenes, which go straight away (`HomeCommand`);
// - locks, garage doors and the alarm, which need a tap and Face ID every time (`HomeSecureCommand`).
//
// No brain is told the list or how anything is, on the device or off it.

public enum HomeThingKind: String, Codable, Sendable, CaseIterable, Hashable {
    case light, music, heating, blind, scene
    case lock, garage, alarm

    /// Needs a tap and Face ID, each time and both ways.
    public var isSecure: Bool {
        switch self {
        case .lock, .garage, .alarm: true
        case .light, .music, .heating, .blind, .scene: false
        }
    }
}

/// How a thing is. The home sends only what it knows.
public struct HomeThingState: Codable, Sendable, Hashable {
    public var on: Bool?
    /// 0 to 100.
    public var brightness: Int?
    /// "#ffcc00".
    public var colour: String?
    public var playing: Bool?
    public var volume: Int?
    /// Degrees Celsius: what it is, and what it is set to.
    public var temperature: Double?
    public var target: Double?
    /// How far a blind is open, 0 to 100.
    public var open: Int?
    /// Locked, or shut.
    public var secure: Bool?
    /// The alarm: "off", "home" or "away". Left out while it is counting down or sounding.
    public var mode: String?
    /// False when the home can't reach it.
    public var reachable: Bool?

    public init(on: Bool? = nil, brightness: Int? = nil, colour: String? = nil, playing: Bool? = nil, volume: Int? = nil,
                temperature: Double? = nil, target: Double? = nil, open: Int? = nil, secure: Bool? = nil, mode: String? = nil,
                reachable: Bool? = nil) {
        self.on = on
        self.brightness = brightness
        self.colour = colour
        self.playing = playing
        self.volume = volume
        self.temperature = temperature
        self.target = target
        self.open = open
        self.secure = secure
        self.mode = mode
        self.reachable = reachable
    }
}

/// What the home lets heating be set to.
public struct HomeLimits: Codable, Sendable, Hashable {
    public var min: Double
    public var max: Double
    public var step: Double

    public init(min: Double, max: Double, step: Double) {
        self.min = min
        self.max = max
        self.step = step
    }

    var isSensible: Bool { min.isFinite && max.isFinite && step.isFinite && min >= 5 && max <= 35 && min < max && step >= 0.1 && step <= 5 }
}

public struct HomeRoom: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

public struct HomeThing: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var room: String?
    public var name: String
    public var kind: HomeThingKind
    public var state: HomeThingState
    /// When the home last heard from it.
    public var at: String
    /// What it can do, by the names in `HomeAct` and `HomeSecureAct`.
    public var can: Set<String>
    public var limits: HomeLimits?

    public init(id: String, room: String? = nil, name: String, kind: HomeThingKind, state: HomeThingState = HomeThingState(), at: Date,
                can: Set<String>, limits: HomeLimits? = nil) {
        self.id = id
        self.room = room
        self.name = name
        self.kind = kind
        self.state = state
        self.at = HomeLink.stamp(at)
        self.can = can
        self.limits = limits
    }

    enum CodingKeys: String, CodingKey { case id, room, name, kind, state, at, can, limits }

    /// A kind this version doesn't know, such as a camera, can't be read, so it is never shown or asked for.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        kind = try c.decode(HomeThingKind.self, forKey: .kind)
        name = HomeLinkText.line(try c.decode(String.self, forKey: .name), most: 60)
        room = try? c.decodeIfPresent(String.self, forKey: .room)
        state = (try? c.decodeIfPresent(HomeThingState.self, forKey: .state)) ?? HomeThingState()
        at = (try? c.decodeIfPresent(String.self, forKey: .at)) ?? ""
        can = (try? c.decodeIfPresent(Set<String>.self, forKey: .can)) ?? []
        limits = try? c.decodeIfPresent(HomeLimits.self, forKey: .limits)
        guard !name.isEmpty, !id.isEmpty, id.utf8.count <= 64, !isWronglyFiled else { throw HomeLinkError.unreadable }
    }

    public var seenAt: Date? { HomeLink.date(at) }
    public var isReachable: Bool { state.reachable != false }

    /// The home must list a garage door or a gate as one, and never a scene that works a lock or the alarm. If it
    /// files one by its name with what goes straight away, it is left out.
    private var isWronglyFiled: Bool {
        guard kind == .blind || kind == .scene else { return false }
        let words = kind == .blind ? "\\b(garage|gate|door)s?\\b" : "\\b(un)?(lock|garage|gate|alarm|disarm)(s|ed|ing)?\\b"
        return CaptureReader.match(words, in: name) != nil && CaptureReader.match("\\bdoor (blind|curtain)s?\\b", in: name) == nil
    }

    /// "Just now", "5 minutes ago", or nil when the home didn't say.
    public func age(now: Date) -> String? {
        guard let seenAt else { return nil }
        let minutes = Int(now.timeIntervalSince(seenAt) / 60)
        switch minutes {
        case ..<1: return "just now"
        case 1: return "1 minute ago"
        case 2..<60: return "\(minutes) minutes ago"
        case 60..<120: return "1 hour ago"
        case 120..<2_880: return "\(minutes / 60) hours ago"
        default: return "\(minutes / 1_440) days ago"
        }
    }

    /// How it is, in words: "On, 60%", "18.5 degrees, set to 20", "Locked".
    public var stateWords: String {
        guard isReachable else { return "Not answering" }
        switch kind {
        case .light:
            guard let on = state.on else { return "Not known" }
            return on ? state.brightness.map { "On, \($0)%" } ?? "On" : "Off"
        case .music:
            guard let playing = state.playing else { return "Not known" }
            return (playing ? "Playing" : "Not playing") + (state.volume.map { ", volume \($0)" } ?? "")
        case .heating:
            let now = state.temperature.map { "\(HomeCommand.number($0)) degrees" }
            let target = state.target.map { "set to \(HomeCommand.number($0))" }
            let words = [now, target].compactMap { $0 }.joined(separator: ", ")
            return words.isEmpty ? "Not known" : words.prefix(1).uppercased() + words.dropFirst()
        case .blind:
            guard let open = state.open else { return "Not known" }
            return open >= 100 ? "Open" : open <= 0 ? "Closed" : "\(open)% open"
        case .scene: return ""
        case .lock: return state.secure.map { $0 ? "Locked" : "Unlocked" } ?? "Not known"
        case .garage: return state.secure.map { $0 ? "Closed" : "Open" } ?? "Not known"
        case .alarm:
            switch state.mode {
            case "off": return "Off"
            case "home": return "On, with someone home"
            case "away": return "On, with everyone out"
            // Left out while it counts down or sounds, and never to be read as off.
            default: return "Changing, or not known"
            }
        }
    }
}

/// Everything the home lets this phone control, as it answered.
public struct HomeThings: Codable, Sendable, Hashable {
    static let mostThings = 300, mostRooms = 60

    /// False when the home doesn't let this phone control anything.
    public var on: Bool
    public var rooms: [HomeRoom]
    public private(set) var things: [HomeThing]
    /// What an automation may wait for: "time", "sun", "home".
    public var triggers: Set<String>
    /// What else this phone may do: "charts", "spoken", "visitors", "abilities", "do", "logos", "pin". Each is ticked for it at home.
    public var also: Set<String>

    public init(on: Bool = true, rooms: [HomeRoom], things: [HomeThing], triggers: Set<String> = ["time", "sun"], also: Set<String> = []) {
        self.on = on
        self.rooms = rooms
        self.things = things
        self.triggers = triggers
        self.also = also
    }

    enum CodingKeys: String, CodingKey { case on, rooms, things, triggers, also }

    /// One room or thing that can't be read is left out alone.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        on = try c.decode(Bool.self, forKey: .on)
        rooms = ((try? c.decodeIfPresent([Lenient<HomeRoom>].self, forKey: .rooms)) ?? []).compactMap(\.value).prefix(Self.mostRooms)
            .map { HomeRoom(id: $0.id, name: HomeLinkText.line($0.name, most: 40)) }.filter { !$0.name.isEmpty }
        var seen = Set<String>()
        let read = ((try? c.decodeIfPresent([Lenient<HomeThing>].self, forKey: .things)) ?? []).compactMap(\.value)
        things = on ? Array(read.filter { seen.insert($0.id).inserted }.prefix(Self.mostThings)) : []
        triggers = (try? c.decodeIfPresent(Set<String>.self, forKey: .triggers)) ?? []
        also = (try? c.decodeIfPresent(Set<String>.self, forKey: .also)) ?? []
    }

    public var hasCharts: Bool { also.contains(HomeLinkKind.charts.rawValue) }
    public var hasStays: Bool { also.contains(HomeLinkKind.visitors.rawValue) }
    /// Both are needed: the list, and running what is on it.
    public var hasAbilities: Bool { also.contains(HomeLinkKind.abilities.rawValue) && also.contains(HomeLinkKind.run.rawValue) }
    public var hasLogos: Bool { also.contains(HomeLinkKind.logos.rawValue) }
    public var hasPins: Bool { also.contains(HomeLinkKind.pin.rawValue) }

    /// Said when the home lets this phone control nothing. Just after linking that only means nobody there has said
    /// yes yet.
    public static func offWords(for link: HomeLinkState?, now: Date) -> String {
        link?.mayWaitForYes(now: now) == true
            ? "Your home is waiting for a yes to this phone in Home Assistant. After that, someone who looks after it can choose what this phone may control."
            : "Your home doesn't let this phone control anything yet. Someone who looks after it can change that in Home Assistant."
    }

    public func thing(_ id: String) -> HomeThing? { things.first { $0.id == id } }

    /// The things in a room, by kind and then name. Nil gives those in no room it named.
    public func things(in room: HomeRoom?) -> [HomeThing] {
        let known = Set(rooms.map(\.id))
        let kinds = HomeThingKind.allCases
        return things.filter { thing in
            if let room { return thing.room == room.id }
            return !(thing.room.map(known.contains) ?? false)
        }.sorted {
            (kinds.firstIndex(of: $0.kind) ?? 0, $0.name, $0.id) < (kinds.firstIndex(of: $1.kind) ?? 0, $1.name, $1.id)
        }
    }

    /// How a thing is now, as the home answered after a change. Nothing is taken as done without this.
    mutating func heard(_ id: String, _ state: HomeThingState, at: String) {
        guard let index = things.firstIndex(where: { $0.id == id }) else { return }
        things[index].state = state
        things[index].at = at
    }
}

extension Vault {
    /// Whether this phone may control the home: a home is linked, the person switched it on, and the phone is an
    /// adult's own. Never on a child's.
    public var homeControlOn: Bool { homeControlOn(shown: HomeLink.isShown) }

    func homeControlOn(shown: Bool) -> Bool {
        shown && homeLink?.isRefused == false && isAnAdultsPhone && policy.allows(.write, on: .homeControl)
    }

    /// True when the person whose phone this is, is an adult. Not knowing whose it is, or whether they are one, isn't enough.
    public var isAnAdultsPhone: Bool { profiles.ownerProfile.map { !$0.mayBeChild } ?? false }

    /// The linked home's own address, or its two, and nothing else, and only while control is on.
    public var homeControlGuard: NetworkGuard { homeControlGuard(shown: HomeLink.isShown) }

    func homeControlGuard(shown: Bool) -> NetworkGuard {
        guard homeControlOn(shown: shown), let homeLink else { return NetworkGuard(allowing: []) }
        return HomeLink.networkGuard(for: homeLink.address, away: homeLink.away)
    }
}
