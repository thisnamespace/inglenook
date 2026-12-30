import Foundation
import InglenookCore
#if os(iOS)
import HealthKit
#endif

// Meals and groceries, step 11b: Apple Health's nutrition figures, on iPhone and iPad. HealthKit is
// on the device and makes no network request. iOS asks the user for each kind of data, and never
// tells an app whether reading was allowed, so a figure nobody logged and a figure Inglenook may
// not read both come back as nothing. Nothing read here is kept (rule 6).
enum HealthNutritionStore {
    enum Problem: Error {
        case unavailable

        var message: String { "Apple Health isn't available on this device." }
    }

    #if os(iOS)
    /// One for the app, shared with `HealthMovementStore`.
    static let store = HKHealthStore()

    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    private static func type(for field: HealthField) -> HKQuantityType {
        switch field {
        case .energy: HKQuantityType(.dietaryEnergyConsumed)
        case .protein: HKQuantityType(.dietaryProtein)
        case .carbohydrate: HKQuantityType(.dietaryCarbohydrates)
        case .fat: HKQuantityType(.dietaryFatTotal)
        case .saturates: HKQuantityType(.dietaryFatSaturated)
        case .sugars: HKQuantityType(.dietarySugar)
        case .fibre: HKQuantityType(.dietaryFiber)
        case .sodium: HKQuantityType(.dietarySodium)
        }
    }

    private static func unit(for field: HealthField) -> HKUnit {
        switch field {
        case .energy: .kilocalorie()
        case .sodium: .gramUnit(with: .milli)
        default: .gram()
        }
    }

    /// iOS's own sheet. The cover for the app switcher waits behind it, if there is anything new to ask (`PermissionPrompt`).
    @MainActor static func ask(toShare: Set<HKSampleType>, read: Set<HKObjectType>) async throws {
        let status = try? await store.statusForAuthorizationRequest(toShare: toShare, read: read)
        try await PermissionPrompt.shared.ask(willShow: status == .shouldRequest) {
            try await store.requestAuthorization(toShare: toShare, read: read)
        }
    }

    /// The nutrition figures, for a sheet that asks for other kinds with them (`HealthMovementStore.requestAccess`).
    static var readTypes: Set<HKObjectType> { Set(HealthField.allCases.map { type(for: $0) as HKObjectType }) }

    /// Shows iOS's own sheet for the nutrition figures, for reading and, at Read and write, writing.
    static func requestAccess(writing: Bool) async throws {
        guard isAvailable else { throw Problem.unavailable }
        let types = Set(HealthField.allCases.map { type(for: $0) })
        try await ask(toShare: writing ? types : [], read: types)
    }

    /// What Health holds as eaten between two moments, for each figure asked about, in the pick's
    /// own unit, with the names of the apps that logged it.
    static func eaten(_ fields: [HealthField], from start: Date, to end: Date) async -> [HealthField: HealthEaten] {
        guard isAvailable else { return [:] }
        var result: [HealthField: HealthEaten] = [:]
        for field in fields {
            if let eaten = await sum(field, from: start, to: end) { result[field] = eaten }
        }
        return result
    }

    private static func sum(_ field: HealthField, from start: Date, to end: Date) async -> HealthEaten? {
        let unit = unit(for: field)
        return await withCheckedContinuation { done in
            let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
            let query = HKStatisticsQuery(quantityType: type(for: field), quantitySamplePredicate: predicate,
                                          options: [.cumulativeSum, .separateBySource]) { _, statistics, _ in
                guard let amount = statistics?.sumQuantity()?.doubleValue(for: unit), amount > 0 else {
                    done.resume(returning: nil)
                    return
                }
                let sources = (statistics?.sources ?? []).map(\.name)
                done.resume(returning: HealthEaten(amount: field.shownAmount(fromHealth: amount), sources: sources))
            }
            store.execute(query)
        }
    }

    private static func mark(for id: UUID) -> NSPredicate {
        NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForObjects(from: .default()),
            HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeyExternalUUID, allowedValues: [id.uuidString])
        ])
    }

    /// Writes one meal's figures as a food entry, in place of any written for the same dish before.
    static func write(_ entry: HealthEntry) async throws {
        guard isAvailable else { throw Problem.unavailable }
        try await remove(entry.id)
        let metadata: [String: Any] = [HKMetadataKeyFoodType: entry.title, HKMetadataKeyExternalUUID: entry.id.uuidString]
        let samples = entry.amounts.map { field, amount in
            HKQuantitySample(type: type(for: field), quantity: HKQuantity(unit: unit(for: field), doubleValue: amount),
                             start: entry.date, end: entry.date, metadata: metadata)
        }
        guard !samples.isEmpty else { return }
        let food = HKCorrelation(type: HKCorrelationType(.food), start: entry.date, end: entry.date,
                                 objects: Set(samples), metadata: metadata)
        try await store.save(food)
    }

    /// Removes what Inglenook wrote for one dish.
    static func remove(_ id: UUID) async throws {
        guard isAvailable else { throw Problem.unavailable }
        try await delete(matching: mark(for: id))
    }

    /// Removes everything Inglenook ever wrote to Health. Other apps' entries are never touched.
    static func removeAll() async throws {
        guard isAvailable else { throw Problem.unavailable }
        try await delete(matching: HKQuery.predicateForObjects(from: .default()))
    }

    private static func delete(matching predicate: NSPredicate) async throws {
        let types: [HKObjectType] = [HKCorrelationType(.food)] + HealthField.allCases.map { type(for: $0) }
        for type in types {
            do {
                _ = try await store.deleteObjects(of: type, predicate: predicate)
            } catch let error as HKError where error.code == .errorAuthorizationNotDetermined || error.code == .errorAuthorizationDenied {
                // A kind Inglenook was never allowed to write holds nothing of Inglenook's.
                continue
            }
        }
    }
    #else
    static var isAvailable: Bool { false }
    static func requestAccess(writing: Bool) async throws { throw Problem.unavailable }
    static func eaten(_ fields: [HealthField], from start: Date, to end: Date) async -> [HealthField: HealthEaten] { [:] }
    static func write(_ entry: HealthEntry) async throws { throw Problem.unavailable }
    static func remove(_ id: UUID) async throws { throw Problem.unavailable }
    static func removeAll() async throws { throw Problem.unavailable }
    #endif
}
