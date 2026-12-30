import Foundation

// "You logged a walk. Count it?" (health plan, H5). A workout in Apple Health may offer a tick for the adult
// whose device this is, on this device only, and only while they have switched on both. Nothing is counted
// until they tap, and what is counted is the day: the same tick as one made by hand, with nothing to say
// where it came from. A child's part is never read from Health, and never offered.

/// One offer. Held in memory while it is on screen: deliberately not `Codable`.
public struct AimOffer: Sendable, Hashable, Identifiable {
    public let aim: FamilyAim.ID
    public let title: String
    /// The day it was on, which is all a yes keeps.
    public let day: String
    let activity: ActivityKind

    public var id: String { AimBook.offerKey(aim, day) }

    /// "You logged a walk today. Count it?"
    public func question(now: Date, calendar: Calendar) -> String {
        let today = MealDay.stamp(now, calendar: calendar)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: now).map { MealDay.stamp($0, calendar: calendar) }
        let when = day == today ? "today" : day == yesterday ? "yesterday" : "on \(AimWords.day(day, calendar: calendar))"
        return "You logged \(Self.noun(activity)) \(when). Count it?"
    }

    static func noun(_ activity: ActivityKind) -> String {
        switch activity {
        case .walking: "a walk"
        case .running: "a run"
        case .cycling: "a bike ride"
        case .swimming: "a swim"
        case .climbing: "a climb"
        case .dance: "some dancing"
        case .yoga: "some yoga"
        case .strength, .core, .intervals, .pilates, .rowing, .sport, .other: "some exercise"
        }
    }

    /// What an aim's own words are about, among the few a workout can be matched to: both of them for "Walk or
    /// cycle to school". Empty for any other aim, which is only ever ticked by hand.
    static func activities(in title: String) -> Set<ActivityKind> {
        let words = Set(DistressCheck.normalise(title).split(separator: " ").map(String.init))
        return Set(meanings.filter { !words.isDisjoint(with: $0.words) }.map(\.kind))
    }

    private static let meanings: [(kind: ActivityKind, words: Set<String>)] = [
        (.cycling, ["bike", "bikes", "biking", "bicycle", "cycle", "cycles", "cycling"]),
        (.walking, ["walk", "walks", "walking", "hike", "hikes", "hiking", "ramble", "rambles", "stroll", "strolls"]),
        (.running, ["run", "runs", "running", "jog", "jogs", "jogging", "parkrun"]),
        (.swimming, ["swim", "swims", "swimming"]),
        (.climbing, ["climb", "climbs", "climbing", "bouldering"]),
        (.dance, ["dance", "dances", "dancing"]),
        (.yoga, ["yoga"])
    ]
}

extension AimBook {
    /// Whether there is any aim a workout of this person's could be offered for, so Health isn't read for nothing.
    public func mayOffer(to owner: FamilyProfile.ID?, now: Date, calendar: Calendar) -> Bool { !offerable(owner, now: now, calendar: calendar).isEmpty }

    private func offerable(_ owner: FamilyProfile.ID?, now: Date, calendar: Calendar) -> [FamilyAim] {
        guard offersWorkouts, let owner else { return [] }
        return running(today: MealDay.stamp(now, calendar: calendar))
            .filter { $0.people.contains(owner) && !AimOffer.activities(in: $0.title).isEmpty }
    }

    /// The latest workout that could count for an aim this person is taking part in: on a day not counted yet
    /// and not answered No, so a walk already ticked by hand is never offered.
    /// - Parameter workouts: this person's own, read from Health just now.
    public func offer(to owner: FamilyProfile.ID?, workouts: [PlanWorkout], now: Date, calendar: Calendar) -> AimOffer? {
        let today = MealDay.stamp(now, calendar: calendar), from = Self.offersFrom(now: now, calendar: calendar)
        let aims = offerable(owner, now: now, calendar: calendar)
        for workout in workouts.filter({ $0.start >= from && $0.start <= now }).sorted(by: { $0.start > $1.start }) {
            let day = MealDay.stamp(workout.start, calendar: calendar)
            for aim in aims where aim.mayCount(day, today: today) && !hasPassed(aim.id, on: day) {
                let wanted = AimOffer.activities(in: aim.title)
                // Two apps' logs of one workout can name two kinds: in one order, so the words don't change.
                guard let activity = ActivityKind.allCases.first(where: { wanted.contains($0) && workout.kinds.contains($0) }) else { continue }
                return AimOffer(aim: aim.id, title: aim.title, day: day, activity: activity)
            }
        }
        return nil
    }
}
