import Foundation

/// Who is going, when, and what the family allows: everything an idea is judged against.
public struct OutingPlan: Sendable {
    /// Only the people going. Someone who isn't never blocks an idea.
    public var going: [FamilyProfile]
    public var start: Date
    public var end: Date
    public var travel: TravelLimit
    public var budget: Budget
    public var weather: WeatherDay?

    public init(going: [FamilyProfile], start: Date, end: Date, travel: TravelLimit = .hour, budget: Budget = .any, weather: WeatherDay? = nil) {
        self.going = going
        self.start = start
        self.end = end
        self.travel = travel
        self.budget = budget
        self.weather = weather
    }

    public var minutes: Int { max(0, Int(end.timeIntervalSince(start) / 60)) }
}

extension TravelLimit {
    /// The longest drive one way, in minutes. Nil for any distance.
    public var maxMinutes: Int? {
        switch self {
        case .halfHour: 30
        case .hour: 60
        case .twoHours: 120
        case .any: nil
        }
    }

    /// How far around the area Apple Maps looks, in metres: a little under what the drive could cover.
    public var searchMetres: Double {
        switch self {
        case .halfHour: 25_000
        case .hour: 60_000
        case .twoHours: 120_000
        case .any: 200_000
        }
    }
}

/// One idea, ready for its card.
public struct OutingIdea: Sendable, Hashable, Identifiable {
    public let place: OutingPlace
    /// One way.
    public let driveMinutes: Int
    public let score: Double
    /// Why it suits this group, best first: "Sam and Alex both loved Corfe Castle in May".
    public let reasons: [String]
    /// What to check before going. Inglenook doesn't know opening times, prices or access.
    public let checks: [String]
    /// The family has been, going by what it has rated.
    public let beenBefore: Bool
    public var id: String { place.id }

    /// How long is left there once the drive both ways is taken out.
    public func minutesThere(_ plan: OutingPlan) -> Int { max(0, plan.minutes - 2 * driveMinutes) }
}

/// Scores places for exactly the people who are going. Plain code: the learning is in the family's own
/// ratings, on this device, so it works with no brain at all (rule 12).
public enum OutingScorer {
    static let recentDays = 60
    public static let show = 5

    /// True when a like or a dislike means this kind of place: "steam trains" and `railway`.
    static func mentions(_ tag: String, _ kind: OutingKind) -> Bool {
        let words = Set(EventNeeds.words(tag))
        // "Soft play" is two ordinary words, so it takes both.
        return kind == .softPlay ? words.isSuperset(of: kind.words) : !words.isDisjoint(with: kind.words)
    }

    // MARK: Which kinds to look for

    /// The kinds worth asking Apple Maps about for this group, the likeliest first.
    public static func kinds(for plan: OutingPlan, book: OutingBook, limit: Int = 6, calendar: Calendar) -> [OutingKind] {
        OutingKind.allCases
            .filter { $0.visitMinutes <= plan.minutes && !(plan.budget == .free && !$0.usuallyFree) }
            .map { kind in (kind: kind, score: base(kind, plan, book, calendar).score) }
            .sorted { ($0.score, $1.kind.rawValue) > ($1.score, $0.kind.rawValue) }
            .prefix(limit).map(\.kind)
    }

    // MARK: Scoring

    /// Each place that is close enough and leaves time for a visit, the best first, at most `show`.
    /// One the family hasn't been to is always among them when there is one.
    public static func ideas(_ places: [(place: OutingPlace, driveMinutes: Int)], plan: OutingPlan, book: OutingBook,
                             calendar: Calendar) -> [OutingIdea] {
        var seen = Set<String>()
        let scored = places.compactMap { found -> OutingIdea? in
            guard seen.insert(found.place.id).inserted else { return nil }
            return idea(found.place, driveMinutes: found.driveMinutes, plan: plan, book: book, calendar: calendar)
        }.sorted { ($0.score, $1.place.name) > ($1.score, $0.place.name) }
        var best = Array(scored.prefix(show))
        if !best.isEmpty, best.allSatisfy(\.beenBefore), let new = scored.first(where: { !$0.beenBefore }) {
            best[best.count - 1] = new
        }
        return best
    }

