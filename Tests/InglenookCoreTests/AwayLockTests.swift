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

    // MARK: How long a question's words stay

    @Test func aQuestionStaysNoLongerThanConversationsDo() {
        func isKept(_ keep: ConversationKeep, after seconds: TimeInterval) -> [AwayKind] {
            var vault = Vault()
            vault.policy.set(Grant(access: .read), for: .meals)
            vault.app.keepConversations = keep
            vault.away.put(AwayResult(kind: .question, name: "What could we cook?", startedAt: Self.now, stop: .closed, again: .question("What could we cook?")))
            vault.away.put(AwayResult(kind: .prices, name: "Shop prices", startedAt: Self.now, sources: [.meals]))
            vault.settleAway(now: Self.now.addingTimeInterval(seconds))
            return vault.away.results.map(\.kind)
        }
        #expect(isKept(.oneHour, after: 3_599) == [.question, .prices] && isKept(.oneHour, after: 3_600) == [.prices])
        #expect(isKept(.oneDay, after: 86_400) == [.prices] && isKept(.untilLock, after: 1) == [.prices])
        // Three days is the most there is, however long conversations are kept.
        for keep in [ConversationKeep.oneWeek, .thirtyDays, .forever] {
            #expect(isKept(keep, after: 2 * 86_400) == [.question, .prices] && isKept(keep, after: 3 * 86_400).isEmpty)
        }
    }

    // MARK: In the Sent log, and counted, however it ends

    private static func locked() -> Vault {
        var vault = Vault()
        for id in [ConnectorID.webSearch, .productPictures] { vault.policy.set(Grant(access: .read), for: id) }
        vault.setBrainKey("sk-test-claude", for: .claude)
        vault.webSearch.count(2, on: now)
        let spending = AwaySpending(BrainSettings(kind: .claude), for: .collections, guess: CostEstimate.collection(things: 12, upTo: 3), countsSearches: true)
        // Another that costs nothing of this person's: Apple's own model.
        let free = AwaySpending(.onDevice, for: .questions, guess: CostEstimate.question(characters: 40))
        let asking = [AwayAsking(host: "api.anthropic.com", purpose: CollectionSearch.purpose, source: .webSearch),
                      AwayAsking(host: "thimblerow.example", purpose: "Product pages and pictures", source: .productPictures)]
        vault.away.carried = vault.holdForAway([spending, free], asking: asking, now: now)
        return vault
    }

    @Test func aLockWritesDownWhoMayStillBeAsked() throws {
        let vault = Self.locked(), carried = try #require(vault.away.carried)
        #expect(vault.ledger.map(\.host) == ["api.anthropic.com", "thimblerow.example"] && carried.lines == vault.ledger.map(\.id))
        #expect(vault.ledger.allSatisfy { SendLog.outcomeText($0) == "Carried on while locked. How many isn't known yet" })
        #expect(carried.held.count == 1 && carried.held.first?.use.isEstimate == true)
        // 3 for the range and for each of the 2 batches.
        #expect(carried.held.first?.searches == 9)
        #expect(vault.costs.uses.isEmpty && vault.webSearch.searchesToday == 2, "Nothing is counted until it is known to have gone")
        let back = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
        #expect(back.away == vault.away && back.ledger == vault.ledger)
        var quiet = Vault()
        let none = quiet.holdForAway([], asking: [], now: Self.now)
        #expect(none == nil && quiet.ledger.isEmpty)
    }

    @Test func thePiecesTakeItsPlace() {
        var vault = Self.locked()
        let line = EgressRecord(date: Self.now, host: "api.anthropic.com", purpose: CollectionSearch.purpose, sources: [.webSearch], bytesSent: 40, outcome: .sending)
        _ = vault.takeInAway([.sent(line), .ended(line.id, outcome: .answered, bytes: nil, searches: nil), .searched(1, at: Self.now)], now: Self.now)
        #expect(vault.ledger.map(\.id) == [line.id] && vault.ledger.first?.outcome == .answered)
        #expect(vault.webSearch.searchesToday == 3 && vault.costs.uses.isEmpty && vault.away.carried == nil)
    }

    @Test func closedFirstItSaysSoAndTheMostStaysCounted() {
        var vault = Self.locked()
        _ = vault.takeInAway([], wasClosed: true, now: Self.now)
        #expect(vault.ledger.count == 2 && vault.ledger.allSatisfy { SendLog.outcomeText($0).contains("Inglenook was closed first") })
        #expect(vault.costs.uses.count == 1 && vault.costs.uses.first?.what == .collections && vault.webSearch.searchesToday == 11)
        // Once, however often it is unlocked.
        _ = vault.takeInAway([], wasClosed: true, now: Self.now)
        #expect(vault.costs.uses.count == 1 && vault.webSearch.searchesToday == 11 && vault.away.isEmpty)
    }

    /// The last of a full log isn't pushed out by lines that go again.
    @Test func noOlderLineGoesToMakeRoom() {
        var vault = Vault()
        for index in 0..<Vault.maxLedgerRecords { vault.record(EgressRecord(date: Self.now, host: "api.example.invalid", purpose: "\(index)", sources: [], bytesSent: 1)) }
        let before = vault.ledger
        vault.away.carried = vault.holdForAway([], asking: [AwayAsking(host: "thimblerow.example", purpose: "Pages", source: .productPictures)], now: Self.now)
        _ = vault.takeInAway([], now: Self.now)
        #expect(vault.ledger == before)
    }

    @Test func theAppHoldsItBeforeTheVaultIsSaved() throws {
        let away = try OutsideClearingSourceTests.source("Shared/Model/AppModel+Away.swift")
        let packs = try #require(OutsideClearingSourceTests.body(of: "func packAway()", in: away))
        let settles = try #require(packs.range(of: "lockCollectionJob()")), holds = try #require(packs.range(of: "holdForAway("))
        #expect(settles.lowerBound < holds.lowerBound && away.contains("wasClosed = !awayWork.hasPieces"))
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
