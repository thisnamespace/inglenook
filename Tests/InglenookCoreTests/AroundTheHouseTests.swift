import Foundation
import Testing
@testable import InglenookCore

/// Today's "Around the house". Invented family: Percy, Sam and Ella.
@Suite("Around the house")
struct AroundTheHouseTests {
    var london: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    let now = ISO8601DateFormatter().date(from: "2026-12-26T10:00:00Z")!

    func house(_ state: AroundTheHouse.State) -> AroundTheHouse {
        AroundTheHouse(state, now: now, calendar: london)
    }

    @Test func aNewFamilySeesOnlyMore() {
        let fresh = house(.init())
        #expect(fresh.rows.isEmpty)
        // More opens every feature, one line each.
        #expect(fresh.more == HouseFeature.allCases)
        #expect(HouseFeature.allCases.allSatisfy { !$0.line.isEmpty })
    }

    @Test func aRowShowsOnceItsFeatureIsOnOrHasSomething() {
        let state = AroundTheHouse.State(mealsPlanned: true, tonight: "Cottage pie", shoppingItems: 3, shoppingToBuy: 2,
                                         starsOn: true, collections: 2)
        let shown = house(state)
        #expect(shown.rows.map(\.feature) == [.meals, .shopping, .chores, .collections])
        #expect(shown.more == [.bills, .money, .daysOut, .gifts])
        #expect(shown.rows.first { $0.feature == .meals }?.value == "Cottage pie")
        #expect(shown.rows.first { $0.feature == .shopping }?.value == "2 to buy")
        #expect(shown.rows.first { $0.feature == .collections }?.value == "2")

        // Recipes alone show Meals; an outside list alone shows the shopping list; days out on, or
        // one already had, show Days out.
        #expect(AroundTheHouse.shows(.meals, in: .init(recipes: 1)))
        #expect(AroundTheHouse.shows(.shopping, in: .init(outsideLists: 1)))
        #expect(AroundTheHouse.shows(.daysOut, in: .init(daysOutOn: true)))
        #expect(AroundTheHouse.shows(.daysOut, in: .init(outings: 1)))
        #expect(!AroundTheHouse.shows(.chores, in: .init()))
    }

    @Test func everythingShownLeavesMoreWithEverything() {
        let state = AroundTheHouse.State(mealsPlanned: true, shoppingItems: 1, bills: 1, starsOn: true, daysOutOn: true,
                                         collections: 1, hasGiftIdeas: true, hasMoney: true)
        let all = house(state)
        #expect(all.rows.map(\.feature) == HouseFeature.allCases)
        #expect(all.more == HouseFeature.allCases)
        #expect(all.rows.first { $0.feature == .shopping }?.value == "All bought")
    }

    @Test func giftIdeasNeverSayAnything() {
        let state = AroundTheHouse.State(hasGiftIdeas: true)
        let row = house(state).rows.first { $0.feature == .gifts }
        #expect(row != nil)
        #expect(row?.value == nil)
        #expect(HouseFeature.gifts.title == "Gift ideas")
    }

    @Test func moneyShowsOnceSomethingIsKeptAndNeverSaysAnything() {
        #expect(!AroundTheHouse.shows(.money, in: .init()) && !AroundTheHouse.shows(.money, in: .init(bills: 3)))
        let row = house(.init(hasMoney: true)).rows.first
        #expect(row?.feature == .money && row?.value == nil)
    }

    @Test func aBillSaysItsNameAndWhenButNoAmount() {
        let day: TimeInterval = 86_400
        func value(_ due: Date) -> String? {
            house(.init(bills: 1, nextBill: .init(title: "Council tax", due: due))).rows.first?.value
        }
        #expect(value(now.addingTimeInterval(2 * day)) == "Council tax, 2 days")
        #expect(value(now.addingTimeInterval(day)) == "Council tax, tomorrow")
        #expect(value(now) == "Council tax, today")
        #expect(value(now.addingTimeInterval(-3 * day)) == "Council tax, overdue")
        // The state has nowhere to hold an amount, and the words carry none.
        #expect(value(now)?.contains("£") == false)
    }
}
