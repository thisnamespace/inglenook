@testable import InglenookCore
import Testing

@Suite("Reads that run beside each other") struct ReadOrderTests {
    @Test func eachIsHeldInTurn() {
        var order = ReadOrder()
        let first = order.begin()
        let isFirstHeld = order.holds(first)
        let second = order.begin()
        let isSecondHeld = order.holds(second)
        #expect(isFirstHeld && isSecondHeld)
    }

    @Test func anOlderOneThatEndsLastIsLeftOut() {
        var order = ReadOrder()
        let older = order.begin(), newer = order.begin()
        let isNewerHeld = order.holds(newer)
        let isOlderHeld = order.holds(older)
        #expect(isNewerHeld && !isOlderHeld)
    }

    @Test func anOlderOneThatEndsFirstIsHeldUntilTheNewer() {
        var order = ReadOrder()
        let older = order.begin(), newer = order.begin()
        let isOlderHeld = order.holds(older)
        let isNewerHeld = order.holds(newer)
        #expect(isOlderHeld && isNewerHeld)
    }
}
