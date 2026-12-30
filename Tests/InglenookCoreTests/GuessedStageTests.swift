import Foundation
import Testing
@testable import InglenookCore

/// Someone made from a calendar's name may be a child until the family says, so nothing only for adults is offered for them.
/// Every name is invented (rule 7).
@Suite("Someone who may be a child")
struct GuessedStageTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }()
    private static let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 10))!

    /// Ella, made from a calendar's name, and the same once the family has said she is an adult.
    private static func ella(answered: Bool = false) -> FamilyProfile {
        var ella = FamilyProfile(name: "Ella")
        ella.stageIsGuessed = answered ? nil : true
        return ella
    }

    @Test func untilSomeoneSaysTheyMayBeAChild() throws {
        var vault = Vault.fresh
        vault.personTags = ["a": "Ella"]
        vault.joinPeople()
        let made = try #require(vault.profiles.people.first { $0.name == "Ella" })
        #expect(made.mayBeChild && !Self.ella(answered: true).mayBeChild)
        #expect(FamilyProfile(name: "Percy", stage: .child).mayBeChild)
    }

    @Test func noCalorieOrWeightFigureIsOffered() {
        let guessed = Self.ella()
        var known = guessed
        known.stageIsGuessed = nil
        var settings = TrackingSettings()
        // Chosen while nothing asked which they were.
        settings.set(PersonTracking(picks: [.variety, .calories], targets: [TrackPick.calories.rawValue: TrackTarget(kind: .atMost, amount: 1_900)]), for: known)
        #expect(settings.tracking(for: guessed).picks == [.variety] && settings.tracking(for: guessed).targets.isEmpty)
        #expect(settings.tracking(for: known).figures == [.calories], "Back once they are said to be an adult")
        settings.set(PersonTracking(picks: [.calories]), for: guessed)
        #expect(settings.tracking(for: known).figures.isEmpty)
        #expect(!HealthPlanSafety.isAdult(guessed, now: Self.now, calendar: Self.calendar))
        #expect(HealthPlanSafety.isAdult(known, now: Self.now, calendar: Self.calendar))
    }

    @Test func aRecipeShowsNoFigureForThem() {
        let guessed = Self.ella()
        var known = guessed, book = MealBook()
        known.stageIsGuessed = nil
        book.tracking.set(PersonTracking(picks: [.calories]), for: known)
        let pie = Recipe(title: "Fish pie", serves: 4, ingredients: ["400 g salmon", "800 g potatoes"].compactMap(IngredientParser.ingredient(from:)))
        #expect(RecipeFigures(for: pie, people: [known], in: book) != nil)
        #expect(RecipeFigures(for: pie, people: [guessed], in: book) == nil)
    }

    /// Health, food photos, fridge photos and the home's controls ask which they are before anything else.
    @Test func whatIsForAnAdultsOwnDeviceAsksFirst() {
        var vault = Vault.fresh
        let guessed = Self.ella()
        vault.profiles = ProfileBook(people: [guessed], owner: guessed.id)
        #expect(HealthNutrition.person(in: vault.profiles) == nil && FoodPhotos.person(in: vault.profiles) == nil)
        #expect(HealthNutrition.problem(in: vault.profiles)?.hasPrefix("Say whether Ella is an adult or a child") == true)
        #expect(FoodPhotos.problem(in: vault.profiles)?.hasPrefix("Say whether Ella is an adult or a child") == true)
        #expect(vault.fridgePhotosProblem?.contains("whether Ella is an adult or a child") == true)
        #expect(!vault.isAnAdultsPhone)
        #expect(HealthPlanSafety.adult(in: vault.profiles, now: Self.now, calendar: Self.calendar) == nil)
        // Saying so on their own device is the phone owner's to do, as changing it is.
        #expect(vault.ownerChange(making: guessed.id, .adult) == .asksOwner)
        vault.profiles.people[0].stageIsGuessed = nil
        #expect(HealthNutrition.person(in: vault.profiles)?.id == guessed.id && FoodPhotos.problem(in: vault.profiles) == nil)
        #expect(vault.fridgePhotosProblem == nil && vault.isAnAdultsPhone)
        #expect(vault.ownerChange(making: guessed.id, .adult) == .nothing)
    }

    /// Food whose age nobody knows isn't planned for them, as for a child.
    @Test func theirDinnerIsAsCarefulAsAChilds() {
        let guessed = Self.ella()
        #expect(MealBook().isForAChild([guessed.id], people: [guessed]))
        #expect(!MealBook().isForAChild([], people: [Self.ella(answered: true)]))
    }
}