    static func idea(_ place: OutingPlace, driveMinutes: Int, plan: OutingPlan, book: OutingBook, calendar: Calendar) -> OutingIdea? {
        if let most = plan.travel.maxMinutes, driveMinutes > most { return nil }
        guard plan.minutes - 2 * driveMinutes >= place.kind.visitMinutes else { return nil }
        if plan.budget == .free, !place.kind.usuallyFree { return nil }
        let today = calendar.startOfDay(for: plan.start)
        var (score, reasons) = base(place.kind, plan, book, calendar)

        // This very place: what each person going thought of it, the latest time.
        let visits = book.outings.filter { $0.place.id == place.id && !Set($0.who).isDisjoint(with: plan.going.map(\.id)) }
        if let last = visits.last {
            let loved = plan.going.filter { person in visits.last { $0.rating(for: person.id) != nil }?.rating(for: person.id) == .loved }
            let disliked = plan.going.filter { person in visits.last { $0.rating(for: person.id) != nil }?.rating(for: person.id) == .notForMe }
            score += Double(loved.count) * 3 - Double(disliked.count) * 6
            if last.goAgain == true { score += 2 }
            if last.goAgain == false { score -= 8 }
            let when = last.date(calendar: calendar)
            if !loved.isEmpty, let when {
                reasons.insert("\(names(loved)) \(loved.count == 2 ? "both " : "")loved it in \(month(when, now: today, calendar))", at: 0)
            }
            if let when, DueRules.daysBetween(when, today, calendar) < recentDays { score -= 8 }
        }

        // Passed over before. "Too far" counts against places as far, not only this one.
        if let pass = book.passes.last(where: { $0.place.id == place.id }), let day = MealDay.date(pass.day, calendar: calendar) {
            let ago = DueRules.daysBetween(day, today, calendar)
            switch pass.reason {
            case .notForUs: return nil
            case .notNow: if ago < 30 { score -= 4 }
            case .tooFar, .tooDear: if ago < 180 { score -= 6 }
            }
        }
        let nearestTooFar = book.passes.filter { $0.reason == .tooFar }.compactMap(\.driveMinutes).min()
        if let nearestTooFar, driveMinutes >= nearestTooFar { score -= 2 }
        // A shorter drive, all else being level.
        score -= Double(driveMinutes) / 60

        return OutingIdea(place: place, driveMinutes: driveMinutes, score: score, reasons: Array(reasons.prefix(3)),
                          checks: checks(place, plan), beenBefore: !visits.isEmpty)
    }

    private static let wetReason = "Mostly indoors, and rain is likely", dryReason = "A dry day for it,"

    /// A reason that was the forecast, which isn't kept with a day out put by for later.
    static func isAboutWeather(_ reason: String) -> Bool { reason == wetReason || reason.hasPrefix(dryReason) }

    /// What a kind of place is worth to this group, whichever one it is, and why.
    static func base(_ kind: OutingKind, _ plan: OutingPlan, _ book: OutingBook, _ calendar: Calendar) -> (score: Double, reasons: [String]) {
        var score = 0.0
        var reasons: [String] = []
        let ids = Set(plan.going.map(\.id))
        let together = book.outings.filter { $0.place.kind == kind }

        var likes: [(person: FamilyProfile, tag: String)] = []
        for person in plan.going {
            var theirs = 0.0
            if let like = person.likes.first(where: { mentions($0.text, kind) }) {
                theirs += 3
                likes.append((person, like.text))
            }
            if person.dislikes.contains(where: { mentions($0.text, kind) || dislikes($0.text, kind) }) { theirs -= 5 }
            // What they thought of the same kind before. The very same group's days count twice.
            for outing in together.suffix(10) {
                guard let rating = outing.rating(for: person.id) else { continue }
                let weight = Set(outing.who) == ids ? 2.0 : 1.0
                theirs += (rating == .loved ? 1 : rating == .notForMe ? -1.5 : 0) * weight
            }
            if person.stage == .child, let age = person.age(on: plan.start, calendar: calendar) {
                if let oldest = kind.oldest, age > oldest { theirs -= 3 }
                if let youngest = kind.youngest, age < youngest { theirs -= 4 }
            }
            // Whoever has had the fewest days out they loved lately gets the nod, so one loud favourite
            // doesn't win every week.
            if theirs > 0, person.id == turn(plan.going, book) { theirs += 1.5 }
            score += theirs
        }
        // In their own words, from their profile: "Sam likes dinosaurs and Percy likes animals".
        if !likes.isEmpty { reasons.append(Recipients.list(likes.map { "\($0.person.name) likes \($0.tag)" })) }
        let lovers = plan.going.filter { person in together.contains { $0.rating(for: person.id) == .loved } && !likes.contains { $0.person.id == person.id } }
        if !lovers.isEmpty { reasons.append("\(names(lovers)) loved one before") }

        if let weather = plan.weather {
            if weather.rainChance >= 50 {
                score += kind.outdoors ? -4 : 2
                if !kind.outdoors { reasons.append(wetReason) }
            } else if kind.outdoors, weather.high >= 12 {
                score += 1.5
                reasons.append("\(dryReason) \(weather.high)°")
            }
        }
        if kind.usuallyFree, plan.budget != .any { score += 1; reasons.append("Usually free") }
        return (score, reasons)
    }

