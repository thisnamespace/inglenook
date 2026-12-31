import Foundation

/// Where travel times start from.
public enum TravelStart: String, Codable, Sendable, CaseIterable, Hashable {
    /// Home, if it is saved.
    case home
    /// Where the device is, while Inglenook is open.
    case currentLocation

    public var label: String {
        switch self {
        case .home: "Home"
        case .currentLocation: "Where I am"
        }
    }
}

/// A place the user saved, such as home. Kept in the vault, never anywhere else.
public struct SavedPlace: Codable, Sendable, Hashable {
    public static let maxNameLength = 120

    /// What the user typed, or "Where I was" when it came from their location.
    public var name: String
    public var point: GeoPoint

    public init(name: String, point: GeoPoint) {
        let oneLine = name.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        self.name = String(oneLine.prefix(Self.maxNameLength))
        self.point = point
    }
}

/// Home, work and travel: which app opens each journey, and how leave-by times are worked out.
/// Kept in the vault.
public struct TravelSettings: Codable, Sendable, Hashable {
    public static let marginRange = 0...60
    public static let standardMargin = 5

    public var apps: JourneyApps
    /// How the family usually travels, for leave-by times and the first Directions choice.
    public var usualMode: TravelMode
    public var start: TravelStart
    /// Saved in the vault only when the user chooses to (Michael's decision, 13 Dec 2026).
    public var home: SavedPlace?
    /// Minutes to spare on top of the journey. A setting, starting at 5 (decision 2).
    public var marginMinutes: Int {
        didSet { marginMinutes = Self.clampedMargin(marginMinutes) }
    }

    public init(apps: JourneyApps = .standard, usualMode: TravelMode = .driving, start: TravelStart = .currentLocation,
                home: SavedPlace? = nil, marginMinutes: Int = TravelSettings.standardMargin) {
        self.apps = apps
        self.usualMode = usualMode
        self.start = start
        self.home = home
        self.marginMinutes = Self.clampedMargin(marginMinutes)
    }

    public static let standard = TravelSettings()

    static func clampedMargin(_ minutes: Int) -> Int {
        min(max(minutes, marginRange.lowerBound), marginRange.upperBound)
    }

    enum CodingKeys: String, CodingKey { case apps, usualMode, start, home, marginMinutes }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        apps = (try? c.decodeIfPresent(JourneyApps.self, forKey: .apps)) ?? .standard
        usualMode = (try? c.decodeIfPresent(TravelMode.self, forKey: .usualMode)) ?? .driving
        start = (try? c.decodeIfPresent(TravelStart.self, forKey: .start)) ?? .currentLocation
        home = try? c.decodeIfPresent(SavedPlace.self, forKey: .home)
        marginMinutes = Self.clampedMargin((try? c.decodeIfPresent(Int.self, forKey: .marginMinutes)) ?? Self.standardMargin)
    }

    /// Where a journey starts: home when chosen and saved, otherwise the device's location if known.
    public func origin(currentLocation: GeoPoint?) -> GeoPoint? {
        if start == .home, let home { return home.point }
        return currentLocation
    }
}

/// How long Apple Maps says one journey takes. Held in memory only, never in the vault: it is
/// worked out from a calendar event, which is read live (rule 6).
public struct TravelEstimate: Sendable, Hashable {
    public var eventID: String
    /// The event's start when it was looked up, so a moved event is looked up again.
    public var eventStart: Date
    public var mode: TravelMode
    public var from: GeoPoint
    public var seconds: TimeInterval
    public var lookedUp: Date

    public init(eventID: String, eventStart: Date, mode: TravelMode, from: GeoPoint, seconds: TimeInterval, lookedUp: Date) {
        self.eventID = eventID
        self.eventStart = eventStart
        self.mode = mode
        self.from = from
        self.seconds = seconds
        self.lookedUp = lookedUp
    }
}

/// Works out when to leave for the events that have a place, from Apple Maps' travel times.
/// Plain code, no AI: the app asks MapKit, and everything else is here.
public enum LeaveByPlanner {
    /// Only events starting within this long get a leave-by time (plan, section 2: the next day).
    public static let lookAhead: TimeInterval = 24 * 3600
    /// At most this many lookups at each refresh, well inside MapKit's limits.
    public static let maxLookups = 8
    /// A travel time this old is looked up again.
    public static let freshFor: TimeInterval = 30 * 60
    /// The nudge comes this long before the leave-by time.
    public static let nudgeLead: TimeInterval = 10 * 60
    /// The most leave-by nudges scheduled at once, the soonest, counted in iOS's 64 (`CheckInPlanner.budget`).
    public static let maxNudges = 8
    /// A start this far from where the last lookup began counts as a different journey.
    public static let movedDegrees = 0.005

    /// True for an event that may get a leave-by time: timed, with a place, starting in the next day.
    public static func wantsTravelTime(_ event: FamilyEvent, now: Date) -> Bool {
        guard !event.isAllDay, event.start > now, event.start <= now.addingTimeInterval(lookAhead) else { return false }
        return JourneyDestination(event: event) != nil
    }

