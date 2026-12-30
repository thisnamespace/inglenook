import Foundation
@testable import InglenookCore
import Testing

/// What happens to what goes on, and to what is kept of it, once Inglenook has been left (Michael's decision, 30 Dec
/// 2026). Everything here is invented.
@Suite struct AwayLockTests {
    static let now = Date(timeIntervalSince1970: 1_798_700_000)

    // MARK: Left, with a lock that isn't due yet

    @Test func itLocksItselfWhenItsTimeIsUp() throws {
        #expect(LockDelay.oneMinute.locksItself(justUnlocked: false) == 60 && LockDelay.fiveMinutes.locksItself(justUnlocked: false) == 300)
        // iOS's passcode screen can look like leaving, so an unlock has a moment before "At once" means it.
        #expect(LockDelay.atOnce.locksItself(justUnlocked: true) == LockDelay.passcodeScreen)
        #expect(LockDelay.oneMinute.locksItself(justUnlocked: true) == 60)
        for delay in LockDelay.allCases { #expect(delay.mustLock(awayFor: delay.locksItself(justUnlocked: false))) }
        let model = try OutsideClearingSourceTests.source(OutsideClearingSourceTests.model)
        let left = try #require(OutsideClearingSourceTests.body(of: "func leftForeground()", in: model))
        let waits = try #require(OutsideClearingSourceTests.body(of: "private func lockWhenTimeIsUp()", in: model))
        let back = try #require(OutsideClearingSourceTests.body(of: "func cameToForeground()", in: model))
        #expect(left.contains("lockWhenTimeIsUp()") && waits.contains("self.lock()") && back.contains("locksLater?.cancel()"))
    }

    @Test func nothingIsChangedByItselfWithNobodyThere() throws {
        #expect(ActionDecision.run.waiting(ifAway: true) == .needsConfirmation && ActionDecision.runAndTell.waiting(ifAway: true) == .needsConfirmation)
        #expect(ActionDecision.denied("Off").waiting(ifAway: true) == .denied("Off"))
        for decision in [ActionDecision.run, .runAndTell, .needsConfirmation, .denied("Off")] { #expect(decision.waiting(ifAway: false) == decision) }
        let model = try OutsideClearingSourceTests.source(OutsideClearingSourceTests.model)
        #expect(model.contains("from: proposer).waiting(ifAway: isAway) {"))
    }

    @Test func whatIsUsedAtOnceWaitsOnHomeAndAScreenStillUpShowsItsOwn() {
        // A price check has no screen of its own: left, what it found needs Use.
        #expect(!AwayJob.isWaitedFor(stillOpen: true, screen: nil, isAway: true) && AwayJob.isWaitedFor(stillOpen: true, screen: nil, isAway: false))
        // A letter's sheet is as it was left, and nothing on it is added before a tap.
        #expect(AwayJob.isWaitedFor(stillOpen: true, screen: true, isAway: true))
        #expect(!AwayJob.isWaitedFor(stillOpen: true, screen: false, isAway: false))
        for screen in [Bool?.none, true, false] { #expect(!AwayJob.isWaitedFor(stillOpen: false, screen: screen, isAway: false)) }
    }
}