    /// A dislike about what a place is like, not which kind it is: "loud places", "long walks", "crowds".
    static func dislikes(_ tag: String, _ kind: OutingKind) -> Bool {
        let words = Set(EventNeeds.words(tag))
        if kind.isLoud, !words.isDisjoint(with: ["loud", "noise", "noisy", "crowds", "crowded", "busy"]) { return true }
        return kind.isAWalk && !words.isDisjoint(with: ["walks", "walking", "walk"])
    }

    /// Whose turn it is: the person going who loved the fewest of the last six days out. Nil with
    /// nothing rated, or where it is level.
    static func turn(_ going: [FamilyProfile], _ book: OutingBook) -> UUID? {
        let recent = book.outings.filter(\.isRated).suffix(6)
        guard !recent.isEmpty, going.count > 1 else { return nil }
        let counts = going.map { person in (id: person.id, loved: recent.filter { $0.rating(for: person.id) == .loved }.count) }
            .sorted { $0.loved < $1.loved }
        return counts[0].loved < counts[1].loved ? counts[0].id : nil
    }

    /// What Inglenook can't know, said plainly on each card.
    static func checks(_ place: OutingPlace, _ plan: OutingPlan) -> [String] {
        var checks = ["Check it's open: Inglenook doesn't know its times or prices."]
        let access = unique(plan.going.flatMap(\.access).map(\.text))
        if !access.isEmpty { checks.append("Check for \(Recipients.list(access)).") }
        let allergies = unique(plan.going.flatMap(\.allergies).map(\.text))
        if !allergies.isEmpty { checks.append("Allergies going: \(Recipients.list(allergies)). Ask before anyone eats there.") }
        let memberships = unique(plan.going.flatMap(\.memberships).map(\.text))
        if !memberships.isEmpty, !place.kind.usuallyFree {
            checks.append("See whether \(Recipients.list(memberships)) covers it.")
        }
        return checks
    }

    private static func unique(_ words: [String]) -> [String] {
        var seen = Set<String>()
        return words.filter { seen.insert(ProfileText.folded($0)).inserted }
    }

    private static func names(_ people: [FamilyProfile]) -> String { Recipients.list(people.map(\.name)) }

    /// "May", or "May 2026" from another year.
    private static func month(_ date: Date, now: Date, _ calendar: Calendar) -> String {
        Bills.text(date, calendar.isDate(date, equalTo: now, toGranularity: .year) ? "MMMM" : "MMMM yyyy", calendar)
    }

    // MARK: Who is going

    /// The profiles with nothing in their calendar that takes the middle of the day, to start "Who is
    /// going" from. The family changes it with a tap.
    public static func free(_ people: [FamilyProfile], events: [FamilyEvent], from: Date, to: Date) -> [UUID] {
        let length = to.timeIntervalSince(from)
        return people.filter { person in
            let taken = events.filter { event in
                !event.isAllDay && event.takesTime && event.start < to && event.end > from
                    && (event.people.isEmpty ? false : event.people.contains { $0.caseInsensitiveCompare(person.name) == .orderedSame })
            }.reduce(0.0) { $0 + min($1.end, to).timeIntervalSince(max($1.start, from)) }
            return length > 0 && taken < length / 3
        }.map(\.id)
    }
}
