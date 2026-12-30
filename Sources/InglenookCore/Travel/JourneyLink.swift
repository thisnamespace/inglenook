import Foundation

/// A place on the map: latitude and longitude in degrees.
public struct GeoPoint: Codable, Sendable, Hashable {
    public var latitude: Double
    public var longitude: Double

    /// Nil when either value is off the globe or not a number.
    public init?(latitude: Double, longitude: Double) {
        guard latitude.isFinite, longitude.isFinite, (-90...90).contains(latitude), (-180...180).contains(longitude),
              !(latitude == 0 && longitude == 0) else { return nil }
        self.latitude = latitude
        self.longitude = longitude
    }

    /// "51.50735,-0.12776": five decimal places, about a metre, as the map links take it.
    public var text: String {
        "\(Self.fixed(latitude)),\(Self.fixed(longitude))"
    }

    static func fixed(_ value: Double) -> String {
        let scaled = (value * 100_000).rounded()
        let sign = scaled < 0 ? "-" : ""
        let whole = Int(abs(scaled))
        let fraction = String(whole % 100_000)
        return sign + String(whole / 100_000) + "." + String(repeating: "0", count: 5 - fraction.count) + fraction
    }
}

/// How a journey is made.
public enum TravelMode: String, Codable, Sendable, CaseIterable, Hashable {
    case transit, driving, walking, cycling

    public var label: String {
        switch self {
        case .transit: "Public transport"
        case .driving: "Driving"
        case .walking: "Walking"
        case .cycling: "Cycling"
        }
    }

    /// For a menu: "By public transport".
    public var byLabel: String {
        switch self {
        case .transit: "By public transport"
        case .driving: "By car"
        case .walking: "On foot"
        case .cycling: "By bike"
        }
    }
}

/// The apps a journey can be handed to.
public enum JourneyApp: String, Codable, Sendable, CaseIterable, Hashable {
    case appleMaps, googleMaps, citymapper

    public var name: String {
        switch self {
        case .appleMaps: "Apple Maps"
        case .googleMaps: "Google Maps"
        case .citymapper: "Citymapper"
        }
    }
}

/// One row of Home, work and travel: a way of travelling, and for public transport, whether the
/// destination is in London.
public enum HandOffRoute: String, Codable, CodingKeyRepresentable, Sendable, CaseIterable, Hashable {
    case transitLondon, transitElsewhere, driving, walking, cycling

    public init(mode: TravelMode, inLondon: Bool) {
        switch mode {
        case .transit: self = inLondon ? .transitLondon : .transitElsewhere
        case .driving: self = .driving
        case .walking: self = .walking
        case .cycling: self = .cycling
        }
    }

    public var label: String {
        switch self {
        case .transitLondon: "Public transport in London"
        case .transitElsewhere: "Public transport elsewhere"
        case .driving: "Driving"
        case .walking: "Walking"
        case .cycling: "Cycling"
        }
    }

    /// Michael's choice (plan, section 3): Citymapper for London's public transport, Google Maps
    /// for other public transport and for driving, Apple Maps for walking and cycling.
    public var defaultApp: JourneyApp {
        switch self {
        case .transitLondon: .citymapper
        case .transitElsewhere, .driving: .googleMaps
        case .walking, .cycling: .appleMaps
        }
    }

    /// Citymapper is offered for public transport only.
    public var choices: [JourneyApp] {
        switch self {
        case .transitLondon, .transitElsewhere: [.citymapper, .googleMaps, .appleMaps]
        case .driving, .walking, .cycling: [.googleMaps, .appleMaps]
        }
    }
}

/// Which app opens each kind of journey. Kept in the vault.
public struct JourneyApps: Codable, Sendable, Hashable {
    /// Only the rows changed from their default.
    public private(set) var chosen: [HandOffRoute: JourneyApp]

    public init(chosen: [HandOffRoute: JourneyApp] = [:]) {
        self.chosen = [:]
        for (route, app) in chosen { set(app, for: route) }
    }

    public static let standard = JourneyApps()

    public func app(for route: HandOffRoute) -> JourneyApp {
        guard let app = chosen[route], route.choices.contains(app) else { return route.defaultApp }
        return app
    }

