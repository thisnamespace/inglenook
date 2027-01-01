import Foundation

// A whole day out (Michael, 30 Dec 2026): not one place but the day round it. When to leave, how to get there,
// where to park, lunch, the weather, what to take and what it is likely to cost, fitted round naps, meals,
// bedtime and what is in the calendar already. Plain code from what Apple Maps and Apple Weather gave, so it
// needs no brain (rule 12). It never says what it doesn't know: whether a car park is free or has a space,
// whether a café can cook for an allergy, or what a place charges.

/// How big a day anyone wants.
public enum DayOutSize: String, Codable, Sendable, CaseIterable, Identifiable {
    case big, nearby, home

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .big: "A day out"
        case .nearby: "An hour nearby"
        case .home: "At home"
        }
    }
}

/// How the family likes to go, kept with the days out.
public struct DayOutWishes: Codable, Sendable, Equatable {
    public static let usualLunch = 12 * 60 + 30
    public static let mostPence = 100_000

    /// How to get there. Nil for however the family usually travels.
    public var mode: TravelMode?
    /// "Keep it under", typed. Nil for no limit.
    public var keepUnderPence: Int?
    /// Minutes after midnight. Nil for half past twelve.
    public var lunchAt: Int?
    /// Home by then for tea, in minutes after midnight. Nil when it doesn't matter.
    public var teaAt: Int?

    public init(mode: TravelMode? = nil, keepUnderPence: Int? = nil, lunchAt: Int? = nil, teaAt: Int? = nil) {
        self.mode = mode
        self.keepUnderPence = keepUnderPence
        self.lunchAt = lunchAt
        self.teaAt = teaAt
    }

    enum CodingKeys: String, CodingKey { case mode, keepUnderPence, lunchAt, teaAt }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mode = (try? c.decodeIfPresent(TravelMode.self, forKey: .mode)) ?? nil
        keepUnderPence = ((try? c.decodeIfPresent(Int.self, forKey: .keepUnderPence)) ?? nil).flatMap { (1...Self.mostPence).contains($0) ? $0 : nil }
        lunchAt = ((try? c.decodeIfPresent(Int.self, forKey: .lunchAt)) ?? nil).flatMap(Self.minutes)
        teaAt = ((try? c.decodeIfPresent(Int.self, forKey: .teaAt)) ?? nil).flatMap(Self.minutes)
    }

    static func minutes(_ value: Int) -> Int? { (0..<24 * 60).contains(value) ? value : nil }

    /// "£40" or "40" as typed. Nil for anything else, and for nothing.
    public static func pence(typed text: String) -> Int? {
        Bills.pence(from: text).flatMap { (1...mostPence).contains($0) ? $0 : nil }
    }
}

/// A child's usual nap, in Settings, People and invites. Days out go round it.
public struct NapTime: Codable, Sendable, Hashable {
    public static let lengths = [30, 45, 60, 90, 120, 150, 180]

    /// Minutes after midnight.
    public var start: Int
    public var minutes: Int

    public init(start: Int = 13 * 60, minutes: Int = 60) {
        self.start = min(max(start, 0), 24 * 60 - 1)
        self.minutes = min(max(minutes, 15), 240)
    }

    enum CodingKeys: String, CodingKey { case start, minutes }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(start: try c.decode(Int.self, forKey: .start), minutes: try c.decode(Int.self, forKey: .minutes))
    }
}

// MARK: When

/// The order of the day.
public struct DayOutTimes: Sendable, Hashable {
    public let leave: Date
    public let arrive: Date
    public let goHome: Date
    public let home: Date
    /// Lunch while you are there. Nil when it is before or after.
    public let lunch: Date?
    /// Said when there is no lunch there: "Have lunch before you leave".
    public let lunchNote: String?
    /// What it was fitted round: "Juno's nap falls in the car on the way home".
    public let notes: [String]

    public var minutesThere: Int { Int(goHome.timeIntervalSince(arrive) / 60) }
}

