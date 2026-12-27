import Foundation
import Testing
@testable import InglenookCore

/// Stage 3, D2: shared meals as the app runs them, a sync at a time, on two fake phones with their
/// own people. Invented family: Sam and Alex, with Ella and Noah (rule 7).
@Suite("Family meals wiring")
struct FamilyMealsWiringTests {
    static let now = FamilyJoiningTests.now
    let monday = "2027-01-11", tuesday = "2027-01-12"

    /// One adult's phone as the app holds it: the family, its own People and its own meal book.
    struct Phone {
        var family: FamilyState
        let client: FakeICloud.Client
        var profiles = ProfileBook()
        var book = MealBook()
        var people: FamilyMealPeople { FamilyMealPeople(profiles) }

        func profile(_ name: String) -> UUID { profiles.people.first { $0.name == name }!.id }

        /// What `AppModel.syncFamily` does: share, sync, take in.
        @discardableResult
        mutating func sync() async -> [String] {
            let snapshot = book
            let refused = family.shareMealChanges(snapshot, people: people, now: FamilyMealsWiringTests.now)
            await family.sync(over: client, marks: .none, now: FamilyMealsWiringTests.now)
            family.receiveMeals(into: &book, sharedFrom: snapshot, people: people, now: FamilyMealsWiringTests.now)
            return refused
        }

        /// What `AppModel.performMeal` does when a brain changes the meals.
        mutating func brainChanges(_ change: (inout MealBook) throws -> Void) rethrows {
            let old = book
            try change(&book)
            family.holdMealChanges(from: old, to: book, people: people)
        }
    }

    /// Sam and Alex in one family, each with their own People linked to the members, and meals on.
    /// Sam's phone knows Ella is allergic to peanuts; Alex's doesn't yet.
    static func phones() async throws -> (sam: Phone, alex: Phone, cloud: FakeICloud) {
        let joined = try await FamilyJoiningTests.family()
        var sam = Phone(family: FamilyState(replica: joined.sam.replica), client: joined.sam.client)
        var alex = Phone(family: FamilyState(replica: joined.alex.replica), client: joined.alex.client)
        try link(&sam, members: sam.family.replica!.members)
        try link(&alex, members: alex.family.replica!.members)
        let ella = sam.profile("Ella")
        try sam.profiles.addTag("Peanuts", to: .allergies, for: ella)
        sam.family.setSharingMeals(true)
        alex.family.setSharingMeals(true)
        await sam.sync()
        await alex.sync()
        return (sam, alex, joined.cloud)
    }

    /// Each member added to People on this phone, linked, as the match question's yes does.
    static func link(_ phone: inout Phone, members: [FamilyMember]) throws {
        for member in members { try FamilyMatch.add(member, to: &phone.profiles, now: now) }
    }

    /// Every item record in the fake iCloud, opened with the family's key.
    static func opened(_ cloud: FakeICloud, with phone: Phone) async throws -> [FamilyRecord] {
        try await FamilyWiringTests.openedRecords(cloud, with: phone.family).map(\.value)
    }

    // MARK: Reaching the other phone