    /// A choice the row doesn't offer, such as Citymapper for driving, is ignored.
    public mutating func set(_ app: JourneyApp, for route: HandOffRoute) {
        guard route.choices.contains(app) else { return }
        chosen[route] = app == route.defaultApp ? nil : app
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        // A row or app from a newer version is dropped, so that row takes its default.
        let raw = (try? c.decode([String: String].self)) ?? [:]
        var apps = JourneyApps()
        for (key, value) in raw {
            if let route = HandOffRoute(rawValue: key), let app = JourneyApp(rawValue: value) { apps.set(app, for: route) }
        }
        self = apps
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(Dictionary(uniqueKeysWithValues: chosen.map { ($0.key.rawValue, $0.value.rawValue) }))
    }
}

/// Where a journey ends: an event's place, as the calendar has it, and its position when the
/// calendar knows it (a place picked from Maps in Apple's Calendar does).
public struct JourneyDestination: Sendable, Hashable {
    public static let maxNameLength = 200

    public var name: String
    public var point: GeoPoint?

    /// Nil when there is no place to go to.
    public init?(name: String, point: GeoPoint? = nil) {
        let oneLine = name.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
        guard !oneLine.isEmpty || point != nil else { return nil }
        self.name = String(oneLine.prefix(Self.maxNameLength))
        self.point = point
    }

    /// An event's place, or nil for an event with none.
    public init?(event: FamilyEvent) {
        self.init(name: event.location ?? "", point: event.place)
    }

    /// True when the destination is inside Greater London, by its position if known, otherwise
    /// by the word London or a London postcode in its name.
    public var isInLondon: Bool {
        if let point { return GreaterLondon.contains(point) }
        return GreaterLondon.mentioned(in: name)
    }
}

/// Greater London's bounds, plain code so it is tested on Linux. The outline is coarse, about a
/// kilometre at worst, which is enough to choose an app.
public enum GreaterLondon {
    /// Latitude and longitude of the boundary, clockwise from the north.
    static let outline: [(Double, Double)] = [
        (51.692, -0.105), (51.670, 0.010), (51.640, 0.090), (51.632, 0.200), (51.600, 0.270),
        (51.560, 0.330), (51.500, 0.270), (51.470, 0.215), (51.420, 0.160), (51.370, 0.150),
        (51.300, 0.060), (51.290, -0.040), (51.300, -0.150), (51.330, -0.250), (51.330, -0.320),
        (51.400, -0.410), (51.460, -0.510), (51.530, -0.500), (51.610, -0.500), (51.630, -0.400),
        (51.670, -0.250), (51.692, -0.180)
    ]

    public static func contains(_ point: GeoPoint) -> Bool {
        var inside = false
        var j = outline.count - 1
        for i in outline.indices {
            let (yi, xi) = outline[i], (yj, xj) = outline[j]
            if (yi > point.latitude) != (yj > point.latitude),
               point.longitude < (xj - xi) * (point.latitude - yi) / (yj - yi) + xi {
                inside.toggle()
            }
            j = i
        }
        return inside
    }

    /// "London", or a full London postcode such as "SW1A 1AA" or "E8 3PB", in a place's name.
    public static func mentioned(in text: String) -> Bool {
        let upper = text.uppercased()
        let words = upper.split { !$0.isLetter }
        if words.contains("LONDON") { return true }
        let pattern = "(?<![A-Z0-9])(EC|WC|NW|SE|SW|E|N|W)[0-9][0-9A-Z]? ?[0-9][A-Z]{2}(?![A-Z0-9])"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return false }
        return regex.firstMatch(in: upper, range: NSRange(upper.startIndex..., in: upper)) != nil
    }
}

/// What tapping Directions does: which app opens, and the link that opens it.
public struct JourneyHandOff: Sendable, Hashable {
    public var app: JourneyApp
    public var url: URL
    /// True when the chosen app isn't on this device, so its website opens instead.
    public var website: Bool

    /// "Directions in Citymapper", "Directions on the Google Maps website".
    public var label: String {
        website ? "\(app.name) website" : app.name
    }
}

