import Foundation
@testable import InglenookCore
import Testing

/// Meals and recipes on two fake phones that share a fake iCloud. The family is invented.
@Suite("Family meals") struct FamilyMealsTests {
    static let on = FamilySharingChoices(meals: true)
    static let now = FamilyJoiningTests.now
    let day = "2027-01-14"

    /// One adult's phone: its place in the family, its own profiles (with their own ids) and its meals.
    struct Phone {
        var phone: FakePhone
        var people: FamilyMealPeople
        /// Profile ids on this phone.
        let sam = UUID(), alex = UUID(), ella = UUID(), gran = UUID()
        var book = MealBook()

        init(_ phone: FakePhone, sam: UUID, alex: UUID, ella: UUID) {
            self.phone = phone
            people = FamilyMealPeople(pairs: [(self.sam, sam), (self.alex, alex), (self.ella, ella)])
        }

        @discardableResult
        mutating func change(_ change: (inout MealBook) throws -> Void) rethrows -> [String] {
            let old = book
            try change(&book)
            return phone.replica.shareMeals(from: old, to: book, people: people, choices: FamilyMealsTests.on, now: FamilyMealsTests.now)
        }

        mutating func sync() async {
            await phone.sync()
            book.receive(from: phone.replica, people: people, now: FamilyMealsTests.now)
        }
    }

    static func phones() async throws -> (sam: Phone, alex: Phone, cloud: FakeICloud) {
        let family = try await FamilyJoiningTests.family()
        let sam = try #require(family.sam.replica.memberID), alex = try #require(family.alex.replica.memberID)
        return (Phone(family.sam, sam: sam, alex: alex, ella: family.ella.id),
                Phone(family.alex, sam: sam, alex: alex, ella: family.ella.id), family.cloud)
    }

