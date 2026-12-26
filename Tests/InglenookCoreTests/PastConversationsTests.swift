import Foundation
@testable import InglenookCore
import Testing

/// Past conversations in Ask, and tidying them. Everything said is invented.
@Suite("Past conversations") struct PastConversationsTests {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    static let day: TimeInterval = 86_400

    static func thread(_ question: String, daysAgo: Double = 0, turns: Int = 1, done: [String] = [], reply: String = "Here you are.") -> KeptThread {
        let exchanges = (0..<turns).map { KeptExchange(question: $0 == 0 ? question : "And \($0)?", reply: reply, done: $0 == 0 ? done : []) }
        return KeptThread(touchedAt: now.addingTimeInterval(-daysAgo * day), exchanges: exchanges)
    }

    static func shelf(_ threads: [KeptThread], keep: ConversationKeep = .forever) -> ConversationShelf {
        var shelf = ConversationShelf()
        for thread in threads { shelf.add(thread, keep: keep, now: now) }
        return shelf
    }

    /// Quick questions, a fortnight old.
    static func quick(_ count: Int, from: Int = 0) -> [KeptThread] {
        (from..<from + count).map { thread("Question \($0)", daysAgo: 14) }
    }

    // MARK: On the list

    @Test func aConversationGoesOnTheListWithoutItsWaitingChanges() throws {
        var kept = Self.thread("What's on this week?", turns: 2)
        kept.pending = [KeptPending(id: UUID(), action: ProposedAction(tool: "reminders.create", arguments: ["title": "Milk"]), summary: "Add reminder: Milk", proposer: .onDeviceBrain)]
        kept.handedOver = ["[phone number 1]": "07700 900000"]
        let shelf = Self.shelf([kept])
        let past = try #require(shelf.listed.first)
        #expect(past.title == "What's on this week?")
        #expect(past.thread.exchanges.count == 2)
        #expect(past.thread.pending.isEmpty && past.thread.handedOver == nil)
        // Only waiting changes, and no turn: nothing to list.
        #expect(Self.shelf([KeptThread(touchedAt: Self.now)]).isEmpty)
    }

    @Test func openingOneAgainChangesItAndAddsNoOther() throws {
        var shelf = Self.shelf([Self.thread("First", daysAgo: 2), Self.thread("Second", daysAgo: 1)])
        #expect(shelf.listed.map(\.title) == ["Second", "First"])
        let first = try #require(shelf.listed.last)
        #expect(shelf.open(first.id, now: Self.now) == first.thread)
        #expect(shelf.listed.map(\.title) == ["Second"])
        shelf.add(Self.thread("First", turns: 3), keep: .forever, now: Self.now)
        #expect(shelf.listed.map(\.title) == ["First", "Second"])
        #expect(shelf.listed.first?.id == first.id && shelf.listed.first?.thread.exchanges.count == 3)
        #expect(shelf.openID == nil)
    }

    @Test func namesAreHeldAsLabelsAndFoundAsNames() throws {
        let mask = NameMask(labels: ["Child B": "Ella"])
        let shelf = Self.shelf([Self.thread("When does Ella swim?", reply: "Ella swims on Tuesday.").labelled(with: mask), Self.thread("Bins?")])
        let json = String(decoding: try JSONEncoder().encode(shelf.all[0].thread.exchanges), as: UTF8.self)
        #expect(!json.contains("Ella"))
        #expect(shelf.matching("ella TUESDAY").map(\.title) == ["When does Ella swim?"])
        #expect(shelf.matching("ella bins").isEmpty)
        #expect(shelf.matching(" ").count == 2)
    }

    // MARK: How long

