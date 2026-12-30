import Foundation

// The Board as a screen of its own, on an iPad standing on its charger (Michael, 30 Dec 2026). An iPad
// has no StandBy, so Inglenook does it. Putting the Board up locks Inglenook as Lock now does, and the
// screen reads what the widget reads: the calendar and Reminders live, and `LockScreenSettings`. So
// someone walking past sees no more than the widget would show, and anything else asks for Face ID.
// Here is how it behaves; what it shows is in `DockedBoard`.

/// How the Board behaves while it is up, chosen in Settings and kept in the vault with the app's other
/// settings. Times of day and switches: nothing about the family.
public struct DockedScreen: Codable, Sendable, Hashable {
    /// Whether the screen stays on away from the charger too. Off to start with, so a flat battery is
    /// never the Board's doing.
    public var awakeOnBattery: Bool
    /// Whether it dims in the evening.
    public var dims: Bool
    /// When it dims and when it brightens again, in minutes after midnight.
    public private(set) var dimFrom: Int
    public private(set) var dimUntil: Int
    /// How roughly the weather is asked for while the Board is up. Taken as the Board goes up.
    public var weatherAccuracy: WeatherAccuracy

    public static let minutesInADay = 24 * 60
    /// How long a touch brightens a dimmed screen for.
    public static let brightFor: TimeInterval = 60

    public init(awakeOnBattery: Bool = false, dims: Bool = true, dimFrom: Int = 21 * 60, dimUntil: Int = 7 * 60,
                weatherAccuracy: WeatherAccuracy = .fiveKm) {
        self.awakeOnBattery = awakeOnBattery
        self.dims = dims
        self.dimFrom = Self.clamped(dimFrom)
        self.dimUntil = Self.clamped(dimUntil)
        self.weatherAccuracy = weatherAccuracy
    }

    public static let standard = DockedScreen()

    enum CodingKeys: String, CodingKey { case awakeOnBattery, dims, dimFrom, dimUntil, weatherAccuracy }

    /// Anything missing or unreadable is as a new install has it, but an accuracy this build can't read is
    /// the roughest there is.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let fresh = Self.standard
        self.init(awakeOnBattery: (try? c.decodeIfPresent(Bool.self, forKey: .awakeOnBattery)) ?? fresh.awakeOnBattery,
                  dims: (try? c.decodeIfPresent(Bool.self, forKey: .dims)) ?? fresh.dims,
                  dimFrom: (try? c.decodeIfPresent(Int.self, forKey: .dimFrom)) ?? fresh.dimFrom,
                  dimUntil: (try? c.decodeIfPresent(Int.self, forKey: .dimUntil)) ?? fresh.dimUntil,
                  weatherAccuracy: c.contains(.weatherAccuracy)
                      ? (try? c.decode(WeatherAccuracy.self, forKey: .weatherAccuracy)) ?? .fiftyKm : fresh.weatherAccuracy)
    }

    private static func clamped(_ minutes: Int) -> Int { min(max(minutes, 0), minutesInADay - 1) }

    public mutating func setDimFrom(_ minutes: Int) { dimFrom = Self.clamped(minutes) }
    public mutating func setDimUntil(_ minutes: Int) { dimUntil = Self.clamped(minutes) }

    /// Whether to keep the screen from sleeping. When not, the iPad locks itself in its own time.
    public func staysAwake(charging: Bool) -> Bool { charging || awakeOnBattery }

    /// Whether the screen is dim at `now`: between the two times, over midnight or not, and not within a
    /// minute of a touch. The same two times is no time at all.
    public func isDim(at now: Date, touchedAt: Date? = nil, calendar: Calendar) -> Bool {
        guard dims, dimFrom != dimUntil else { return false }
        // Either side of now: the clock on screen is the minute's start, just before a touch in that minute.
        if let touchedAt, abs(now.timeIntervalSince(touchedAt)) < Self.brightFor { return false }
        let parts = calendar.dateComponents([.hour, .minute], from: now)
        let minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        return dimFrom < dimUntil ? minute >= dimFrom && minute < dimUntil : minute >= dimFrom || minute < dimUntil
    }
}

/// Moves what the screen shows a few points every five minutes, so nothing burns in. It goes round a small
/// square and through the middle, so over 45 minutes it is nowhere longer than anywhere else.
public enum DockedShift {
    /// The furthest it goes from its place, each way. The page leaves more margin than this.
    public static let most: Double = 6
    static let every: TimeInterval = 5 * 60
    private static let round: [(x: Double, y: Double)] = [(0, 0), (1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0), (-1, -1), (0, -1), (1, -1)]

    public static func offset(at date: Date) -> (x: Double, y: Double) {
        let step = Int((date.timeIntervalSinceReferenceDate / every).rounded(.down)) % round.count
        let place = round[step < 0 ? step + round.count : step]
        return (place.x * most, place.y * most)
    }
}

/// Kept in `LockScreenSettings` only while the Board is up as a screen, so it comes back after the iPad
/// restarts Inglenook: how it behaves, when it was put up, and with Weather on the forecast, the rounded
/// area it is for and the requests made for it since. No words of the family's. Unlocking takes it out, and so does anything that switches the briefing off.
public struct LockScreenDocked: Codable, Sendable, Equatable {
    public var screen: DockedScreen
    /// When it was put up, which is when the meals and check-ins outside the vault were last written.
    public var since: Date
    /// The forecast as the app last had it, for the docked Board alone (`DockedForecast`). Nil with Weather off.
    public var forecast: DockedForecast?
    /// Where the forecast is for, rounded to `screen.weatherAccuracy` and never finer. It has no name, and the
    /// Board never shows it. Nil with Weather off, and then nothing is asked for.
    public private(set) var area: GeoPoint?
    /// The latest requests to Apple Weather, oldest first, and those before them counted by day, for the Sent
    /// log at the next unlock.
    public internal(set) var requests: [DockedWeatherRequest] = []
    public internal(set) var tallies: [SendTally] = []

    /// - Parameter point: where the app's own forecast is for, which is rounded here and never kept.
    public init(screen: DockedScreen, since: Date, forecast: DockedForecast? = nil, point: GeoPoint? = nil) {
        self.screen = screen
        self.since = since
        self.forecast = forecast
        area = point.flatMap { screen.weatherAccuracy.area($0) }
    }

    enum CodingKeys: String, CodingKey { case screen, since, forecast, area, requests, tallies }

    /// A forecast, area or request this build can't read is left out, and the Board still comes back.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        screen = try c.decode(DockedScreen.self, forKey: .screen)
        since = try c.decode(Date.self, forKey: .since)
        forecast = try? c.decodeIfPresent(DockedForecast.self, forKey: .forecast)
        area = try? c.decodeIfPresent(GeoPoint.self, forKey: .area)
        requests = ((try? c.decodeIfPresent([Lenient<DockedWeatherRequest>].self, forKey: .requests)) ?? []).compactMap(\.value)
        tallies = ((try? c.decodeIfPresent([Lenient<SendTally>].self, forKey: .tallies)) ?? []).compactMap(\.value)
    }
}
