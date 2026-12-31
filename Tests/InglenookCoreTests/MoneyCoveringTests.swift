import Testing
@testable import InglenookCore

/// A screen with amounts of its own, as money locks and opens.
@Suite("Money covering")
struct MoneyCoveringTests {
    @Test func aStatementIsCoveredTheMomentMoneyLocks() {
        var covering = MoneyCovering()
        covering.seen(locked: false)
        #expect(!covering.covers(locked: false))
        #expect(covering.covers(locked: true))
        // Open again, it is as it was.
        #expect(!covering.covers(locked: false))
    }

    @Test func aScreenThatComesUpWithMoneyLockedIsCoveredBeforeItIsSeen() {
        #expect(MoneyCovering().covers(locked: true))
    }

    @Test func aBillCanBeAddedWhileMoneyIsLocked() {
        var covering = MoneyCovering(fromTheStart: false)
        covering.seen(locked: true)
        #expect(!covering.covers(locked: true))
        covering.seen(locked: false)
        #expect(covering.covers(locked: true))
    }

    @Test func noAmountFadesAwayAsMoneyLocks() {
        #expect(!MoneyCovering.animates(toLocked: true))
        #expect(MoneyCovering.animates(toLocked: false))
    }
}
