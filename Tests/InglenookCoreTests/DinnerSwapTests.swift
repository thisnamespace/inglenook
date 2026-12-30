import Foundation
import Testing
@testable import InglenookCore

/// Swap on tonight's dinner. Names, dates and dishes are invented.
@Suite("Swapping tonight's dinner")
struct DinnerSwapTests {
    private typealias Eat = WhatToEatTests
    private var planned: MealBook {
        var book = MealBook(recipes: [Eat.pie, Eat.pasta, Eat.chilli])
        Eat.had(Eat.pie, Eat.today, &book)
        return book
    }

    @Test func oneTapPutsAnotherInItsPlaceAndUndoPutsItBack() throws {
        let before = planned
        var book = before
        let old = try #require(book.swappableDinner(on: Eat.today))
        let idea = try #require(Eat.choices(book.without(old), passed: book.picks(of: old)).first)
        #expect(idea.dish.title != "Leek pie")
        let made1 = book.swapDinner(for: idea)
        let swap = try #require(made1)
        #expect(swap.old == "Leek pie" && swap.new == idea.dish.title)
        #expect(book.plan.meal(on: Eat.today, at: .dinner)?.dishes.map(\.title) == [idea.dish.title])
        book.takeBack(swap)
        #expect(book.plan == before.plan)
    }

    @Test func undoLeavesWhatWasPlannedSince() throws {
        var book = planned
        let old = try #require(book.swappableDinner(on: Eat.today))
        // With it still on the plan everyone has a dinner, so there is nobody to choose for.
        #expect(Eat.choices(book).isEmpty)
        let idea = try #require(Eat.choices(book.without(old)).first { $0.dish.title != "Leek pie" })
        let made2 = book.swapDinner(for: idea)
        let swap = try #require(made2)
        Eat.had(Eat.satay, "2027-01-14", &book)
        book.takeBack(swap)
        #expect(book.plan.meal(on: Eat.today, at: .dinner)?.dishes.map(\.title) == ["Leek pie"])
        #expect(book.plan.meal(on: "2027-01-14", at: .dinner)?.dishes.count == 1)
    }

    @Test func notWhereSomeHaveSomethingElseOrALaterMealNeedsIt() throws {
        var two = planned
        Eat.had(Eat.pasta, Eat.today, &two)
        #expect(two.swappableDinner(on: Eat.today) == nil)
        var used = planned
        let pie = try #require(used.swappableDinner(on: Eat.today))
        used.plan.add(Dish(title: "Leek pie again", eaters: [Eat.sam.id], leftoverOf: pie.id), on: "2027-01-12", at: .lunch)
        #expect(used.swappableDinner(on: Eat.today) == nil)
        #expect(used.homeDinner(on: Eat.today, people: [Eat.sam], isMorning: true)?.canSwap == false)
        #expect(MealBook().homeDinner(on: Eat.today, people: [], isMorning: true) == nil)
    }
}
