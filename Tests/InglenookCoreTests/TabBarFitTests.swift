import Testing
@testable import InglenookCore

@Suite struct TabBarFitTests {
    @Test func aNarrowIPadHasItsTabsAtTheFoot() {
        // An iPad mini and an 11-inch iPad held upright, then a 13-inch one.
        #expect(TabBarFit.goesAtTheFoot(width: 744, text: .usual))
        #expect(TabBarFit.goesAtTheFoot(width: 834, text: .usual))
        #expect(!TabBarFit.goesAtTheFoot(width: 1032, text: .usual))
    }

    @Test func largerTextNeedsMoreRoom() {
        #expect(TabBarFit.goesAtTheFoot(width: 1032, text: .large))
        #expect(!TabBarFit.goesAtTheFoot(width: 1133, text: .large))
        #expect(TabBarFit.goesAtTheFoot(width: 1376, text: .accessibility))
    }

    @Test func aWidthNotYetKnownIsLeftToIOS() {
        for text in TabBarFit.Text.allCases { #expect(!TabBarFit.goesAtTheFoot(width: 0, text: text)) }
    }
}
