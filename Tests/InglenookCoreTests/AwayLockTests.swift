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

    /// Looking again, and Carry on, go the way the first look does: only while Inglenook is open, and never past a spending
    /// limit without asking.
    @Test func lookingAgainAsksAsTheFirstLookDid() throws {
        let job = try OutsideClearingSourceTests.source("Shared/Model/AppModel+CollectionJob.swift")
        let may = try #require(OutsideClearingSourceTests.body(of: "func mayLookUp(", in: job))
        let locked = try #require(may.range(of: "guard state == .unlocked else")), asks = try #require(may.range(of: "try await agreeCost("))
        #expect(locked.lowerBound < asks.lowerBound && may.contains("job.isPaused = true"))
        let first = try #require(OutsideClearingSourceTests.body(of: "private func runCollectionJob(", in: job))
        #expect(first.contains("guard await mayLookUp("))
        let choices = try OutsideClearingSourceTests.source("Shared/Model/AppModel+CollectionChoices.swift")
        let again = try #require(OutsideClearingSourceTests.body(of: "func lookAgain(", in: choices))
        let agreed = try #require(again.range(of: "guard await self.mayLookUp(")), looks = try #require(again.range(of: "await self.findForJob("))
        #expect(agreed.lowerBound < looks.lowerBound)
    }

    // MARK: Locked, with no more than the work needs

    /// Which things may be looked up is worked out at the lock, and only their ids stay for it.
    @Test func aLockedJobKnowsWhichNamesMayGoAndNotWhy() {
        let badger = UUID(), kite = UUID(), school = UUID(), new = UUID()
        let items: [(id: CollectionItem.ID, name: String, code: ProductCode?)] = [
            (badger, "Bramble Badger", ProductCode("4021")), (kite, "Kite Shop", ProductCode("7700")), (school, "Ottilie's Schoolhouse", nil)
        ]
        // The number beside the kite shop is somebody's, and so is the name on the schoolhouse.
        let names = CollectionSearch.ClearNames(range: "Thimble Row", items) { !$0.contains("Ottilie") && !$0.contains("7700") }
        let matched: [(id: CollectionItem.ID, name: String, code: ProductCode?)] = [
            (badger, "Bramble Badger Family", ProductCode("4021")), (kite, "Kite Shop", ProductCode("7700")), (school, "Schoolhouse", nil), (new, "Village Pump", nil)
        ]
        let found = names.askable(matched)
        #expect(names.range == "Thimble Row")
        #expect(found.asked.map(\.id) == [badger, kite] && found.asked.map(\.name) == ["Bramble Badger Family", "Kite Shop"])
        #expect(found.asked.map(\.code) == ["4021", nil], "A number that stayed here still does")
        #expect(found.held == [school] && found.later == [new], "One found since waits for the person")
        #expect(!String(describing: names).contains("Ottilie"))
    }

    @Test func nothingReadIsHeldLongerThanItsWorkNeeds() throws {
        let costs = try OutsideClearingSourceTests.source("Shared/Model/AppModel+Costs.swift")
        #expect(costs.contains("from: mark.wordless, at: now") && costs.contains("mark.request = nil"))
        let reads = try OutsideClearingSourceTests.source("Shared/Model/AppModel+AwayReads.swift")
        let statements = try #require(OutsideClearingSourceTests.body(of: "func readStatements(", in: reads))
        #expect(statements.contains("finding(read.statements), total: files.count") && statements.contains("read.statements = []"))
    }
}