public enum DayOutClock {
    /// Kept clear on either side of something in the calendar.
    static let clear = 15
    static let lunchMinutes = 45
    /// Home this long before the first child's bedtime, for a bath and a story.
    static let beforeBed = 60

    /// Whether something in the calendar takes the time of anyone going.
    static func counts(_ event: FamilyEvent, for names: [String]) -> Bool {
        !event.isAllDay && event.takesTime
            && (event.people.isEmpty || event.people.contains { person in names.contains { $0.caseInsensitiveCompare(person) == .orderedSame } })
    }

    /// When to leave, eat and be home, or nil when a visit doesn't fit the time there is.
    /// - Parameters:
    ///   - minutes: one way.
    ///   - events: the calendar for that day, read live. Empty with Calendars off.
    public static func times(for kind: OutingKind, minutes: Int, by mode: TravelMode, plan: OutingPlan, wishes: DayOutWishes = DayOutWishes(),
                             events: [FamilyEvent] = [], calendar: Calendar) -> DayOutTimes? {
        let day = calendar.startOfDay(for: plan.start)
        func at(_ minutes: Int) -> Date { calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day) ?? day }
        func later(_ date: Date, _ minutes: Int) -> Date { date.addingTimeInterval(Double(minutes) * 60) }
        func between(_ from: Date, _ to: Date) -> Int { Int(to.timeIntervalSince(from) / 60) }
        func overlap(_ from: Date, _ to: Date, _ start: Date, _ end: Date) -> Int { max(0, between(max(from, start), min(to, end))) }

        // Home for tea, and well before the first bedtime, when the family has said either.
        var latest = plan.end
        var notes: [String] = []
        let sleepers = plan.going.filter { $0.stage == .child }.compactMap { child in child.bedtime.map { (child: child, at: $0) } }
        if let first = sleepers.min(by: { $0.at < $1.at }), at(first.at - beforeBed) > plan.start, at(first.at - beforeBed) < latest {
            latest = at(first.at - beforeBed)
            notes.append("Home well before \(first.child.name)'s bedtime")
        }
        if let tea = wishes.teaAt, at(tea) > later(plan.start, 120), at(tea) < latest {
            latest = at(tea)
            notes = ["Home in time for tea"]
        }

        // The longest stretch with nothing in it for anyone going.
        let names = plan.going.map(\.name)
        let busy = events.filter { $0.start < latest && $0.end > plan.start && counts($0, for: names) }.sorted { $0.start < $1.start }
        var best: (from: Date, to: Date, after: FamilyEvent?, before: FamilyEvent?)?
        var cursor = plan.start
        var last: FamilyEvent?
        for event in busy {
            let to = later(event.start, -clear)
            if to > cursor, best.map({ between(cursor, to) > between($0.from, $0.to) }) ?? true { best = (cursor, to, last, event) }
            if later(event.end, clear) > cursor {
                cursor = later(event.end, clear)
                last = event
            }
        }
        if latest > cursor, best.map({ between(cursor, latest) > between($0.from, $0.to) }) ?? true { best = (cursor, latest, last, nil) }
        guard let gap = best else { return nil }

        let ride = max(5, (minutes + 4) / 5 * 5), visit = kind.visitMinutes
        let room = between(gap.from, gap.to) - 2 * ride - visit
        guard room >= 0 else { return nil }
        let naps = plan.going.filter { $0.stage == .child }.compactMap { child in
            child.nap.map { (child: child, from: at($0.start), to: later(at($0.start), $0.minutes)) }
        }
        let lunchtime = at(wishes.lunchAt ?? DayOutWishes.usualLunch)

