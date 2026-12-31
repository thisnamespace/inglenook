import Foundation
@testable import InglenookCore
import Testing

/// Home never rests past its own end, and the bars at the top of Family are one height.
@Suite("Bars and pages that settle") struct BarsThatSettleTests {
    /// An iPhone: a header of 116 points, a foot of 0 (the bar is under the page, not over it), 720 points in all.
    private static func standing(_ offset: Double, page: Double, top: Double = 116, bottom: Double = 0) -> PageStanding {
        PageStanding.of(offset: offset, page: page, top: top, bottom: bottom, screen: 720)
    }

    @Test func aTallPageStandsAnywhereDownToItsEnd() {
        for offset in [-116.0, 0, 500, 880, 880.6] { #expect(Self.standing(offset, page: 1_600) == .onIt, "\(offset)") }
        #expect(Self.standing(884, page: 1_600) == .pastItsEnd)
        // Something over the foot, such as Undo, lets it go that much further.
        #expect(Self.standing(940, page: 1_600, bottom: 64) == .onIt)
        #expect(Self.standing(950, page: 1_600, bottom: 64) == .pastItsEnd)
    }

    @Test func aPageThatFitsBelongsAtItsTop() {
        #expect(Self.standing(-116, page: 400) == .onIt)
        #expect(Self.standing(0, page: 400) == .pastAShortPage)
        #expect(Self.standing(880, page: 400) == .pastAShortPage)
        // A little too tall to fit under the header: there is an end to go to.
        #expect(Self.standing(0, page: 650) == .pastItsEnd)
    }

    /// Pulled down to refresh it stands above its top, with the spinner's room counted at the top or not.
    @Test func aPullToRefreshIsLeftAlone() {
        for page in [400.0, 1_600] {
            #expect(Self.standing(-240, page: page) == .onIt)
            #expect(Self.standing(-176, page: page) == .onIt)
            #expect(Self.standing(-176, page: page, top: 176) == .onIt)
        }
    }

    @Test func itIsNeverMovedUnderAFingerNorAskedTwice() {
        var back = PageReturn()
        let whileMoving = back.goesBack(from: nil), onIt = back.goesBack(from: .onIt)
        #expect(!whileMoving && !onIt)
        let first = back.goesBack(from: .pastItsEnd), stillMoving = back.goesBack(from: nil), again = back.goesBack(from: .pastItsEnd)
        #expect(first && !stillMoving && !again, "A page that won't move is asked over and over.")
        // Back where it belongs, or moved by a finger: the next time is a new one.
        _ = back.goesBack(from: .onIt)
        let next = back.goesBack(from: .pastAShortPage)
        back.touched()
        let afterAFinger = back.goesBack(from: .pastAShortPage)
        #expect(next && afterAFinger)
    }

    /// Left and come back to, Home is where it was: its top, its end or between, and at its top once all of it fits.
    @Test func homeIsPutBackWhereItWasLeft() {
        func through(_ offset: Double, page: Double = 1_600, bottom: Double = 0) -> Double {
            PagePlace.through(offset: offset, page: page, top: 116, bottom: bottom, screen: 720)
        }
        #expect(through(-116) == 0 && through(880) == 1)
        #expect(abs(through(382) - 0.5) < 0.001)
        // Pulled past either end it is still that end.
        #expect(through(-240) == 0 && through(950) == 1)
        #expect(through(0, page: 400) == 0)
    }

    /// Asked of the reader once, and not through a position that is held: Home would then stay at its end as it grew.
    @Test func homeIsBroughtBackOnceAndNotHeldThere() throws {
        let home = try OutsideClearingSourceTests.source("Shared/Views/HomeDayView.swift")
        #expect(home.contains("PageStanding.of(") && home.contains("goesBack(from:"))
        #expect(!home.contains("ScrollPosition("))
    }

    /// To do is one page: Home shows Family's own, and only Home's tab starts Home again.
    @Test func homeHasNoPagesOfItsOwnForWhatFamilyHas() throws {
        let stage = try OutsideClearingSourceTests.source("Shared/Views/ConversationStageViews.swift")
        #expect(stage.contains("StageWaitingAbove { ToDoView() }") && !stage.contains("struct StageToDoList"))
        let home = try OutsideClearingSourceTests.source("Shared/Views/ConversationHome.swift")
        #expect(home.components(separatedBy: "door.startAgain()").count == 2)
    }

    /// A large title over a search that is always in view has two heights, and iOS goes between them. And a page pushed as
    /// Family appears takes its title's size from a page that hasn't settled its own, unless it is told.
    @Test func familysTitleHasOneSizeAndItsPagesKeepTheirs() throws {
        let family = try OutsideClearingSourceTests.source("Shared/Views/FamilyTabView.swift")
        #expect(!family.contains("TitleDisplayMode(.large)") && family.contains(".navigationBarTitleDisplayMode(.inline)"))
        for file in ["FamilyTabView", "SettingsFront"] {
            #expect(try OutsideClearingSourceTests.source("Shared/Views/\(file).swift").contains(".environment(\\.pushesLargeTitles, true)"), "\(file)")
        }
        for file in ["GroceryViews", "MealWeekViews", "HouseViews", "MoneyView", "HealthHomeView", "StoriesViews", "TidyUpView"] {
            #expect(try OutsideClearingSourceTests.source("Shared/Views/\(file).swift").contains(".pushedTitle("), "\(file)")
        }
    }
}