    /// The events to look up now, soonest first: those with no travel time yet, or one that is
    /// stale, for another way of travelling, from somewhere else, or for an event that has moved.
    /// - Parameter modes: how the family gets to an event, by its id, where they have said (`Way`).
    public static func lookups(events: [FamilyEvent], estimates: [String: TravelEstimate], mode: TravelMode, modes: [String: TravelMode] = [:],
                               from origin: GeoPoint, now: Date) -> [FamilyEvent] {
        events
            .filter { wantsTravelTime($0, now: now) }
            .filter { event in
                guard let known = estimates[event.id] else { return true }
                let by = modes[event.id] ?? mode
                return known.eventStart != event.start || known.mode != by
                    || now.timeIntervalSince(known.lookedUp) > freshFor
                    || abs(known.from.latitude - origin.latitude) > movedDegrees
                    || abs(known.from.longitude - origin.longitude) > movedDegrees
            }
            .sorted { ($0.start, $0.id) < ($1.start, $1.id) }
            .prefix(maxLookups)
            .map { $0 }
    }

    /// When to leave: the start, less the journey and the margin, to the minute below.
    public static func leaveBy(start: Date, travel seconds: TimeInterval, marginMinutes: Int) -> Date {
        let raw = start.addingTimeInterval(-seconds - Double(max(marginMinutes, 0)) * 60)
        return Date(timeIntervalSinceReferenceDate: (raw.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
    }

    /// Each event's leave-by time, by event id, for the events that still want one and whose
    /// travel time matches the event as it is now.
    /// - Parameters:
    ///   - modes: as for `lookups`.
    ///   - sooner: minutes to take off for trouble on the way, by event id (`WayTrouble`).
    public static func times(events: [FamilyEvent], estimates: [String: TravelEstimate], mode: TravelMode, modes: [String: TravelMode] = [:],
                             sooner: [String: Int] = [:], marginMinutes: Int, now: Date) -> [String: Date] {
        var result: [String: Date] = [:]
        for event in events where wantsTravelTime(event, now: now) {
            let by = modes[event.id] ?? mode
            guard let known = estimates[event.id], known.eventStart == event.start, known.mode == by else { continue }
            // "Be there by" on the event comes before its start (`EventLines`).
            result[event.id] = leaveBy(start: event.arrival(), travel: known.seconds, marginMinutes: marginMinutes + max(sooner[event.id] ?? 0, 0))
        }
        return result
    }

    /// "Leave by 16:35", in the 24 hour clock as the briefing words times.
    public static func label(_ date: Date, calendar: Calendar) -> String {
        label(date) { BriefingBuilder.time($0, calendar) }
    }

    /// The same inside Inglenook.
    /// - Parameter time: how a time is written, so the device's 12 or 24 hour setting decides.
    public static func label(_ date: Date, time: (Date) -> String) -> String { "Leave by " + time(date) }

    // MARK: Nudge

    /// One nudge per event, 10 minutes before its leave-by time, worded at the briefing level:
    /// at Counts only, the time and no title or place. None with the briefing off, and at most
    /// `maxNudges`, the soonest.
    public static func nudges(events: [FamilyEvent], times: [String: Date], level: BriefingLevel,
                              now: Date, calendar: Calendar) -> [Nudge] {
        guard level != .off else { return [] }
        let nudges = events.sorted { ($0.start, $0.id) < ($1.start, $1.id) }.compactMap { event -> Nudge? in
            guard let leave = times[event.id] else { return nil }
            let fire = leave.addingTimeInterval(-nudgeLead)
            guard fire > now else { return nil }
            let body: String
            switch level {
            case .details: body = "\(label(leave, calendar: calendar)) for \(BriefingBuilder.short(event.title))."
            case .summary, .off: body = "\(label(leave, calendar: calendar)) for your next event."
            }
            return Nudge(key: lockScreenKey(event), kind: .leaveBy, fire: fire, title: "Time to go soon", body: body)
        }
        return Array(nudges.prefix(maxNudges))
    }

    // MARK: Outside the lock

    /// Opaque: a hash of the event's id and start, so the file outside the vault holds no
    /// identifier, title or place.
    public static func lockScreenKey(_ event: FamilyEvent) -> String {
        NudgeBuilder.key("leaveby", event.id, String(Int(event.start.timeIntervalSince1970)))
    }

    /// The leave-by times the briefing may show while Inglenook is locked, under hashed keys.
    /// Nil when there are none or the briefing is off.
    public static func lockScreenCopy(events: [FamilyEvent], times: [String: Date], level: BriefingLevel) -> [String: Date]? {
        guard level != .off else { return nil }
        var copy: [String: Date] = [:]
        for event in events { if let leave = times[event.id] { copy[lockScreenKey(event)] = leave } }
        return copy.isEmpty ? nil : copy
    }

    /// Turns the copy outside the lock back into times by event id, for the events read live.
    public static func times(fromLockScreen copy: [String: Date]?, events: [FamilyEvent]) -> [String: Date] {
        guard let copy, !copy.isEmpty else { return [:] }
        var result: [String: Date] = [:]
        for event in events { if let leave = copy[lockScreenKey(event)] { result[event.id] = leave } }
        return result
    }
}