/// Builds the links that hand a journey to Apple Maps, Google Maps or Citymapper. Only the
/// destination's name and position go into a link, with the time to be there by for Citymapper, whose
/// links take one, and only when the user taps: Inglenook itself sends nothing, so no host is added.
/// Never where from, who, or what the event is. The other app's own privacy then applies.
public enum JourneyLink {
    /// The app the user chose for this journey, or the fallback when it isn't installed: Apple
    /// Maps for walking and cycling, otherwise the chosen app's website.
    /// - Parameter installed: the apps on this device besides Apple Maps, which is always there.
    /// - Parameter arriving: when to be there. Only Citymapper's link has a place for it.
    public static func handOff(to destination: JourneyDestination, by mode: TravelMode, apps: JourneyApps,
                               installed: Set<JourneyApp>, arriving: Date? = nil) -> JourneyHandOff? {
        let route = HandOffRoute(mode: mode, inLondon: destination.isInLondon)
        let chosen = apps.app(for: route)
        if chosen == .appleMaps || installed.contains(chosen) {
            return url(for: chosen, to: destination, by: mode, arriving: arriving).map { JourneyHandOff(app: chosen, url: $0, website: false) }
        }
        if mode == .walking || mode == .cycling {
            return url(for: .appleMaps, to: destination, by: mode).map { JourneyHandOff(app: .appleMaps, url: $0, website: false) }
        }
        return url(for: chosen, to: destination, by: mode, arriving: arriving).map { JourneyHandOff(app: chosen, url: $0, website: true) }
    }

    /// The link for one app. Google Maps' and Citymapper's are web links that open their app when
    /// it is installed, and their website when it isn't.
    public static func url(for app: JourneyApp, to destination: JourneyDestination, by mode: TravelMode, arriving: Date? = nil,
                           timeZone: TimeZone = .current) -> URL? {
        var parts: URLComponents
        switch app {
        case .appleMaps:
            parts = URLComponents(string: "https://maps.apple.com/directions")!
            parts.queryItems = [
                URLQueryItem(name: "destination", value: destination.point?.text ?? destination.name),
                URLQueryItem(name: "mode", value: appleMode(mode))
            ]
        case .googleMaps:
            parts = URLComponents(string: "https://www.google.com/maps/dir/")!
            parts.queryItems = [
                URLQueryItem(name: "api", value: "1"),
                URLQueryItem(name: "destination", value: destination.point?.text ?? destination.name),
                URLQueryItem(name: "travelmode", value: googleMode(mode))
            ]
        case .citymapper:
            parts = URLComponents(string: "https://citymapper.com/directions")!
            var items: [URLQueryItem] = []
            if let point = destination.point {
                items.append(URLQueryItem(name: "endcoord", value: point.text))
            } else {
                items.append(URLQueryItem(name: "endaddress", value: destination.name))
            }
            if !destination.name.isEmpty { items.append(URLQueryItem(name: "endname", value: destination.name)) }
            if let arriving { items.append(URLQueryItem(name: "arrival_time", value: arrivalText(arriving, timeZone: timeZone))) }
            parts.queryItems = items
        }
        // "+" means a space in a query, so a "+" in a place's name is written out.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return parts.url
    }

    /// "2027-01-14T21:00+00:00", as Citymapper's links take it.
    static func arrivalText(_ date: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let offset = timeZone.secondsFromGMT(for: date) / 60
        func two(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }
        let time = two(parts.hour ?? 0) + ":" + two(parts.minute ?? 0)
        let zone = (offset < 0 ? "-" : "+") + two(abs(offset) / 60) + ":" + two(abs(offset) % 60)
        return MealDay.stamp(date, calendar: calendar) + "T" + time + zone
    }

    static func appleMode(_ mode: TravelMode) -> String {
        switch mode {
        case .transit: "transit"
        case .driving: "driving"
        case .walking: "walking"
        case .cycling: "cycling"
        }
    }

    static func googleMode(_ mode: TravelMode) -> String {
        switch mode {
        case .transit: "transit"
        case .driving: "driving"
        case .walking: "walking"
        case .cycling: "bicycling"
        }
    }
}