    @Test func eachTimeDeletesWhatIsOlderAndForEverKeepsAll() {
        let threads = [Self.thread("Old", daysAgo: 400), Self.thread("Month", daysAgo: 20), Self.thread("Today")]
        #expect(Self.shelf(threads).listed.count == 3)
        #expect(Self.shelf(threads, keep: .thirtyDays).listed.map(\.title) == ["Today", "Month"])
        #expect(Self.shelf(threads, keep: .oneDay).listed.map(\.title) == ["Today"])
        #expect(Self.shelf(threads, keep: .untilLock).isEmpty)
        #expect(Self.shelf(threads).wouldGo(keeping: .oneWeek, now: Self.now) == 2)
        #expect(!ConversationKeep.forever.expired(touchedAt: Self.now, now: Self.now.addingTimeInterval(3650 * Self.day)))
        #expect(!Self.thread("Old", daysAgo: 400).isExpired(keep: .forever, now: Self.now))
    }

    @Test func aPinnedOneOutlastsItsTimeButNotUntilLock() throws {
        var shelf = Self.shelf([Self.thread("Boiler", daysAgo: 5), Self.thread("Tea", daysAgo: 5)])
        shelf.setPinned(true, try #require(shelf.matching("boiler").first?.id))
        shelf.purge(keep: .oneDay, now: Self.now)
        #expect(shelf.listed.map(\.title) == ["Boiler"])
        shelf.purge(keep: .untilLock, now: Self.now)
        #expect(shelf.isEmpty)
    }

    @Test func aDeletedOneWaitsThirtyDaysAndCanComeBack() throws {
        var shelf = Self.shelf([Self.thread("Bins")])
        let id = try #require(shelf.listed.first?.id)
        shelf.delete(id, now: Self.now)
        #expect(shelf.listed.isEmpty && shelf.recentlyDeleted.count == 1)
        #expect(shelf.open(id, now: Self.now) == nil)
        shelf.putBack(id, now: Self.now)
        #expect(shelf.listed.count == 1 && shelf.recentlyDeleted.isEmpty)
        shelf.delete(id, now: Self.now)
        shelf.purge(keep: .forever, now: Self.now.addingTimeInterval(29 * Self.day))
        #expect(shelf.recentlyDeleted.count == 1)
        shelf.purge(keep: .forever, now: Self.now.addingTimeInterval(30 * Self.day))
        #expect(shelf.isEmpty)
    }

    // MARK: Tidying

    @Test func onlyStaleOnesAreSuggestedAndNeverAPinnedOne() throws {
        let threads = Self.quick(3) + [Self.thread("Yesterday", daysAgo: 1), Self.thread("Long", daysAgo: 40, turns: 4),
                                       Self.thread("Added swimming", daysAgo: 40, done: ["Added event"]), Self.thread("Ages ago", daysAgo: 100, turns: 4)]
        var shelf = Self.shelf(threads)
        #expect(Set(shelf.suggestion(now: Self.now).map(\.title)) == ["Question 0", "Question 1", "Question 2", "Added swimming", "Ages ago"])
        shelf.setPinned(true, try #require(shelf.matching("ages").first?.id))
        #expect(shelf.suggestion(now: Self.now).count == 4)
        shelf.tidying.mode = .off
        #expect(shelf.suggestion(now: Self.now).isEmpty)
        #expect(Self.shelf(Self.quick(2)).suggestion(now: Self.now).isEmpty)
    }

    @Test func itAsksAtMostOnceAWeekAndNotNowTeachesNothing() {
        var shelf = Self.shelf(Self.quick(3))
        shelf.putOff(now: Self.now)
        #expect(shelf.suggestion(now: Self.now.addingTimeInterval(6 * Self.day)).isEmpty)
        #expect(shelf.suggestion(now: Self.now.addingTimeInterval(7 * Self.day)).count == 3)
        #expect(shelf.tidying.learned.isEmpty)
    }

    /// Agrees to clear away every one of `count` quick questions, a week after the last time.
    static func agree(_ shelf: inout ConversationShelf, to count: Int, from: Int, week: Int) {
        for thread in quick(count, from: from) { shelf.add(thread, keep: .forever, now: now) }
        let when = now.addingTimeInterval(Double(week) * 7 * day)
        let ids = shelf.suggestion(now: when).map(\.id)
        shelf.answer(suggested: ids, clearing: Set(ids), now: when)
    }

    @Test func itDoesNothingByItselfUntilItHasLearnedAndIsAllowedTo() {
        var shelf = ConversationShelf()
        shelf.tidying.mode = .learn
        // Many in one go is one answer, not a habit.
        Self.agree(&shelf, to: 8, from: 0, week: 0)
        #expect(!shelf.tidying.hasLearned(.quickQuestion))
        Self.agree(&shelf, to: 3, from: 10, week: 1)
        #expect(shelf.tidying.learned == [.quickQuestion])
        #expect(shelf.recentlyDeleted.count == 11)

        // Learned, but the kind not learned is left, and so is everything while the switch is at Ask me.
        for thread in Self.quick(1, from: 20) + [Self.thread("Ages ago", daysAgo: 100, turns: 4)] { shelf.add(thread, keep: .forever, now: Self.now) }
        let later = Self.now.addingTimeInterval(14 * Self.day)
        shelf.tidying.mode = .askMe
        #expect(shelf.tidyByItself(now: later).isEmpty)
        shelf.tidying.mode = .learn
        #expect(shelf.tidyByItself(now: later).count == 1)
        #expect(shelf.listed.map(\.title) == ["Ages ago"])
        #expect(shelf.recentlyDeleted.first { $0.tidiedAs == .quickQuestion } != nil)
    }

    @Test func puttingOneBackOrKeepingOneMakesItAskAgain() throws {
        var shelf = ConversationShelf()
        shelf.tidying.mode = .learn
        Self.agree(&shelf, to: 4, from: 0, week: 0)
        Self.agree(&shelf, to: 4, from: 10, week: 1)
        #expect(shelf.tidying.hasLearned(.quickQuestion))
        shelf.add(Self.thread("Wifi code for Gran", daysAgo: 14), keep: .forever, now: Self.now)
        let later = Self.now.addingTimeInterval(14 * Self.day)
        let gone = try #require(shelf.tidyByItself(now: later).first)
        shelf.putBack(gone, now: later)
        #expect(!shelf.tidying.hasLearned(.quickQuestion))
        // And that one is never taken or suggested again.
        #expect(shelf.tidyByItself(now: later.addingTimeInterval(100 * Self.day)).isEmpty)
        #expect(shelf.suggestion(now: later.addingTimeInterval(100 * Self.day)).isEmpty)

        var other = Self.shelf(Self.quick(3))
        let ids = other.suggestion(now: Self.now).map(\.id)
        other.answer(suggested: ids, clearing: Set(ids.dropFirst()), now: Self.now)
        #expect(other.listed.map(\.id) == [ids[0]])
        #expect(!other.tidying.hasLearned(.quickQuestion))
    }

    // MARK: In the vault

    @Test func itIsKeptAndAnOlderVaultOpensAndACopyLeavesItOut() throws {
        var vault = Vault.fresh
        vault.conversations = Self.shelf([Self.thread("Bins", daysAgo: 3)])
        vault.conversations.tidying.mode = .learn
        #expect(try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault)).conversations == vault.conversations)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(vault)) as? [String: Any])
        json["conversations"] = nil
        #expect(try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: json)).conversations == ConversationShelf())
        #expect(vault.forAnotherDevice().conversations.isEmpty)
        #expect(vault.restoring(Vault.fresh).conversations == vault.conversations)
        vault.conversations.clear()
        #expect(vault.conversations.isEmpty && vault.conversations.tidying.mode == .learn)
    }

    @Test func aModeThisBuildCannotReadOnlyAsks() throws {
        #expect(try JSONDecoder().decode(ConversationTidying.self, from: Data(#"{"mode":"always"}"#.utf8)).mode == .askMe)
        #expect(ConversationTidying().mode == .askMe)
    }
}
