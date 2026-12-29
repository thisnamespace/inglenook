import Foundation
import InglenookCore

// Meals and groceries, step 11b (docs/plans/meals.md, section 6): Apple Health's nutrition figures
// for the person whose device this is. The source's access is the usual grant: Off, Read only, or
// Read and write. Reading shows "eaten" beside "planned"; writing happens only on the user's own
// tap of "I ate this". No brain sees any of it, and nothing read is kept.
extension AppModel {
    var healthAccess: AccessLevel { vault.policy.grant(for: .health).access }

    /// The adult this device belongs to, when Health is on for them.
    var healthPerson: FamilyProfile? {
        healthAccess > .off ? HealthNutrition.person(in: vault.profiles) : nil
    }

    /// Asked when the source is switched on: is there someone to link, and does iOS show its sheet?
    /// Returns why not, or nil.
    func openHealth(writing: Bool) async -> String? {
        if let problem = HealthNutrition.problem(in: vault.profiles) { return problem }
        if isUITest { return nil }
        do {
            try await HealthNutritionStore.requestAccess(writing: writing)
            return nil
        } catch let problem as HealthNutritionStore.Problem {
            return problem.message
        } catch {
            return "Apple Health didn't open. Check Inglenook under Health, Sharing, Apps."
        }
    }

    /// What Health says this device's person ate on a day, for the figures they track.
    func healthEaten(on day: String) async -> [TrackPick: HealthEaten] {
        guard state == .unlocked, let person = healthPerson, let start = MealDay.date(day, calendar: .current),
              let end = Calendar.current.date(byAdding: .day, value: 1, to: start) else { return [:] }
        let fields = vault.meals.tracking.tracking(for: person).figures.compactMap(HealthField.init(pick:))
        guard !fields.isEmpty else { return [:] }
        if isUITest {
            // HealthKit's sheet can't be answered in a UI test: invented figures from an invented app.
            return Dictionary(fields.map { ($0.pick, HealthEaten(amount: $0 == .energy ? 1_750 : 20, sources: ["Diet app"])) },
                              uniquingKeysWith: { first, _ in first })
        }
        let mark = openMark
        let eaten = await HealthNutritionStore.eaten(fields, from: start, to: end)
        // Locked while Health answered: its figures aren't handed on.
        guard stillOpen(mark) else { return [:] }
        return Dictionary(eaten.map { ($0.key.pick, $0.value) }, uniquingKeysWith: { first, _ in first })
    }

    /// The user's tap on "I ate this", or taking it back. At Read and write the meal's figures are
    /// written to Health, or removed from it. Returns what went wrong, or nil.
    @discardableResult
    func setEaten(_ entry: HealthEntry, _ eaten: Bool) async -> String? {
        guard state == .unlocked, healthPerson != nil else { return nil }
        setMeals { $0.setEaten(entry.id, eaten) }
        guard healthAccess == .readWrite, !isUITest else { return nil }
        do {
            if eaten { try await HealthNutritionStore.write(entry) } else { try await HealthNutritionStore.remove(entry.id) }
            return nil
        } catch {
            setMeals { $0.setEaten(entry.id, !eaten) }
            return eaten ? "Health didn't take it. Check that Inglenook may write nutrition under Health, Sharing, Apps."
                         : "Health didn't remove it. You can delete it in the Health app."
        }
    }

    /// "Remove what Inglenook wrote": every food entry of Inglenook's leaves Health, and the marks go.
    func removeHealthEntries() async -> String {
        guard state == .unlocked else { return "Unlock Inglenook first." }
        if !isUITest {
            do {
                try await HealthNutritionStore.removeAll()
            } catch {
                return "Health didn't remove them. You can delete them in the Health app, under Sharing, Apps, Inglenook."
            }
        }
        setMeals { $0.eaten = [] }
        update { $0.foodPhotos.leftHealth() }
        return "Removed. Entries from other apps were left alone."
    }
}
