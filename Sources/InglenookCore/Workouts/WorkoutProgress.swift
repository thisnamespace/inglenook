import Foundation

/// What an exercise asks for next time, in plain code. One step at a time, and a step back is as ordinary as a step up.
public enum WorkoutProgress {
    /// Away this long, the first week back is easier.
    public static let awayDays = 14

    /// - Parameters:
    ///   - before: the last session with it in before this one.
    ///   - weights: what they have at home for it, lightest first.
    ///   - harder: the next one up, when it can be done with their kit.
    ///   - others: what is in that workout already.
    static func next(_ asked: PlannedExercise, lift: WorkoutDone.Lift, feeling: WorkoutFeeling, before: WorkoutDone?, weights: [Double],
                     harder: WorkoutExercise?, others: Set<String>) -> (planned: PlannedExercise, words: String?) {
        guard let known = asked.known else { return (asked, nil) }
        var next = asked
        // The weight they used is the one it goes on from.
        next.weight = known.load == nil ? nil : lift.weight ?? asked.weight
        let earlier = before?.lifts.first { $0.exercise == asked.exercise }, isSame = earlier?.weight == lift.weight
        func reachedTop(_ one: WorkoutDone.Lift) -> Bool { one.sets.count >= asked.sets && one.sets.allSatisfy { $0 >= asked.high } }
        func fellShort(_ one: WorkoutDone.Lift) -> Bool { one.sets.count < asked.sets || one.sets.contains { $0 < asked.low } }

        if fellShort(lift) || feeling == .hard {
            guard let before, let earlier, isSame, fellShort(earlier) && fellShort(lift) || before.feeling == .hard && feeling == .hard else { return (next, nil) }
            if let weight = lift.weight, let lighter = weights.last(where: { $0 < weight }) {
                next.weight = lighter
                return (next, "\(known.name): a little lighter next time, at \(WorkoutBook.kilograms(lighter)).")
            }
            next.low = max(known.least, asked.low - 2)
            next.high = max(next.low, asked.high - 2)
            return next == asked ? (next, nil) : (next, "\(known.name): a little less next time, \(next.words).")
        }
        guard reachedTop(lift), let earlier, isSame, reachedTop(earlier) else { return (next, nil) }
        if let weight = lift.weight, let heavier = weights.first(where: { $0 > weight }) {
            next.weight = heavier
            next.low = max(known.least, min(known.range.lowerBound, asked.low))
            next.high = max(next.low, known.range.upperBound)
            return (next, "\(known.name): you're ready for \(WorkoutBook.kilograms(heavier)).")
        }
        if let harder, !others.contains(harder.id) {
            return (PlannedExercise(exercise: harder.id, sets: asked.sets, low: harder.range.lowerBound, high: harder.range.upperBound), "\(known.name): you're ready for the next one up, \(harder.name.lowercased()).")
        }
        let step = known.measure == .seconds ? 5 : 2
        next.high = min(known.most, asked.high + step)
        next.low = min(next.high, asked.low + step)
        return next.high == asked.high ? (next, nil) : (next, "\(known.name): a little more next time, \(next.words).")
    }

    /// A workout as it is done today: a set less of each for a week after two weeks or more away.
    /// - Parameter starts: when each one before it was, oldest first.
    public static func today(_ workout: PlannedWorkout, after starts: [Date], now: Date) -> (workout: PlannedWorkout, isEasier: Bool) {
        let day: TimeInterval = 24 * 60 * 60, all = starts.suffix(30) + [now]
        // The first one back was today's, or one in the last week.
        let isBack = zip(all, all.dropFirst()).contains { before, back in back.timeIntervalSince(before) >= Double(awayDays) * day && now.timeIntervalSince(back) < 7 * day }
        guard isBack else { return (workout, false) }
        var easier = workout
        for index in easier.exercises.indices { easier.exercises[index].sets = max(1, easier.exercises[index].sets - 1) }
        return (easier, true)
    }

    /// How long one takes with its rests, in minutes.
    static func minutes(_ exercises: [PlannedExercise]) -> Double {
        // Getting ready, then each set and the rest after it.
        exercises.reduce(0) { $0 + 1 + Double($1.sets) * (1.75 + ($1.known?.measure == .seconds ? Double($1.high) / 120 : 0)) }
    }
}

/// Inglenook's own plan, with no AI: some of each kind of movement, from what there is.
public enum WorkoutMaker {
    static let order: [WorkoutExercise.Pattern] = [.legs, .push, .pull, .hips, .core]

    public static func plan(for book: WorkoutBook, now: Date) throws -> WorkoutPlan {
        let possible = book.possible
        guard !possible.isEmpty else { throw WorkoutProblem.nothingPossible }
        // Two that take turns, or one when one day is all there is.
        let count = book.days == 1 ? 1 : 2
        var used = Set<String>(), workouts: [PlannedWorkout] = []
        for number in 0..<count {
            var chosen: [PlannedExercise] = []
            for round in 0..<2 {
                for pattern in order {
                    let taken = Set(chosen.map(\.exercise))
                    let choices = ranked(possible.filter { $0.pattern == pattern && !taken.contains($0.id) }, goal: book.goal)
                    guard let pick = choices.first(where: { !used.contains($0.id) }) ?? (round == 0 ? choices.first : nil) else { continue }
                    let planned = PlannedExercise(exercise: pick.id, sets: book.goal.sets, low: pick.range.lowerBound, high: pick.range.upperBound, weight: book.last(pick.id)?.weight)
                    guard chosen.isEmpty || WorkoutProgress.minutes(chosen + [planned]) <= Double(book.minutes) else { continue }
                    chosen.append(planned)
                }
            }
            used.formUnion(chosen.map(\.exercise))
            workouts.append(PlannedWorkout(name: name(number), exercises: chosen))
        }
        return WorkoutPlan(workouts: workouts, made: now)
    }

    static func name(_ number: Int) -> String { "Workout \(["A", "B", "C", "D"][min(number, 3)])" }

    /// Gently, what has an easier start goes first. Otherwise what has a weight to add to does.
    private static func ranked(_ exercises: [WorkoutExercise], goal: WorkoutGoal) -> [WorkoutExercise] {
        func rank(_ one: WorkoutExercise) -> Int {
            goal == .startGently ? (one.harder != nil ? 0 : one.load == nil ? 1 : 2) : (one.load != nil ? 0 : one.harder == nil ? 1 : 2)
        }
        return exercises.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }
}
