import Foundation

// The docked Board's weather, asked for while Inglenook is locked (Michael's decision, 30 Dec 2026: "refresh
// while locked let user specify accuracy in settings"). About once an hour, only while the Board is up and in
// front with Weather on. The file outside the vault holds what that needs: the family's area, rounded as
// roughly as they chose, and each request made, for the Sent log at the next unlock (rule 1).

/// How roughly the docked Board's weather is asked for. Apple Weather gets only the rounded point, and only
/// the rounded point is ever outside the vault.
public enum WeatherAccuracy: String, Codable, Sendable, CaseIterable, Identifiable {
    case oneKm, fiveKm, twentyFiveKm, fiftyKm

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .oneKm: "About 1 km"
        case .fiveKm: "About 5 km"
        case .twentyFiveKm: "About 25 km"
        case .fiftyKm: "About 50 km"
        }
    }

    /// Squares to a degree of latitude, which is 111 km: 1.1, 5.6, 28 and 56 km tall.
    private var squares: Double {
        switch self {
        case .oneKm: 100
        case .fiveKm: 20
        case .twentyFiveKm: 4
        case .fiftyKm: 2
        }
    }

    /// The middle of the square the point is in, so everyone in a square gives the same one. A degree of
    /// longitude narrows away from the equator, so there each square is a whole number of times as many
    /// degrees wide, and is never narrower than it is tall. Nil for a square whose middle isn't a place.
    public func area(_ point: GeoPoint) -> GeoPoint? {
        let latitude = Self.round(point.latitude, per: squares)
        // Worked out from the rounded latitude, so it says nothing finer than that does.
        let wide = (1 / max(cos(latitude * .pi / 180), 0.05)).rounded(.up)
        let longitude = min(max(Self.round(point.longitude, per: squares / wide), -180), 180)
        return GeoPoint(latitude: min(max(latitude, -90), 90), longitude: longitude)
    }

    /// Plus zero, so a point just west of a line isn't told apart as minus zero.
    private static func round(_ value: Double, per squares: Double) -> Double { (value * squares).rounded() / squares + 0 }
}

/// One request to Apple Weather made while the Board was up. When, and how it ended: never what for or where.
public struct DockedWeatherRequest: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var at: Date
    public var outcome: SendOutcome

    public init(id: UUID = UUID(), at: Date, outcome: SendOutcome = .sending) {
        self.id = id
        self.at = at
        self.outcome = outcome
    }
}

extension LockScreenDocked {
    /// The wait after a request that failed, doubled each time up to an hour: soon enough to notice the network
    /// coming back, and not one every minute through a night without it.
    static let firstRetry: TimeInterval = 5 * 60
    /// How many of the latest requests are kept one by one, for when to ask next. Those before are counted by
    /// day, so the file stays small however long the Board is up.
    static let keptWhole = 12

    /// Whether to ask Apple Weather now: an hour after the last answer, or sooner after a failure. Never with
    /// no area, which is how Weather being off is kept.
    public func weatherIsDue(at now: Date) -> Bool {
        guard area != nil else { return false }
        guard let last = requests.last else { return WeatherRules.isDue(last: forecast?.fetched, now: now) }
        // The clock was put back: how long ago it was isn't known.
        let since = now.timeIntervalSince(last.at)
        guard since >= 0 else { return true }
        switch last.outcome {
        case .answered:
            return since >= WeatherRules.goodFor
        case .sending:
            // Still waiting, or cut off as Inglenook was closed.
            return since > SendLog.noAnswerAfter
        case .refused, .failed, .timedOut, .handedOver, .carriedOn, .carriedOnClosed:
            let failures = requests.reversed().prefix { $0.outcome != .answered }.count
            return since >= min(Self.firstRetry * pow(2, Double(min(failures, 10) - 1)), WeatherRules.goodFor)
        }
    }

    /// Notes a request before it goes. Returns its id, for `endRequest`.
    public mutating func beginRequest(at now: Date, calendar: Calendar = .current) -> UUID {
        let request = DockedWeatherRequest(at: now)
        requests.append(request)
        while requests.count > Self.keptWhole { Self.count(requests.removeFirst(), in: &tallies, calendar: calendar) }
        return request.id
    }

    /// How a request ended. False when it isn't one of this Board's, as after an unlock.
    @discardableResult
    public mutating func endRequest(_ id: UUID, _ outcome: SendOutcome) -> Bool {
        guard let index = requests.firstIndex(where: { $0.id == id }) else { return false }
        requests[index].outcome = outcome
        return true
    }

    /// Every request since the Board went up, counted by day, for the Sent log. Each is in one tally, once.
    public func dailyTallies(calendar: Calendar) -> [SendTally] {
        var all = tallies
        for request in requests { Self.count(request, in: &all, calendar: calendar) }
        // Only the latest can still be waiting: one is asked at a time. An earlier one was cut off.
        if let last = requests.last, last.outcome == .sending, let index = all.indices.last {
            all[index].unanswered -= 1
            all[index].waiting = last.id
        }
        return all
    }

    private static func count(_ request: DockedWeatherRequest, in tallies: inout [SendTally], calendar: Calendar) {
        let missed = request.outcome == .answered ? 0 : 1
        guard let index = tallies.indices.last, calendar.isDate(tallies[index].first, inSameDayAs: request.at) else {
            tallies.append(SendTally(id: request.id, first: request.at, last: request.at, count: 1, unanswered: missed))
            return
        }
        // Either way round, in case the clock was put back.
        tallies[index].first = min(tallies[index].first, request.at)
        tallies[index].last = max(tallies[index].last, request.at)
        tallies[index].count += 1
        tallies[index].unanswered += missed
    }
}
