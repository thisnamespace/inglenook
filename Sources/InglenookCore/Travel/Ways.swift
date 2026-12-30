import Foundation

// How we get there (Michael, 30 Dec 2026): said or typed once for a place or a regular event, kept as steps, and
// used to look for trouble on those steps and no others. The family's own words, in the vault, listed in What
// Inglenook knows with change and delete (rule 6). No brain is shown them, on this device or off it.

/// A line that Transport for London gives the status of, by TfL's own identifier.
public enum TransitLine: String, Codable, Sendable, CaseIterable, Hashable {
    case bakerloo, central, circle, district
    case hammersmithCity = "hammersmith-city"
    case jubilee, metropolitan, northern, piccadilly, victoria
    case waterlooCity = "waterloo-city"
    case elizabeth, dlr, tram
    case liberty, lioness, mildmay, suffragette, weaver, windrush

    /// "Northern line", "DLR", "London trams".
    public var label: String {
        switch self {
        case .bakerloo: "Bakerloo line"
        case .central: "Central line"
        case .circle: "Circle line"
        case .district: "District line"
        case .hammersmithCity: "Hammersmith & City line"
        case .jubilee: "Jubilee line"
        case .metropolitan: "Metropolitan line"
        case .northern: "Northern line"
        case .piccadilly: "Piccadilly line"
        case .victoria: "Victoria line"
        case .waterlooCity: "Waterloo & City line"
        case .elizabeth: "Elizabeth line"
        case .dlr: "DLR"
        case .tram: "London trams"
        case .liberty: "Liberty line"
        case .lioness: "Lioness line"
        case .mildmay: "Mildmay line"
        case .suffragette: "Suffragette line"
        case .weaver: "Weaver line"
        case .windrush: "Windrush line"
        }
    }
}

/// A National Rail station, with its three-letter code when it is known. Only the code is ever sent.
public struct RailStation: Codable, Sendable, Hashable {
    public static let maxNameLength = 60

    public let name: String
    public let code: String?

    public init?(name: String, code: String? = nil) {
        let line = String(MealText.oneLine(name).prefix(Self.maxNameLength))
        guard line.contains(where: \.isLetter) else { return nil }
        self.name = line
        self.code = code.flatMap(Self.cleaned)
    }

    /// Three letters from A to Z, or nil: nothing else can reach a request.
    public static func cleaned(_ code: String) -> String? {
        let letters = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard letters.count == 3, letters.unicodeScalars.allSatisfy({ (65...90).contains($0.value) }) else { return nil }
        return letters
    }

    enum CodingKeys: String, CodingKey { case name, code }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let name = try c.decode(String.self, forKey: .name)
        guard let station = RailStation(name: name, code: try c.decodeIfPresent(String.self, forKey: .code)) else {
            throw DecodingError.dataCorruptedError(forKey: .name, in: c, debugDescription: "Not a station")
        }
        self = station
    }
}

/// One part of a journey.
public struct WayStep: Codable, Sendable, Hashable {
    public enum Kind: String, Codable, Sendable, CaseIterable { case drive, walk, cycle, bus, line, train }

    public let kind: Kind
    /// A bus's number, such as "43".
    public let route: String?
    public let line: TransitLine?
    /// Where a train is caught, and where it is left.
    public let from: RailStation?
    public let station: RailStation?
    /// Where any other step ends, in the person's words. Shown, and never sent.
    public let to: String?

    private init(kind: Kind, route: String? = nil, line: TransitLine? = nil, from: RailStation? = nil, station: RailStation? = nil, to: String? = nil) {
        self.kind = kind
        self.route = route
        self.line = line
        self.from = from
        self.station = station
        let end = to.map { String(MealText.oneLine($0).prefix(RailStation.maxNameLength)) } ?? ""
        self.to = end.isEmpty ? nil : end
    }

    public static func drive(to: String? = nil) -> WayStep { WayStep(kind: .drive, to: to) }
    public static func walk(to: String? = nil) -> WayStep { WayStep(kind: .walk, to: to) }
    public static func cycle(to: String? = nil) -> WayStep { WayStep(kind: .cycle, to: to) }
    public static func line(_ line: TransitLine, to: String? = nil) -> WayStep { WayStep(kind: .line, line: line, to: to) }
    public static func train(from: RailStation, to station: RailStation) -> WayStep { WayStep(kind: .train, from: from, station: station) }

    /// Nil for something that isn't a bus's number.
    public static func bus(_ route: String, to: String? = nil) -> WayStep? {
        cleanedRoute(route).map { WayStep(kind: .bus, route: $0, to: to) }
    }

    /// "43", "N29", "SL8": letters and digits only, so nothing else can reach a request.
    public static func cleanedRoute(_ text: String) -> String? {
        let route = text.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard (1...5).contains(route.count), route.contains(where: \.isNumber),
              route.unicodeScalars.allSatisfy({ (65...90).contains($0.value) || (48...57).contains($0.value) }) else { return nil }
        return route
    }

    enum CodingKeys: String, CodingKey { case kind, route, line, from, station, to }

