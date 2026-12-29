import Foundation
import InglenookCore
#if os(iOS)
import HealthKit
#endif

// Steps and stand hours from Apple Health, on iPhone and iPad, through the same store as the nutrition
// figures (`HealthNutritionStore`). Read only, on the device, with no network request. A figure nobody
// recorded and one Inglenook may not read both come back as nothing. Nothing read here is kept (rule 6).
enum HealthMovementStore {
    #if os(iOS)
    private static var store: HKHealthStore { HealthNutritionStore.store }

    /// Shows iOS's own sheet for this one kind of figure.
    static func requestAccess(to source: ConnectorID) async throws {
        guard HealthNutritionStore.isAvailable else { throw HealthNutritionStore.Problem.unavailable }
        let type: HKObjectType = source == .healthStanding ? HKCategoryType(.appleStandHour) : HKQuantityType(.stepCount)
        try await store.requestAuthorization(toShare: [], read: [type])
    }

    /// Each day's steps, by the start of the day. Health counts a step once when a phone and a watch both did.
    static func steps(from start: Date, to end: Date, calendar: Calendar) async -> [Date: Int] {
        guard HealthNutritionStore.isAvailable else { return [:] }
        let within = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let query = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(.stepCount), predicate: within),
            options: .cumulativeSum, anchorDate: start, intervalComponents: DateComponents(day: 1))
        guard let found = try? await query.result(for: store) else { return [:] }
        var days: [Date: Int] = [:]
        for day in found.statistics() {
            guard let sum = day.sumQuantity()?.doubleValue(for: .count()) else { continue }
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
    #else
    static func requestAccess(to source: ConnectorID) async throws { throw HealthNutritionStore.Problem.unavailable }
    static func steps(from start: Date, to end: Date, calendar: Calendar) async -> [Date: Int] { [:] }
    static func standHours(from start: Date, to end: Date, calendar: Calendar) async -> [Date: Int] { [:] }
    #endif
}
