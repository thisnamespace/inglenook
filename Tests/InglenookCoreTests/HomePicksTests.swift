import Foundation
import Testing
@testable import InglenookCore

/// What matters most: up to three features, in the order picked, kept with what was chosen for Home.
@Suite("What matters most")
struct HomePicksTests {
    static func picking(_ places: FeaturePlace...) -> HomeLayout {
        var layout = HomeLayout.standard
        for place in places { layout.togglePick(place) }
        return layout
    }

    @Test func threeAtMostInTheOrderPicked() {
        #expect(Self.picking(.workouts, .meals, .bills, .gifts).picks == [.workouts, .meals, .bills])
        // A second tap takes one out, and the next goes last.
        #expect(Self.picking(.workouts, .meals, .workouts, .bills).picks == [.meals, .bills])
    }

    @Test func theyAreKeptAndListed() throws {
        let layout = Self.picking(.workouts, .meals)
        let back = try JSONDecoder().decode(HomeLayout.self, from: JSONEncoder().encode(layout))
        #expect(back == layout)
        #expect(layout.listings == ["What matters most: Home workouts, Meals"])
        // Kept by an older version, and by a newer one with a feature this one hasn't got.
        #expect(try JSONDecoder().decode(HomeLayout.self, from: Data(#"{"hidden":[],"pinned":[]}"#.utf8)).picks.isEmpty)
        #expect(try JSONDecoder().decode(HomeLayout.self, from: Data(#"{"first":["attic","meals"]}"#.utf8)).picks == [.meals])
    }

    @Test func resettingHomeKeepsThem() {
        var layout = Self.picking(.meals)
        layout.choose(.never, for: .part(.bills))
        #expect(layout.withoutChoices == Self.picking(.meals))
    }

    /// Nothing is said twice, and nothing that must be seen is ever taken out.
    @Test func aPickTakesThePlaceOfItsCard() {
        let layout = Self.picking(.shopping, .toDo)
        #expect(layout.isSaidByAPick(HomeCard(.part(.shopping), .canWait, reason: "There is something to buy.")))
        #expect(!layout.isSaidByAPick(HomeCard(.part(.bills), .due, reason: "One is due.")))
        #expect(!layout.isSaidByAPick(HomeCard(.part(.toDos), .due, when: .today, reason: "A change waits.", mustShow: true)))
    }
}