    @Test func aRecipeAndAMealReachTheOtherPhoneOnItsOwnProfiles() async throws {
        var (sam, alex, cloud) = try await Self.phones()
        let soup = Recipe(title: "Soup", serves: 4, ingredients: [Ingredient(name: "carrot", amount: 4)], source: .brain, sourceNote: "Claude")
        let everyone = [sam.sam, sam.alex, sam.ella], child = sam.ella
        let refused = try sam.change { book in
            try book.save(soup)
            book.plan.add(Dish(recipeID: soup.id, title: "Soup", eaters: everyone, portions: [child: 0.4],
                               swaps: [DishSwap(eaters: [child], title: "Cheese on toast")]), on: day, at: .dinner)
        }
        #expect(refused.isEmpty)
        await sam.sync()
        await alex.sync()
        let recipe = try #require(alex.book.recipes.first)
        #expect(recipe.title == "Soup" && recipe.ingredients == soup.ingredients)
        // Not which brain it came from, and not the portion.
        #expect(recipe.source == .family && recipe.sourceNote == nil)
        let dish = try #require(alex.book.plan.meal(on: day, at: .dinner)?.dishes.first)
        #expect(dish.eaters == [alex.sam, alex.alex, alex.ella])
        #expect(dish.swaps.first?.eaters == [alex.ella])
        #expect(dish.portions.isEmpty)
        // Sam's own copy is as it was.
        #expect(sam.book.recipes.first?.sourceNote == "Claude")
        #expect(sam.book.plan.meal(on: day, at: .dinner)?.dishes.first?.portions == [child: 0.4])
        for payload in await cloud.payloads {
            let text = String(decoding: payload, as: UTF8.self)
            for word in ["Soup", "carrot", "Cheese", "Claude"] { #expect(!text.contains(word), "\(word)") }
        }
    }

    @Test func aChangeAndADeleteGoBothWays() async throws {
        var (sam, alex, _) = try await Self.phones()
        let pie = Recipe(title: "Pie", ingredients: [Ingredient(name: "potato", amount: 6)])
        let both = [sam.sam, sam.ella]
        try sam.change { book in
            try book.save(pie)
            book.plan.add(Dish(recipeID: pie.id, title: "Pie", eaters: both), on: day, at: .dinner)
            book.plan.add(Dish(title: "Porridge", eaters: both), on: day, at: .breakfast)
        }
        await sam.sync()
        await alex.sync()
        // Alex joins the pie, and takes breakfast off.
        let me = alex.alex
        alex.change { book in
            var dish = book.plan.meal(on: day, at: .dinner)!.dishes[0]
            dish.eaters.append(me)
            book.plan.set([dish], on: day, at: .dinner)
            book.plan.set([], on: day, at: .breakfast)
        }
        await alex.sync()
        await sam.sync()
        #expect(sam.book.plan.meal(on: day, at: .dinner)?.dishes.first.map { Set($0.eaters) } == [sam.sam, sam.ella, sam.alex])
        #expect(sam.book.plan.meal(on: day, at: .breakfast) == nil)
        // Sam deletes the recipe: the dish stays, and buys nothing.
        sam.change { $0.deleteRecipe(pie.id) }
        await sam.sync()
        await alex.sync()
        #expect(alex.book.recipes.isEmpty)
        #expect(alex.book.plan.meal(on: day, at: .dinner)?.dishes.first?.title == "Pie")
        #expect(alex.book.plan.meal(on: day, at: .dinner)?.dishes.first?.recipeID == nil)
        // Nothing left to say: another sync changes neither.
        let before = (sam.book, alex.book)
        await sam.sync()
        await alex.sync()
        #expect(sam.book == before.0 && alex.book == before.1)
    }

    @Test func someoneOutsideTheFamilyStaysOnThisPhone() async throws {
        var (sam, alex, _) = try await Self.phones()
        let gran = sam.gran, me = sam.sam
        sam.change { book in
            book.plan.set([Dish(title: "Stew", eaters: [me, gran], portions: [gran: 0.5]), Dish(title: "Gran's fish", eaters: [gran])],
                          on: day, at: .dinner)
        }
        await sam.sync()
        await alex.sync()
        #expect(alex.book.plan.meal(on: day, at: .dinner)?.dishes.map(\.title) == ["Stew"])
        #expect(alex.book.plan.meal(on: day, at: .dinner)?.dishes.first?.eaters == [alex.sam])
        // Alex renames the stew: Gran is still down for it on Sam's phone, and for her own dish.
        alex.change { book in
            var dish = book.plan.meal(on: day, at: .dinner)!.dishes[0]
            dish.title = "Beef stew"
            book.plan.set([dish], on: day, at: .dinner)
        }
        await alex.sync()
        await sam.sync()
        let dishes = try #require(sam.book.plan.meal(on: day, at: .dinner)?.dishes)
        #expect(dishes.map(\.title) == ["Beef stew", "Gran's fish"])
        #expect(dishes[0].eaters == [me, gran] && dishes[0].portions == [gran: 0.5])
    }

    @Test func aMemberThisPhoneHasNoProfileForIsNotTakenOff() async throws {
        var (sam, alex, _) = try await Self.phones()
        let everyone = [sam.sam, sam.alex, sam.ella]
        sam.change { $0.plan.add(Dish(title: "Pie", eaters: everyone), on: day, at: .dinner) }
        await sam.sync()
        // Alex hasn't linked Ella yet.
        alex.people = FamilyMealPeople(pairs: [(alex.sam, alex.people.members[alex.sam]!), (alex.alex, alex.people.members[alex.alex]!)])
        await alex.sync()
        #expect(alex.book.plan.meal(on: day, at: .dinner)?.dishes.first?.eaters == [alex.sam, alex.alex])
        alex.change { book in
            var dish = book.plan.meal(on: day, at: .dinner)!.dishes[0]
            dish.title = "Fish pie"
            book.plan.set([dish], on: day, at: .dinner)
        }
        await alex.sync()
        await sam.sync()
        #expect(sam.book.plan.meal(on: day, at: .dinner)?.dishes.first?.title == "Fish pie")
        #expect(sam.book.plan.meal(on: day, at: .dinner)?.dishes.first.map { Set($0.eaters) } == Set(everyone))
    }

    @Test func whoEatsElsewhereIsShared() async throws {
        var (sam, alex, _) = try await Self.phones()
        let entry = EatsElsewhere(person: sam.ella, place: "nursery", weekdays: [2, 3], slots: [.lunch])
        sam.change { $0.setElsewhere(entry, today: day, calendar: .current) }
        await sam.sync()
        await alex.sync()
        #expect(alex.book.eatsElsewhere == [EatsElsewhere(id: entry.id, person: alex.ella, place: "nursery", weekdays: [2, 3], slots: [.lunch])])
        alex.change { $0.removeElsewhere(entry.id) }
        await alex.sync()
        await sam.sync()
        #expect(sam.book.eatsElsewhere.isEmpty)
    }

    @Test func nothingIsSharedWhileItIsOff() async throws {
        var (sam, alex, _) = try await Self.phones()
        let old = sam.book, me = sam.sam
        sam.book.plan.add(Dish(title: "Pie", eaters: [me]), on: day, at: .dinner)
        #expect(sam.phone.replica.shareMeals(from: old, to: sam.book, people: sam.people, choices: .none).isEmpty)
        #expect(throws: FamilyReplicaError.refused(FamilyShareGate.mealsOff)) {
            try sam.phone.replica.share(.recipe(SharedRecipe(Recipe(title: "Pie", ingredients: [Ingredient(name: "potato")]))))
        }
        await sam.sync()
        await alex.sync()
        #expect(alex.book.isEmpty)
        // An older choice, kept before there was a switch for meals, reads as off.
        #expect(try JSONDecoder().decode(FamilySharingChoices.self, from: Data("{\"collections\":[]}".utf8)) == .none)
    }