        // Every quarter of an hour it could start, and how long to stay: asleep in the car is good, and
        // asleep while you are there isn't. All else being equal, sooner and for longer.
        var choice: (leave: Date, stay: Int, score: Double)?
        for wait in stride(from: 0, through: room, by: 15) {
            let leave = later(gap.from, wait), arrive = later(leave, ride)
            for more in stride(from: 0, through: min(room - wait, visit / 2), by: 15) {
                let go = later(arrive, visit + more), home = later(go, ride)
                var score = Double(more) * 0.2 - Double(wait) * 0.1
                for nap in naps {
                    score -= Double(overlap(nap.from, nap.to, arrive, go))
                    if mode == .driving { score += 0.5 * Double(overlap(nap.from, nap.to, leave, arrive) + overlap(nap.from, nap.to, go, home)) }
                }
                if overlap(lunchtime, later(lunchtime, lunchMinutes), leave, arrive) + overlap(lunchtime, later(lunchtime, lunchMinutes), go, home) > 0 { score -= 8 }
                if choice.map({ score > $0.score }) ?? true { choice = (leave, visit + more, score) }
            }
        }
        guard let picked = choice else { return nil }
        let arrive = later(picked.leave, ride), go = later(arrive, picked.stay), home = later(go, ride)

        if let after = gap.after, picked.leave < later(gap.from, 60) { notes.insert("After \(after.title)", at: 0) }
        if let before = gap.before { notes.insert("Back before \(before.title) at \(BriefingBuilder.time(before.start, calendar))", at: 0) }
        for nap in naps {
            let length = between(nap.from, nap.to), name = nap.child.name
            if overlap(nap.from, nap.to, arrive, go) > length / 3 {
                notes.append("\(name)'s nap at \(BriefingBuilder.time(nap.from, calendar)) falls while you're there")
            } else if mode == .driving, overlap(nap.from, nap.to, go, home) * 2 >= min(length, ride) {
                notes.append("\(name)'s nap falls in the car on the way home")
            } else if mode == .driving, overlap(nap.from, nap.to, picked.leave, arrive) * 2 >= min(length, ride) {
                notes.append("\(name)'s nap falls in the car on the way there")
            } else if nap.to <= picked.leave, nap.to > plan.start {
                notes.append("You leave after \(name)'s nap")
            }
        }

        var lunch: Date?, lunchNote: String?
        // At the usual time, or up to three quarters of an hour early so it is eaten before going home.
        let sitting = max(arrive, min(lunchtime, later(go, -lunchMinutes)))
        if abs(between(lunchtime, sitting)) <= (sitting > lunchtime ? 60 : lunchMinutes), later(sitting, lunchMinutes) <= go {
            lunch = sitting
        } else if arrive > lunchtime {
            // Nothing about lunch for somewhere to go once it is long past.
            lunchNote = picked.leave >= later(lunchtime, 150) ? nil : "Have lunch before you leave"
        } else {
            lunchNote = "Lunch once you're home"
        }
        return DayOutTimes(leave: picked.leave, arrive: arrive, goHome: go, home: home, lunch: lunch, lunchNote: lunchNote, notes: Array(notes.prefix(3)))
    }
}

// MARK: What is close by

extension GeoPoint {
    /// Distance over the ground in a straight line, in metres.
    public func metres(to other: GeoPoint) -> Double {
        let lat1 = latitude * .pi / 180, lat2 = other.latitude * .pi / 180
        let dLat = lat2 - lat1, dLon = (other.longitude - longitude) * .pi / 180
        let a = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * 6_371_000 * atan2(a.squareRoot(), (1 - a).squareRoot())
    }
}

/// A car park or somewhere to eat near a place, as Apple Maps has it.
public struct NearPlace: Sendable, Hashable, Identifiable {
    public enum Sort: Sendable, Hashable { case parking, food }

    public let name: String
    public let sort: Sort
    public let point: GeoPoint
    /// In a straight line from the place.
    public let metres: Double
    /// Named for the place itself: "Thornby Castle car park".
    public let isItsOwn: Bool
    public var id: String { "\(name) \(point.text)" }

