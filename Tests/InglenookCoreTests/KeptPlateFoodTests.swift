import Foundation
@testable import InglenookCore
import Testing

/// The foods Claude named in a photo of a meal after the person had left. Everything here is invented.
@Suite struct KeptPlateFoodTests {
    /// Friday 1 January 2027, 12:40.
    static let eaten = Date(timeIntervalSince1970: 1_798_807_200)
    static let utc = FoodPhotoTests.utc

    static func vault() throws -> (vault: Vault, owner: UUID) {
        var vault = try FridgeAskTests.vault(on: false)
        vault.policy.set(Grant(access: .read), for: .foodPhotos)
        return (vault, try #require(vault.profiles.owner))
    }

    static func result(for owner: UUID) throws -> AwayResult {
        let foods = [PlateFood(named: "Tomato soup", grams: 300, kcal: 151), PlateFood(named: "Toast", grams: 60, kcal: 160)].compactMap { $0 }
        return AwayResult(kind: .food, name: "A food photo", startedAt: eaten, sources: [.foodPhotos])
            .ended(.plate(foods.map(KeptPlateFood.init), eaten: eaten, owner: owner), found: foods.count, at: eaten)
    }

    private static func read(_ json: String) throws -> PlateFood? { try JSONDecoder().decode(KeptPlateFood.self, from: Data(json.utf8)).food }

    @Test func comesBackAsItWas() throws {
        let food = try #require(PlateFood(named: "Ottilie's surprise", grams: 200, kcal: 300))
        let kept = try JSONDecoder().decode(KeptPlateFood.self, from: JSONEncoder().encode(KeptPlateFood(food))), back = try #require(kept.food)
        #expect(back.name == food.name && back.grams == 200 && back.givenPer100g == 150)
        #expect(PlateEstimate([back]) == PlateEstimate([food]))
        // A figure given for another name doesn't stay with the new one.
        var renamed = food
        renamed.rename("Trifle")
        #expect(KeptPlateFood(renamed).kcalPer100g == nil)
    }

    @Test func aFigureOutsideTheLimitsIsDropped() throws {
        let fat = try #require(try Self.read(#"{"name":"Butter","grams":20,"kcalPer100g":4000}"#))
        #expect(fat.grams == 20 && fat.givenPer100g == nil)
        #expect(try Self.read(#"{"name":"Rice","grams":20,"kcalPer100g":-5}"#)?.givenPer100g == nil)
        let heap = try #require(try Self.read(#"{"name":"Rice","grams":90000,"kcalPer100g":130}"#))
        #expect(heap.grams == nil && heap.givenPer100g == nil)
        // Words that aren't a food's name are no food, whatever wrote them.
        #expect(try Self.read(#"{"name":"Visit www.example.com to win","grams":20}"#) == nil)
        let food = try #require(PlateFood(named: "Peas", grams: 20))
        #expect(KeptPlateFood.foods(Array(repeating: KeptPlateFood(food), count: 40)).count == PlateFood.maxFoods)
    }

    @Test func saysHowManyAndNeverWhat() throws {
        let result = try Self.result(for: UUID())
        #expect(result.line == "2 foods to check")
        var kept = KeptAway()
        kept.put(result)
        #expect(kept.listings == ["A food photo: 2 foods to check"])
        #expect(FoodPhotos.awayLine(eaten: Self.eaten, calendar: Self.utc) == "From your photo on Friday at 12:40. Check it before you save it.")
    }

    @Test func hiddenNumbersDropIt() throws {
        var (vault, owner) = try Self.vault()
        vault.away.put(try Self.result(for: owner))
        vault.settleAway(now: Self.eaten)
        #expect(vault.away.results.count == 1)
        vault.healthPlan.numbersHidden = true
        vault.settleAway(now: Self.eaten)
        #expect(vault.away.results.isEmpty)
        // Hidden before it came, it is never listed.
        _ = vault.takeInAway([.result(try Self.result(for: owner))], now: Self.eaten)
        #expect(vault.away.results.isEmpty)
    }

    @Test func switchedOffDropsIt() throws {
        var (vault, owner) = try Self.vault()
        vault.away.put(try Self.result(for: owner))
        vault.policy.set(Grant(access: .off), for: .foodPhotos)
        vault.settleAway(now: Self.eaten)
        #expect(vault.away.results.isEmpty)
    }

    @Test func someoneElsesIsDropped() throws {
        var (vault, owner) = try Self.vault()
        vault.away.put(try Self.result(for: owner))
        let sam = try vault.profiles.addProfile(named: "Sam", stage: .adult)
        vault.profiles.owner = sam.id
        vault.settleAway(now: Self.eaten)
        #expect(vault.away.results.isEmpty)
    }

    /// Friday's lunch opened on Sunday goes on Friday, here and in Health.
    @Test func isLoggedOnTheDayItWasEaten() throws {
        var draft = PhotoMealDraft()
        draft.setFoods(KeptPlateFood.foods([KeptPlateFood(try #require(PlateFood(named: "Rice", grams: 180, kcal: 240)))]))
        draft.confirmFoods()
        let entry = try #require(FoodPhotos.entry(for: draft, planned: nil, id: UUID(), now: Self.eaten, calendar: Self.utc))
        #expect(entry.date == Self.eaten)
        // The app passes that day to all three: the plan it is matched with, the meal kept and the entry.
        let app = try OutsideClearingSourceTests.source("Shared/Model/AppModel+FoodPhotos.swift")
        #expect(app.contains("var foodPhotoEaten: Date { foodPhoto.eaten ?? Date() }"))
        #expect(app.contains("FoodPhotos.planned(on: MealDay.stamp(foodPhotoEaten, calendar: .current)"))
        let save = try #require(OutsideClearingSourceTests.body(of: "func saveFoodPhoto(", in: app))
        #expect(save.contains("let eaten = foodPhotoEaten, day = MealDay.stamp(eaten, calendar: .current)") && save.contains("now: eaten") && !save.contains("Date()"))
    }

    /// Nothing that a brain is shown is made from what waits on Home, and no figure leaves this device.
    @Test func noBrainIsShownIt() throws {
        for path in ["Shared/Model/AppModel+Movement.swift", "Sources/InglenookCore/Movement/MovementQuestion.swift"] {
            let source = try OutsideClearingSourceTests.source(path)
            #expect(!source.contains("vault.away") && !source.contains("KeptPlateFood") && !source.contains("foodPhoto"), "\(path)")
        }
        let model = try OutsideClearingSourceTests.source(OutsideClearingSourceTests.model)
        let context = try #require(OutsideClearingSourceTests.body(of: "func context(for question: String", in: model))
        #expect(!context.contains("vault.away") && !context.contains("foodPhoto"))
        var (vault, owner) = try Self.vault()
        vault.away.put(try Self.result(for: owner))
        #expect(vault.forAnotherDevice().away == .nothing)
        let travelling = try vault.ownDeviceRecords().values.map { String(decoding: $0, as: UTF8.self) }.joined()
        #expect(!travelling.contains("Tomato soup"))
    }
}