    /// A step that is missing its part, or is from a newer version, isn't read, so the way it is in is dropped.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try c.decode(Kind.self, forKey: .kind)
        let to = try c.decodeIfPresent(String.self, forKey: .to)
        switch kind {
        case .drive, .walk, .cycle: self.init(kind: kind, to: to)
        case .bus:
            guard let step = WayStep.bus(try c.decode(String.self, forKey: .route), to: to) else {
                throw DecodingError.dataCorruptedError(forKey: .route, in: c, debugDescription: "Not a bus")
            }
            self = step
        case .line: self.init(kind: .line, line: try c.decode(TransitLine.self, forKey: .line), to: to)
        case .train:
            self.init(kind: .train, from: try c.decode(RailStation.self, forKey: .from), station: try c.decode(RailStation.self, forKey: .station))
        }
    }

    /// "43 bus to the station", "Northern line to Moorgate", "train from Leeds to York", "walk". `WayReader` reads each back.
    public var words: String {
        let end = to.map { " to \($0)" } ?? ""
        switch kind {
        case .drive: return "drive" + end
        case .walk: return "walk" + end
        case .cycle: return "cycle" + end
        case .bus: return "\(route ?? "") bus" + end
        case .line: return (line?.label ?? "") + end
        case .train: return "train from \(from?.name ?? "") to \(station?.name ?? "")"
        }
    }

    public var symbol: String {
        switch kind {
        case .drive: "car"
        case .walk: "figure.walk"
        case .cycle: "bicycle"
        case .bus: "bus"
        case .line: "tram"
        case .train: "train.side.front.car"
        }
    }

    /// The same step with these codes for its stations, by name.
    public func withCodes(_ codes: [String: String]) -> WayStep {
        guard kind == .train, let from, let station else { return self }
        func coded(_ one: RailStation) -> RailStation {
            guard let typed = codes[one.name] else { return one }
            return RailStation(name: one.name, code: typed) ?? one
        }
        return .train(from: coded(from), to: coded(station))
    }
}

/// How the family gets to one place or regular event.
public struct Way: Codable, Sendable, Hashable, Identifiable {
    public static let maxNameLength = 80
    public static let maxSteps = 8
    public static let usualRange = 5...240

    public let id: UUID
    /// The place or the event in the person's own words: "ballet", "work", "Leisure centre".
    public private(set) var name: String
    public private(set) var steps: [WayStep]
    /// Its buses are London's. A bus's number means a different bus in every town, so only these are asked about.
    public var londonBuses: Bool
    /// How long the drive usually takes, in minutes: one figure, which the person sees and can change.
    public private(set) var usualMinutes: Int?
    /// Tell me if my way there has a problem. Off until it is asked for.
    public var tells: Bool
    /// The name without "the" or "my" before it, folded as titles are. Worked out from the name, and never written.
    let key: String

    /// Nil with no name, or no steps.
    public init?(id: UUID = UUID(), name: String, steps: [WayStep], londonBuses: Bool = false, usualMinutes: Int? = nil, tells: Bool = false) {
        let line = String(MealText.oneLine(name).prefix(Self.maxNameLength))
        let key = Self.key(line)
        guard !key.isEmpty, !steps.isEmpty else { return nil }
        self.id = id
        self.key = key
        self.name = line
        self.steps = Array(steps.prefix(Self.maxSteps))
        self.londonBuses = londonBuses
        self.tells = tells
        self.usualMinutes = nil
        setUsual(usualMinutes)
    }

    public mutating func setUsual(_ minutes: Int?) {
        usualMinutes = minutes.map { min(max($0, Self.usualRange.lowerBound), Self.usualRange.upperBound) }
    }

    enum CodingKeys: String, CodingKey { case id, name, steps, londonBuses, usualMinutes, tells }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let steps = try c.decode([WayStep].self, forKey: .steps)
        guard let way = Way(id: try c.decode(UUID.self, forKey: .id), name: try c.decode(String.self, forKey: .name), steps: steps,
                            londonBuses: (try? c.decodeIfPresent(Bool.self, forKey: .londonBuses)) ?? false,
                            usualMinutes: try? c.decodeIfPresent(Int.self, forKey: .usualMinutes),
                            tells: (try? c.decodeIfPresent(Bool.self, forKey: .tells)) ?? false) else {
            throw DecodingError.dataCorruptedError(forKey: .name, in: c, debugDescription: "Not a way")
        }
        self = way
    }

    /// "43 bus, then walk". `WayReader` reads it back into the same steps.
    public var words: String { steps.map(\.words).joined(separator: ", then ") }

    /// How it counts for a travel time and for Directions.
    public var mode: TravelMode {
        let kinds = Set(steps.map(\.kind))
        if !kinds.isDisjoint(with: [.bus, .line, .train]) { return .transit }
        if kinds.contains(.drive) { return .driving }
        return kinds.contains(.cycle) ? .cycling : .walking
    }

    /// Driving, and nothing else that matters.
    public var isDrive: Bool { mode == .driving }
    public var hasBus: Bool { steps.contains { $0.kind == .bus } }
    /// Its trains' stations with no code yet, each once.
    public var stationsWithNoCode: [String] { Self.stationsWithNoCode(in: steps) }

    public static func stationsWithNoCode(in steps: [WayStep]) -> [String] {
        var names: [String] = []
        for station in steps.flatMap({ [$0.from, $0.station] }).compactMap({ $0 }) where station.code == nil && !names.contains(station.name) {
            names.append(station.name)
        }
        return names
    }

    static func key(_ name: String) -> String {
        let words = SameEvent.tidied(name).split(separator: " ")
        let small: Set<Substring> = ["the", "my", "our", "a", "an"]
        let rest = words.drop { small.contains($0) }
        return (rest.isEmpty ? words[...] : rest).joined(separator: " ")
    }

    /// True for an event whose title or place has this name in it, as whole words.
    public func leads(to event: FamilyEvent) -> Bool { leads(to: Self.texts(of: event)) }

    /// An event's title and place, folded once for all the ways it is held against.
    static func texts(of event: FamilyEvent) -> [String] {
        [event.title, event.location ?? ""].map { " \(SameEvent.tidied($0)) " }
    }

    func leads(to texts: [String]) -> Bool {
        let wanted = " \(key) "
        return texts.contains { $0.contains(wanted) }
    }
}

