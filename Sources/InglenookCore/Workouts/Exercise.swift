import Foundation

// Home workouts (agreed 1 Jan 2027): workouts for one adult from what they have at home, recorded as they go, that ask
// for a little more as they get stronger. What can be done is the list here, whoever drafts the plan. The plan and what
// is kept are in `WorkoutBook`, what comes next is in `WorkoutProgress`, and what an AI may be told is in `WorkoutAsk`.

/// What someone has at home.
public enum WorkoutKit: String, Codable, Sendable, CaseIterable, Hashable, Identifiable {
    case dumbbells, kettlebell, barbell, bands, bench, chair, pullUpBar

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .dumbbells: "Dumbbells"
        case .kettlebell: "Kettlebell"
        case .barbell: "Barbell"
        case .bands: "Resistance bands"
        case .bench: "Bench"
        case .chair: "Sturdy chair"
        case .pullUpBar: "Pull-up bar"
        }
    }

    /// Kit that comes in weights, which the person lists in kilograms.
    public var hasWeights: Bool { [.dumbbells, .kettlebell, .barbell].contains(self) }
}

/// A kind of movement to leave out. Why is never asked, kept or sent.
public enum WorkoutAvoid: String, Codable, Sendable, CaseIterable, Hashable, Identifiable {
    case jumping, overhead, deepKnees, kneeling, onHands, lyingDown, hanging, bendingOver

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .jumping: "Jumping"
        case .overhead: "Lifting overhead"
        case .deepKnees: "Deep knee bends"
        case .kneeling: "Kneeling"
        case .onHands: "Weight on my hands"
        case .lyingDown: "Lying on the floor"
        case .hanging: "Hanging from a bar"
        case .bendingOver: "Bending over with a weight"
        }
    }
}

/// One exercise Inglenook knows. A plan is only ever made of these, so nothing an AI makes up is ever shown as one.
public struct WorkoutExercise: Sendable, Hashable, Identifiable {
    /// What it works. A week has some of each.
    public enum Pattern: String, Sendable, CaseIterable { case legs, push, pull, hips, core }
    public enum Measure: Sendable, Hashable { case repetitions, seconds }

    public let id: String
    public let name: String
    public let pattern: Pattern
    /// All of it is needed.
    public let needs: Set<WorkoutKit>
    /// The kit whose weights it is done with, or nil for none.
    public let load: WorkoutKit?
    public let measure: Measure
    /// Where a plan starts: repetitions, or seconds held.
    public let range: ClosedRange<Int>
    /// How to do it, in a sentence or two.
    public let how: String
    public let involves: Set<WorkoutAvoid>
    /// The next one up, for when there is no heavier weight.
    public let harder: String?

    /// The most that is ever asked for in one set.
    public var most: Int { measure == .seconds ? 90 : 25 }
    /// The least.
    public var least: Int { measure == .seconds ? 10 : 4 }
    public var unit: String { measure == .seconds ? "seconds" : "repetitions" }