    @Test func switchingOnAddsToWhatTheFamilyHasAndReplacesNothingOfTheirs() async throws {
        var (sam, alex, _) = try await Self.phones()
        let samEats = sam.sam, alexEats = alex.alex
        sam.change { $0.plan.add(Dish(title: "Pie", eaters: [samEats]), on: day, at: .dinner) }
        await sam.sync()
        try alex.book.save(Recipe(title: "Dal", ingredients: [Ingredient(name: "lentils", amount: 200, unit: .gram)]))
        alex.book.plan.add(Dish(title: "Toast", eaters: [alexEats]), on: day, at: .breakfast)
        alex.book.plan.add(Dish(title: "Curry", eaters: [alexEats]), on: day, at: .dinner)
        await alex.phone.sync()
        #expect(alex.phone.replica.startSharingMeals(alex.book, people: alex.people, choices: Self.on, now: Self.now).isEmpty)
        await alex.sync()
        await sam.sync()
        for phone in [sam, alex] {
            #expect(phone.book.recipes.map(\.title) == ["Dal"])
            #expect(phone.book.plan.meal(on: day, at: .breakfast)?.dishes.map(\.title) == ["Toast"])
            #expect(phone.book.plan.meal(on: day, at: .dinner)?.dishes.map(\.title) == ["Pie"])
        }
    }

    @Test func aDishAboutSomeonesAllergyStaysHereAndIsNotReplaced() async throws {
        var (sam, alex, _) = try await Self.phones()
        let both = [sam.sam, sam.ella]
        sam.change { $0.plan.add(Dish(title: "Pancakes", eaters: both), on: day, at: .breakfast) }
        await sam.sync()
        await alex.sync()
        alex.change { book in
            var dish = book.plan.meal(on: day, at: .breakfast)!.dishes[0]
            dish.title = "Pancakes and fruit"
            book.plan.set([dish], on: day, at: .breakfast)
        }
        await alex.sync()
        await sam.sync()
        let refused = sam.change { book in
            var dish = book.plan.meal(on: day, at: .breakfast)!.dishes[0]
            dish.title = "Ella's allergy pancakes"
            book.plan.set([dish], on: day, at: .breakfast)
        }
        #expect(refused == ["Profiles, allergies and ages stay on this phone. Each adult adds them on their own."])
        await sam.sync()
        #expect(sam.book.plan.meal(on: day, at: .breakfast)?.dishes.first?.title == "Ella's allergy pancakes")
        await alex.sync()
        #expect(alex.book.plan.meal(on: day, at: .breakfast)?.dishes.first?.title == "Pancakes and fruit")
        // A dish that is only free of something is a dish.
        #expect(sam.change { $0.plan.add(Dish(title: "Dairy-free ice cream", eaters: both), on: day, at: .dinner) }.isEmpty)
    }
}