/// Every way the family has said, and the person's own National Rail key.
public struct WayBook: Codable, Sendable, Equatable {
    public static let most = 60
    public static let maxKeyLength = 200

    public private(set) var ways: [Way]
    /// The person's own key for National Rail's live departures. This device's own: a copy never carries it.
    public private(set) var railKey: String?

    public init() {
        ways = []
        railKey = nil
    }

    public static let empty = WayBook()

    enum CodingKeys: String, CodingKey { case ways, railKey }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // A way from a newer version is dropped, not the rest.
        ways = ((try? c.decodeIfPresent([Lenient<Way>].self, forKey: .ways)) ?? []).compactMap(\.value)
        railKey = (try? c.decodeIfPresent(String.self, forKey: .railKey)).flatMap(Self.cleanedKey)
    }

    /// Letters, digits, dashes and underscores: what a key is made of, and nothing that could break out of a header.
    public static func cleanedKey(_ text: String) -> String? {
        let key = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, key.count <= maxKeyLength, key.unicodeScalars.allSatisfy({ scalar in
            scalar.isASCII && (scalar.properties.isAlphabetic || (48...57).contains(scalar.value) || scalar == "-" || scalar == "_")
        }) else { return nil }
        return key
    }

    /// Saves the key, or removes it with nil or a blank. False when it isn't one.
    @discardableResult
    public mutating func setRailKey(_ text: String?) -> Bool {
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            railKey = nil
            return true
        }
        guard let key = Self.cleanedKey(text) else { return false }
        railKey = key
        return true
    }

    public func way(_ id: Way.ID) -> Way? { ways.first { $0.id == id } }

    /// The way to an event. The longest name that fits says the most about which.
    public func way(for event: FamilyEvent) -> Way? {
        guard !ways.isEmpty else { return nil }
        let texts = Way.texts(of: event)
        return ways.filter { $0.leads(to: texts) }.max { ($0.key.count, $1.name) < ($1.key.count, $0.name) }
    }

    /// The way by the name it was given: "work", "the ballet".
    public func way(named name: String) -> Way? {
        let asked = Way.key(name)
        return asked.isEmpty ? nil : ways.first { $0.key == asked }
    }

    /// Whether a name is one already kept, or is in the title or place of one of these events.
    public func knows(_ name: String, events: [FamilyEvent]) -> Bool {
        if way(named: name) != nil { return true }
        guard let asked = Way(name: name, steps: [.walk()]) else { return false }
        return events.contains { asked.leads(to: $0) }
    }

    /// Keeps it, in place of the one with its id or its name. The oldest goes when there are too many.
    public mutating func set(_ way: Way) {
        if let index = ways.firstIndex(where: { $0.id == way.id }) {
            ways[index] = way
            ways.removeAll { $0.id != way.id && $0.key == way.key }
        } else {
            ways.removeAll { $0.key == way.key }
            ways.append(way)
        }
        if ways.count > Self.most { ways.removeFirst(ways.count - Self.most) }
    }

    public mutating func remove(_ id: Way.ID) { ways.removeAll { $0.id == id } }
    public mutating func removeAll() { ways = [] }

    /// Without what belongs to this device.
    var forAnotherDevice: WayBook {
        var copy = self
        copy.railKey = nil
        return copy
    }

    /// The ways a copy brings, with this device's own key.
    func restoring(_ copy: WayBook) -> WayBook {
        var next = copy
        next.railKey = railKey
        return next
    }
}

extension Vault {
    public var tflStatusOn: Bool { policy.allows(.read, on: .tflStatus) }
    public var nationalRailOn: Bool { policy.allows(.read, on: .nationalRail) }

    /// For one look at how a line or a train is running: the one host of that source, while it is on, and nothing that
    /// another source or a brain declares.
    public func wayGuard(for check: WayCheck) -> NetworkGuard {
        NetworkGuard(allowing: policy.allows(.read, on: check.source) ? [check.host] : [])
    }
}