    public static let all: [WorkoutExercise] = [
        // Legs
        make("chair-squat", "Sit to stand", .legs, [.chair], nil, 8...12, "Stand up from the chair and sit back down slowly, feet flat on the floor.", [], harder: "squat"),
        make("squat", "Squat", .legs, [], nil, 8...15, "Feet a little wider than your hips. Sit back and down as far as is comfortable, then stand up.", [.deepKnees], harder: "split-squat"),
        make("split-squat", "Split squat", .legs, [], nil, 6...12, "One foot well in front of the other. Lower your back knee towards the floor, then push up. Each leg.", [.deepKnees], harder: nil),
        make("goblet-squat", "Goblet squat", .legs, [.dumbbells], .dumbbells, 8...12, "Hold one dumbbell close to your chest. Squat down, then stand up.", [.deepKnees], harder: nil),
        make("kettlebell-squat", "Kettlebell squat", .legs, [.kettlebell], .kettlebell, 8...12, "Hold the kettlebell close to your chest. Squat down, then stand up.", [.deepKnees], harder: nil),
        make("step-back-lunge", "Lunge back", .legs, [.dumbbells], .dumbbells, 6...10, "A dumbbell in each hand. Step back and lower, then push off to stand. Each leg.", [.deepKnees], harder: nil),
        make("band-squat", "Band squat", .legs, [.bands], nil, 10...15, "Stand on the band with the ends at your shoulders. Squat down, then stand up.", [.deepKnees], harder: nil),
        make("calf-raise", "Calf raise", .legs, [], nil, 12...20, "Hold a wall. Rise onto your toes, pause, and lower slowly.", [], harder: nil),
        // Push
        make("wall-press-up", "Wall press-up", .push, [], nil, 8...15, "Hands on a wall at chest height. Bend your arms to bring your chest to the wall, then push away.", [], harder: "knee-press-up"),
        make("knee-press-up", "Kneeling press-up", .push, [], nil, 6...12, "On your knees and hands, body straight. Lower your chest to the floor, then push up.", [.kneeling, .onHands], harder: "press-up"),
        make("press-up", "Press-up", .push, [], nil, 5...12, "Body straight from head to heels. Lower your chest to the floor, then push up.", [.onHands], harder: nil),
        make("floor-press", "Floor press", .push, [.dumbbells], .dumbbells, 8...12, "Lie on your back, a dumbbell in each hand. Press them up, then lower until your elbows touch the floor.", [.lyingDown], harder: nil),
        make("bench-press-dumbbells", "Dumbbell bench press", .push, [.dumbbells, .bench], .dumbbells, 8...12, "Lie on the bench, a dumbbell in each hand. Press them up over your chest, then lower slowly.", [], harder: nil),
        make("shoulder-press", "Shoulder press", .push, [.dumbbells], .dumbbells, 8...12, "A dumbbell at each shoulder. Press them up overhead, then lower slowly.", [.overhead], harder: nil),
        make("band-press", "Band chest press", .push, [.bands], nil, 10...15, "The band round your back, an end in each hand. Press forwards, then come back slowly.", [], harder: nil),
        // Pull
        make("dumbbell-row", "One-arm row", .pull, [.dumbbells], .dumbbells, 8...12, "Lean on something solid with one hand. Pull the dumbbell up to your side, then lower it. Each arm.", [.bendingOver], harder: nil),
        make("kettlebell-row", "Kettlebell row", .pull, [.kettlebell], .kettlebell, 8...12, "Lean on something solid with one hand. Pull the kettlebell up to your side, then lower it. Each arm.", [.bendingOver], harder: nil),
        make("barbell-row", "Barbell row", .pull, [.barbell], .barbell, 6...10, "Bend at the hips with a flat back. Pull the bar to your stomach, then lower it.", [.bendingOver], harder: nil),
        make("band-row", "Band row", .pull, [.bands], nil, 10...15, "Sit with the band round your feet. Pull your elbows back, then return slowly.", [], harder: nil),
        make("band-pull-apart", "Band pull-apart", .pull, [.bands], nil, 10...15, "Hold the band in front of you, arms straight. Pull it apart to your chest, then return slowly.", [], harder: nil),
        make("dead-hang", "Hang from the bar", .pull, [.pullUpBar], nil, 15...30, "Hold the bar and hang with your shoulders down.", [.hanging], harder: "slow-chin-up", measure: .seconds),
        make("slow-chin-up", "Slow lower from the bar", .pull, [.pullUpBar, .chair], nil, 4...6, "Step up so your chin is over the bar, then lower yourself as slowly as you can.", [.hanging], harder: "pull-up"),
        make("pull-up", "Pull-up", .pull, [.pullUpBar], nil, 4...8, "From a hang, pull up until your chin is over the bar, then lower slowly.", [.hanging], harder: nil),
        make("floor-pull", "Back squeeze", .pull, [], nil, 10...15, "Lie on your front, arms out to the sides. Lift your arms and squeeze your shoulder blades, then lower.", [.lyingDown], harder: nil),
        make("wall-slide", "Wall slide", .pull, [], nil, 8...15, "Back and arms against a wall. Slide your arms up and down without losing touch with it.", [.overhead], harder: nil),
        // Hips
        make("bridge", "Hip bridge", .hips, [], nil, 10...15, "Lie on your back, knees bent. Push through your heels to lift your hips, pause, and lower.", [.lyingDown], harder: "single-leg-bridge"),
        make("single-leg-bridge", "One-leg hip bridge", .hips, [], nil, 6...12, "As the hip bridge, with one foot off the floor. Each leg.", [.lyingDown], harder: nil),
        make("romanian-deadlift", "Dumbbell deadlift", .hips, [.dumbbells], .dumbbells, 8...12, "A dumbbell in each hand. Push your hips back with a flat back until you feel your legs stretch, then stand.", [.bendingOver], harder: nil),
        make("kettlebell-deadlift", "Kettlebell deadlift", .hips, [.kettlebell], .kettlebell, 8...12, "The kettlebell between your feet. Push your hips back, hold it with a flat back, and stand up.", [.bendingOver], harder: nil),
        make("barbell-deadlift", "Barbell deadlift", .hips, [.barbell], .barbell, 5...8, "The bar over the middle of your feet. Hold it with a flat back, and stand up by pushing the floor away.", [.bendingOver], harder: nil),
        make("good-morning", "Hip hinge", .hips, [], nil, 10...15, "Hands on your hips. Push them back with a flat back, then stand tall.", [], harder: "standing-balance"),
        make("standing-balance", "One-leg hip hinge", .hips, [], nil, 6...10, "Near a wall, stand on one leg. Lean forwards from the hip as the other leg goes back, then stand. Each leg.", [], harder: nil),
        // Core
        make("knee-plank", "Kneeling plank", .core, [], nil, 15...30, "On your forearms and knees, body straight. Hold still and keep breathing.", [.kneeling, .onHands], harder: "plank", measure: .seconds),
        make("plank", "Plank", .core, [], nil, 20...45, "On your forearms and toes, body straight. Hold still and keep breathing.", [.onHands], harder: "side-plank", measure: .seconds),
        make("side-plank", "Side plank", .core, [], nil, 15...30, "On one forearm, body straight. Hold still. Each side.", [.onHands], harder: nil, measure: .seconds),
        make("dead-bug", "Dead bug", .core, [], nil, 6...12, "On your back, arms and knees up. Lower one arm and the opposite leg, keep your back flat, and swap.", [.lyingDown], harder: nil),
        make("standing-march", "Slow march", .core, [], nil, 10...20, "Stand tall. Lift one knee to hip height, pause, lower it, and swap.", [], harder: nil),
        make("carry", "Carry", .core, [.dumbbells], .dumbbells, 20...40, "A dumbbell in each hand. Walk slowly and stand tall.", [], harder: nil, measure: .seconds)
    ]

    private static let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
    public static func named(_ id: String) -> WorkoutExercise? { byID[id] }

    /// Those that can be done with this kit, without what is left out.
    public static func possible(with kit: Set<WorkoutKit>, leavingOut avoid: Set<WorkoutAvoid>) -> [WorkoutExercise] {
        all.filter { $0.needs.isSubset(of: kit) && $0.involves.isDisjoint(with: avoid) }
    }

    private static func make(_ id: String, _ name: String, _ pattern: Pattern, _ needs: Set<WorkoutKit>, _ load: WorkoutKit?, _ range: ClosedRange<Int>, _ how: String,
                             _ involves: Set<WorkoutAvoid>, harder: String?, measure: Measure = .repetitions) -> WorkoutExercise {
        WorkoutExercise(id: id, name: name, pattern: pattern, needs: needs, load: load, measure: measure, range: range, how: how, involves: involves, harder: harder)
    }
}