    @Test func aMealOnSamsPhoneReachesAlexWithTheChildrenAsMembersAndNoAllergy() async throws {
        var (sam, alex, cloud) = try await Self.phones()
        let satay = Recipe(title: "Chicken satay", serves: 4, ingredients: [Ingredient(name: "peanut butter", amount: 2)])
        let eaters = [sam.profile("Sam"), sam.profile("Ella")]
        try sam.book.save(satay)
        sam.book.plan.add(Dish(recipeID: satay.id, title: "Chicken satay", eaters: eaters, portions: [sam.profile("Ella"): 0.5]),
                          on: monday, at: .dinner)
        #expect(await sam.sync().isEmpty)
        await alex.sync()

        let dish = try #require(alex.book.plan.meal(on: monday, at: .dinner)?.dishes.first)
        #expect(dish.title == "Chicken satay")
        #expect(Set(dish.eaters) == [alex.profile("Sam"), alex.profile("Ella")])
        #expect(dish.portions.isEmpty)
        #expect(alex.book.recipes.map(\.title) == ["Chicken satay"])

        // In iCloud the meal names members, never this phone's profiles, and nothing says allergy.
        let ella = try #require(sam.family.replica?.children.first { $0.name == "Ella" })
        let records = try await Self.opened(cloud, with: sam)
        let meal = try #require(records.compactMap { record -> SharedMeal? in
            if case .meal(let meal) = record.item { return meal }
            return nil
        }.first)
        #expect(meal.dishes.first?.eaters.contains(ella.id) == true)
        #expect(meal.dishes.first?.eaters.contains(sam.profile("Ella")) == false)
        for record in records {
            let json = String(decoding: try record.encoded(), as: UTF8.self).lowercased()
            #expect(!json.contains("allerg") && !json.contains("peanuts") && !json.contains("0.5"), "\(record.item.recordName)")
        }
    }

    // MARK: Allow and tell me

    @Test func aChangeMadeUnderAllowAndTellMeWaitsForATap() async throws {
        var (sam, alex, cloud) = try await Self.phones()
        let me = sam.profile("Sam")
        sam.brainChanges { $0.plan.add(Dish(title: "Fish pie", eaters: [me]), on: monday, at: .dinner) }
        #expect(sam.family.heldMealCount == 1)
        await sam.sync()
        await alex.sync()
        // Not shared, and still on Sam's phone.
        #expect(alex.book.plan.meal(on: monday, at: .dinner) == nil)
        #expect(sam.book.plan.meal(on: monday, at: .dinner)?.dishes.map(\.title) == ["Fish pie"])
        let titles = try await Self.opened(cloud, with: sam).compactMap { record -> String? in
            if case .meal(let meal) = record.item { return meal.dishes.first?.title }
            return nil
        }
        #expect(!titles.contains("Fish pie"))

        // Alex plans the same evening meanwhile: Sam's held change isn't replaced by it.
        let alexMe = alex.profile("Alex")
        alex.book.plan.add(Dish(title: "Pasta", eaters: [alexMe]), on: monday, at: .dinner)
        await alex.sync()
        await sam.sync()
        #expect(sam.book.plan.meal(on: monday, at: .dinner)?.dishes.map(\.title) == ["Fish pie"])

        // Sam taps Share: it goes at the next sync, as it is on Sam's phone.
        #expect(sam.family.shareHeldMeals(sam.book, people: sam.people, now: Self.now).isEmpty)
        #expect(sam.family.heldMealCount == 0)
        await sam.sync()
        await alex.sync()
        #expect(alex.book.plan.meal(on: monday, at: .dinner)?.dishes.map(\.title) == ["Fish pie"])
    }

    @Test func nothingIsHeldOrSharedWhileMealsAreOff() async throws {
        var (sam, alex, _) = try await Self.phones()
        sam.family.setSharingMeals(false)
        let me = sam.profile("Sam")
        sam.brainChanges { $0.plan.add(Dish(title: "Soup", eaters: [me]), on: tuesday, at: .lunch) }
        sam.book.plan.add(Dish(title: "Toast", eaters: [me]), on: tuesday, at: .breakfast)
        #expect(sam.family.heldMealCount == 0)
        await sam.sync()
        await alex.sync()
        #expect(alex.book.plan.meal(on: tuesday, at: .lunch) == nil)
        #expect(alex.book.plan.meal(on: tuesday, at: .breakfast) == nil)
        #expect(sam.family.mealsBaseline == nil)
    }

    // MARK: Allergies

    @Test func eachPhoneChecksADishAgainstItsOwnPeoplesAllergies() async throws {
        var (sam, alex, _) = try await Self.phones()
        // Alex plans it. Alex's phone has no allergy for Ella, so it finds nothing to warn about.
        let satay = Recipe(title: "Satay noodles", serves: 4, ingredients: [Ingredient(name: "peanut butter", amount: 2)])
        try alex.book.save(satay)
        alex.book.plan.add(Dish(recipeID: satay.id, title: "Satay noodles", eaters: [alex.profile("Alex"), alex.profile("Ella")]),
                           on: tuesday, at: .dinner)
        await alex.sync()
        await sam.sync()
        let onAlex = try #require(alex.book.plan.meal(on: tuesday, at: .dinner)?.dishes.first)
        let onSam = try #require(sam.book.plan.meal(on: tuesday, at: .dinner)?.dishes.first)
        #expect(MealCheck.warnings(for: onAlex, in: alex.book, people: alex.profiles.people).filter { $0.kind == .allergy }.isEmpty)
        // Sam's phone knows Ella's allergy, and warns on its own copy.
        let warnings = MealCheck.warnings(for: onSam, in: sam.book, people: sam.profiles.people).filter { $0.kind == .allergy }
        #expect(!warnings.isEmpty)
        #expect(warnings.allSatisfy { $0.person == sam.profile("Ella") })
        // The second adult is asked for the children's allergies, which are never shared.
        let children = try #require(alex.family.replica?.children)
        #expect(FamilyAllergies.notes(children: children, profiles: alex.profiles).contains("No allergies entered for Ella"))
    }

    // MARK: Offline

    @Test func offlineEditsToDifferentDaysDontConflict() async throws {
        var (sam, alex, cloud) = try await Self.phones()
        await cloud.setOffline("sam", true)
        await cloud.setOffline("alex", true)
        let samMe = sam.profile("Sam"), alexMe = alex.profile("Alex")
        sam.book.plan.add(Dish(title: "Shepherd's pie", eaters: [samMe]), on: monday, at: .dinner)
        alex.book.plan.add(Dish(title: "Risotto", eaters: [alexMe]), on: tuesday, at: .dinner)
        await sam.sync()
        await alex.sync()
        #expect(sam.family.lastOffline == Self.now && alex.family.lastOffline == Self.now)
        await cloud.setOffline("sam", false)
        await cloud.setOffline("alex", false)
        await sam.sync()
        await alex.sync()
        await sam.sync()
        for phone in [sam, alex] {
            #expect(phone.book.plan.meal(on: monday, at: .dinner)?.dishes.map(\.title) == ["Shepherd's pie"])
            #expect(phone.book.plan.meal(on: tuesday, at: .dinner)?.dishes.map(\.title) == ["Risotto"])
        }
    }

    @Test func aChangeMadeWhileASyncIsOutGoesNextTime() async throws {
        var (sam, alex, _) = try await Self.phones()
        let samMe = sam.profile("Sam")
        let snapshot = sam.book
        sam.family.shareMealChanges(snapshot, people: sam.people, now: Self.now)
        await sam.family.sync(over: sam.client, marks: .none, now: Self.now)
        // Sam plans a dish while the sync is out.
        sam.book.plan.add(Dish(title: "Curry", eaters: [samMe]), on: monday, at: .dinner)
        sam.family.receiveMeals(into: &sam.book, sharedFrom: snapshot, people: sam.people, now: Self.now)
        #expect(sam.book.plan.meal(on: monday, at: .dinner)?.dishes.map(\.title) == ["Curry"])
        await sam.sync()
        await alex.sync()
        #expect(alex.book.plan.meal(on: monday, at: .dinner)?.dishes.map(\.title) == ["Curry"])
    }

    @Test func theMealsStateKeepsInTheVault() throws {
        var state = FamilyState(sharing: FamilySharingChoices(meals: true))
        state.mealsBaseline = MealBook(recipes: [Recipe(title: "Soup")])
        state.mealsHeld = ["meal.abc"]
        var vault = Vault()
        vault.family = state
        let back = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
        #expect(back.family?.mealsHeld == ["meal.abc"])
        #expect(back.family?.mealsBaseline?.recipes.map(\.title) == ["Soup"])
    }
}
