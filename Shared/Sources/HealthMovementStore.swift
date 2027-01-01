import Foundation
import InglenookCore
#if os(iOS)
import HealthKit
#endif

// Steps, stand hours and, for a health plan, workouts, exercise minutes and weight from Apple Health, on iPhone and iPad, through the same store as the nutrition
// figures (`HealthNutritionStore`). Read only, on the device, with no network request. A figure nobody
// recorded and one Inglenook may not read both come back as nothing. Nothing read here is kept (rule 6).
enum HealthMovementStore {
    #if os(iOS)
    private static var store: HKHealthStore { HealthNutritionStore.store }

    /// Shows iOS's own sheet, once, for what these sources read and nothing else.
    static func requestAccess(to sources: [ConnectorID]) async throws {
        guard HealthNutritionStore.isAvailable else { throw HealthNutritionStore.Problem.unavailable }
        var types: Set<HKObjectType> = []
        for source in sources { types.formUnion(Self.types(for: source)) }
        try await HealthNutritionStore.ask(toShare: [], read: types)
    }

    private static func types(for source: ConnectorID) -> Set<HKObjectType> {
        switch source {
        case .health: HealthNutritionStore.readTypes
        case .healthStanding: [HKCategoryType(.appleStandHour)]
        case .healthActivity: [HKObjectType.workoutType(), HKQuantityType(.appleExerciseTime)]
        case .healthWeight: [HKQuantityType(.bodyMass)]
        default: [HKQuantityType(.stepCount)]
        }
    }

    /// Each day's steps, by the start of the day. Health counts a step once when a phone and a watch both did.
    static func steps(from start: Date, to end: Date, calendar: Calendar) async -> [Date: Int] {
        await dayTotals(HKQuantityType(.stepCount), in: .count(), from: start, to: end, calendar: calendar)
    }

    /// Each day's exercise minutes, by the start of the day, as an Apple Watch counts them.
    static func exerciseMinutes(from start: Date, to end: Date, calendar: Calendar) async -> [Date: Int] {
        await dayTotals(HKQuantityType(.appleExerciseTime), in: .minute(), from: start, to: end, calendar: calendar)
    }

    private static func dayTotals(_ type: HKQuantityType, in unit: HKUnit, from start: Date, to end: Date, calendar: Calendar) async -> [Date: Int] {
        guard HealthNutritionStore.isAvailable else { return [:] }
        let within = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let query = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: type, predicate: within),
            options: .cumulativeSum, anchorDate: start, intervalComponents: DateComponents(day: 1))
        guard let found = try? await query.result(for: store) else { return [:] }
        var days: [Date: Int] = [:]
        for day in found.statistics() {
            guard let sum = day.sumQuantity()?.doubleValue(for: unit) else { continue }
            days[calendar.startOfDay(for: day.startDate)] = Int(sum.rounded())
        }
        return days
    }

    /// How many hours of each day had some standing in them, as an Apple Watch counts them.
    static func standHours(from start: Date, to end: Date, calendar: Calendar) async -> [Date: Int] {
        guard HealthNutritionStore.isAvailable else { return [:] }
        let within = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let query = HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(.appleStandHour), predicate: within)],
                                            sortDescriptors: [])
        guard let found = try? await query.result(for: store) else { return [:] }
        // Two watches can each count the same hour.
        let stood = found.filter { $0.value == HKCategoryValueAppleStandHour.stood.rawValue }
            .compactMap { calendar.dateInterval(of: .hour, for: $0.startDate)?.start }
        return Dictionary(grouping: Set(stood)) { calendar.startOfDay(for: $0) }.mapValues(\.count)
    }

    /// iOS's own sheet to write workouts, for Save workouts to Apple Health. It reads nothing.
    static func askToSaveWorkouts() async throws {
        guard HealthNutritionStore.isAvailable else { throw HealthNutritionStore.Problem.unavailable }
        try await HealthNutritionStore.ask(toShare: [HKObjectType.workoutType()], read: [])
        guard store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized else { throw HealthNutritionStore.Problem.unavailable }
    }

    /// A finished home workout: its kind, its start and its end, and nothing else (rule 1).
    static func save(workoutFrom start: Date, to end: Date) async throws {
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .traditionalStrengthTraining
        configuration.locationType = .indoor
        let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: nil)
        try await builder.beginCollection(at: start)
        try await builder.endCollection(at: end)
        _ = try await builder.finishWorkout()
    }

    /// Workouts any app logged. The same one from two apps is told apart in `PlanWorkout.counted`.
    static func workouts(from start: Date, to end: Date) async -> [PlanWorkout] {
        guard HealthNutritionStore.isAvailable else { return [] }
        let within = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let query = HKSampleQueryDescriptor(predicates: [.workout(within)], sortDescriptors: [])
        guard let found = try? await query.result(for: store) else { return [] }
        return found.map { workout in
            PlanWorkout(start: workout.startDate, end: workout.endDate, minutes: Int((workout.duration / 60).rounded()), kind: kind(of: workout.workoutActivityType))
        }
    }

    private static func kind(of type: HKWorkoutActivityType) -> ActivityKind {
        switch type {
        case .walking, .hiking: .walking
        case .running: .running
        case .cycling: .cycling
        case .swimming: .swimming
        case .traditionalStrengthTraining, .functionalStrengthTraining: .strength
        case .coreTraining: .core
        case .highIntensityIntervalTraining: .intervals
        case .yoga: .yoga
        case .pilates: .pilates
        case .climbing: .climbing
        case .rowing: .rowing
        case .cardioDance, .socialDance: .dance
        case .soccer, .tennis, .badminton, .basketball, .cricket, .golf, .hockey, .rugby, .squash, .tableTennis, .volleyball: .sport
        default: .other
        }
    }

    /// Each weigh-in, in kilograms.
    static func weights(from start: Date, to end: Date) async -> [PlanWeight] {
        guard HealthNutritionStore.isAvailable else { return [] }
        let within = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let query = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(.bodyMass), predicate: within)], sortDescriptors: [])
        guard let found = try? await query.result(for: store) else { return [] }
        return found.map { PlanWeight(date: $0.startDate, kilograms: $0.quantity.doubleValue(for: .gramUnit(with: .kilo))) }
    }
    #else
    static func requestAccess(to sources: [ConnectorID]) async throws { throw HealthNutritionStore.Problem.unavailable }
    static func steps(from start: Date, to end: Date, calendar: Calendar) async -> [Date: Int] { [:] }
    static func standHours(from start: Date, to end: Date, calendar: Calendar) async -> [Date: Int] { [:] }
    static func exerciseMinutes(from start: Date, to end: Date, calendar: Calendar) async -> [Date: Int] { [:] }
    static func workouts(from start: Date, to end: Date) async -> [PlanWorkout] { [] }
    static func weights(from start: Date, to end: Date) async -> [PlanWeight] { [] }
    #endif
}