    public init(name: String, sort: Sort, point: GeoPoint, near place: OutingPlace) {
        self.name = String(ProfileText.oneLine(name).prefix(OutingPlace.maxNameLength))
        self.sort = sort
        self.point = point
        metres = place.point.map { $0.metres(to: point) } ?? 0
        let its = OutingPlace.key(place.name)
        isItsOwn = its.count >= 4 && OutingPlace.key(name).hasPrefix(its)
    }

    /// About how long the walk is. Paths bend, so a quarter is added, at 80 metres a minute.
    public var walkMinutes: Int { max(1, Int((metres * 1.25 / 80).rounded(.up))) }

    static let furthest: [Sort: Double] = [.parking: 1_200, .food: 1_500]
    public static let show = 3

    /// The nearest first, a place's own before any other, each once.
    public static func nearest(_ sort: Sort, in found: [NearPlace]) -> [NearPlace] {
        var seen = Set<String>()
        return Array(found.filter { $0.sort == sort && !$0.name.isEmpty && $0.metres <= furthest[sort] ?? 0 }
            .sorted { $0.isItsOwn != $1.isItsOwn ? $0.isItsOwn : $0.metres != $1.metres ? $0.metres < $1.metres : $0.name < $1.name }
            .filter { seen.insert(OutingPlace.key($0.name)).inserted }
            .prefix(show))
    }
}

/// What is known of the weather there.
public enum DayOutWeather: Sendable, Hashable {
    /// Weather is off.
    case off
    /// More than ten days ahead, which is as far as Apple Weather goes.
    case tooFar
    /// Asked, and there was no answer.
    case unknown
    case day(WeatherDay)

    public static let furthestDays = 9

    /// Whether to ask at all.
    public static func isTooFar(_ day: Date, now: Date, calendar: Calendar) -> Bool {
        DueRules.daysBetween(calendar.startOfDay(for: now), calendar.startOfDay(for: day), calendar) > furthestDays
    }

    public var day: WeatherDay? {
        if case .day(let day) = self { day } else { nil }
    }
}

// MARK: The day itself

/// One whole day out, for one card.
public struct DayOut: Sendable, Hashable, Identifiable {
    /// Somewhere indoors for a wet day, close to the place.
    public struct WetDay: Sendable, Hashable {
        public let place: OutingPlace
        public let minutes: Int

        public init(place: OutingPlace, minutes: Int) {
            self.place = place
            self.minutes = minutes
        }
    }

    public let place: OutingPlace
    public let going: [FamilyProfile]
    public let mode: TravelMode
    /// One way.
    public let minutes: Int
    public let times: DayOutTimes
    /// Why it suits them, best first.
    public let reasons: [String]
    public let beenBefore: Bool
    /// The place's own page, as Apple Maps has it. Opened only by a tap.
    public var site: URL?
    /// Nil until looked for.
    public var parking: [NearPlace]?
    public var food: [NearPlace]?
    public var weather: DayOutWeather
    public var ifWet: WetDay?
    public var cost: DayOutCost?
    public var id: String { place.id }

    public init(place: OutingPlace, going: [FamilyProfile], mode: TravelMode, minutes: Int, times: DayOutTimes, reasons: [String],
                beenBefore: Bool, site: URL? = nil, weather: DayOutWeather = .off) {
        self.place = place
        self.going = going
        self.mode = mode
        self.minutes = minutes
        self.times = times
        self.reasons = reasons
        self.beenBefore = beenBefore
        self.site = site
        self.weather = weather
    }

    public var children: [FamilyProfile] { going.filter { $0.stage == .child } }

    /// Worth taking a picnic: outdoors, over lunch, and dry and warm enough.
    public var suitsAPicnic: Bool {
        guard place.kind.outdoors, times.lunch != nil, let day = weather.day else { return false }
        return day.high >= 14 && day.rainChance < 40
    }

    /// Worth knowing somewhere dry: it is outdoors, and rain is likely or can't be ruled out.
    public var wantsWetDay: Bool { place.kind.outdoors && (weather.day.map { $0.rainChance >= 30 } ?? true) }
}

public enum DayOutPlanner {
    public static let show = 3
    /// Look-ups for one tap, at most. Searches for a kind of place, as before; one look round each place shown;
    /// and journeys, the same ten as before with up to three kept for somewhere dry.
    public static let searches = 6
    public static let looksRound = show
    public static let journeys = 10
    static let furthestWetDay = 30

    /// The kinds to look for. Among them there is always somewhere indoors, for a wet day.
    public static func kinds(for plan: OutingPlan, book: OutingBook, calendar: Calendar) -> [OutingKind] {
        let all = OutingScorer.kinds(for: plan, book: book, limit: OutingKind.allCases.count, calendar: calendar)
        var chosen = Array(all.prefix(searches))
        if chosen.count == searches, chosen.allSatisfy(\.outdoors), let dry = all.first(where: { !$0.outdoors }) { chosen[searches - 1] = dry }
        return chosen
    }

    /// Up to three days that fit, the best first: different kinds of place before two alike, and always
    /// somewhere new when there is one.
    public static func days(from ideas: [OutingIdea], plan: OutingPlan, by mode: TravelMode, wishes: DayOutWishes = DayOutWishes(),
                            events: [FamilyEvent] = [], sites: [OutingPlace.ID: URL] = [:], calendar: Calendar) -> [DayOut] {
        let fitting = ideas.compactMap { idea -> DayOut? in
            guard let times = DayOutClock.times(for: idea.place.kind, minutes: idea.driveMinutes, by: mode, plan: plan, wishes: wishes, events: events,
                                                calendar: calendar) else { return nil }
            return DayOut(place: idea.place, going: plan.going, mode: mode, minutes: idea.driveMinutes, times: times, reasons: idea.reasons,
                          beenBefore: idea.beenBefore, site: sites[idea.place.id])
        }
        var chosen: [DayOut] = []
        for day in fitting where chosen.count < show && !chosen.contains(where: { $0.place.kind == day.place.kind }) { chosen.append(day) }
        for day in fitting where chosen.count < show && !chosen.contains(where: { $0.id == day.id }) { chosen.append(day) }
        if chosen.count > 1, chosen.allSatisfy(\.beenBefore), let new = fitting.first(where: { !$0.beenBefore }) { chosen[chosen.count - 1] = new }
        return chosen
    }

    /// Somewhere indoors to ask the journey to, from the places already found: the nearest to this one.
    public static func wetDay(for day: DayOut, among found: [OutingPlace]) -> OutingPlace? {
        guard day.wantsWetDay, let here = day.place.point else { return nil }
        return found.filter { !$0.kind.outdoors && $0.id != day.place.id && $0.point != nil }
            .map { (place: $0, metres: $0.point.map(here.metres(to:)) ?? .infinity) }
            .filter { $0.metres <= 40_000 }
            .min { $0.metres < $1.metres }?.place
    }

    /// Close enough to be worth saying.
    public static func isNearEnough(_ minutes: Int) -> Bool { minutes <= furthestWetDay }
}

extension TravelMode {
    /// How far out to look for places when going this way, in metres. Nobody walks an hour with a toddler.
    public func searchMetres(_ limit: TravelLimit) -> Double {
        switch self {
        case .driving: limit.searchMetres
        case .transit: min(limit.searchMetres, 40_000)
        case .cycling: min(limit.searchMetres, 10_000)
        case .walking: min(limit.searchMetres, 3_000)
        }
    }

    /// "20 minutes by car".
    public func words(_ minutes: Int) -> String {
        let how = switch self {
        case .driving: "by car"
        case .transit: "by public transport"
        case .cycling: "by bike"
        case .walking: "on foot"
        }
        return "\(minutes) \(minutes == 1 ? "minute" : "minutes") \(how)"
    }
}
