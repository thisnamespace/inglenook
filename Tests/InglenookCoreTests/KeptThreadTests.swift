import Foundation
import Testing
@testable import InglenookCore

/// Keeping Ask's conversation across a lock (Michael's decision, 24 Dec 2026). Names and dates are invented.
@Suite("Kept thread")
struct KeptThreadTests {
    static let touched = Date(timeIntervalSince1970: 1_798_000_000)

    static var calendarOn: AccessPolicy {
        var policy = AccessPolicy()
        policy.set(Grant(access: .readWrite), for: .calendar)
        return policy
    }

    static var conversation: Conversation {
        var conversation = Conversation()
        conversation.record(question: "What's on Saturday?", reply: "Swimming at 09:00 for Ella.", brain: .onDevice, policy: calendarOn)
        return conversation
    }

    static let waitingID = UUID()

    static var waiting: KeptPending {
        KeptPending(id: waitingID,
                    action: ProposedAction(tool: "calendar.create", arguments: ["title": "Swimming", "start": "2027-01-09T09:00"]),
                    summary: "Add Swimming, Sat 9 Jan 09:00", proposer: .onDeviceBrain, by: "Apple")
    }

    static var thread: KeptThread {
        KeptThread(touchedAt: touched, conversation: conversation,
                   exchanges: [KeptExchange(question: "What's on Saturday?", brain: .onDevice, reply: "Swimming at 09:00 for Ella.",
                                            proposed: [waitingID])],
                   sawOthers: false, pending: [waiting])
    }

    static func json(_ thread: KeptThread) throws -> [String: Any] {
        let data = try JSONEncoder().encode(thread)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    static func decoded(_ json: [String: Any]) throws -> KeptThread {
        try JSONDecoder().decode(KeptThread.self, from: JSONSerialization.data(withJSONObject: json))
    }

    /// A turn plain code answered says so after a lock, and one kept before that was written still opens.
    @Test func aTurnPlainCodeAnsweredKeepsItsBadge() throws {
        var plain = KeptExchange(question: "What's on this week?", brain: .onDevice, reply: "Nothing this week.")
        #expect(!String(decoding: try JSONEncoder().encode(plain), as: UTF8.self).contains("plainly"))
        plain.plainly = true
        let back = try JSONDecoder().decode(KeptExchange.self, from: JSONEncoder().encode(plain))
        #expect(back.plainly == true && back == plain)
        let older = try Self.decoded(Self.json(Self.thread))
        #expect(older.exchanges.first?.plainly == nil && older.exchanges.count == 1)
    }

    // MARK: How long

    @Test func eachChoiceLastsItsTimeAndNoLonger() {
        let hour: TimeInterval = 60 * 60
        let times: [(ConversationKeep, TimeInterval)] = [(.oneHour, hour), (.oneDay, 24 * hour), (.oneWeek, 7 * 24 * hour), (.thirtyDays, 30 * 24 * hour)]
        for (keep, seconds) in times {
            #expect(!keep.expired(touchedAt: Self.touched, now: Self.touched.addingTimeInterval(seconds - 1)))
            #expect(keep.expired(touchedAt: Self.touched, now: Self.touched.addingTimeInterval(seconds)))
        }
    }

    @Test func aDateWellInTheFutureIsNotTrusted() {
        #expect(ConversationKeep.oneDay.expired(touchedAt: Self.touched, now: Self.touched.addingTimeInterval(-2 * 60 * 60)))
        #expect(!ConversationKeep.oneDay.expired(touchedAt: Self.touched, now: Self.touched.addingTimeInterval(-60)))
    }

    @Test func untilLockKeepsNothingInTheVault() {
        // In memory it has no time to run out; in the vault it has no place at all.
        #expect(!ConversationKeep.untilLock.expired(touchedAt: Self.touched, now: Self.touched.addingTimeInterval(365 * 24 * 60 * 60)))
        #expect(Self.thread.isExpired(keep: .untilLock, now: Self.touched))
        #expect(!Self.thread.isExpired(keep: .oneDay, now: Self.touched.addingTimeInterval(60)))
        #expect(Self.thread.isExpired(keep: .oneDay, now: Self.touched.addingTimeInterval(24 * 60 * 60)))
    }

    @Test func aNewInstallKeepsForADay() {
        #expect(ConversationKeep.standard == .oneDay)
        #expect(AppSettings().keepConversations == .oneDay)
    }

    // MARK: In the vault

    @Test func savedInTheVaultAndReadBack() throws {
        var vault = Vault()
        vault.keptThread = Self.thread
        let back = try #require(try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault)).keptThread)
        #expect(back.touchedAt == Self.touched)
        #expect(back.conversation == Self.conversation)
        #expect(back.exchanges == Self.thread.exchanges)
        #expect(back.sawOthers == false)
        // An action is given a new id of its own when it is read, so the change is compared by its parts.
        #expect(back.pending.map(\.id) == [Self.waitingID])
        #expect(back.pending.first?.summary == "Add Swimming, Sat 9 Jan 09:00")
        #expect(back.pending.first?.action.tool == "calendar.create")
        #expect(back.pending.first?.action.arguments == Self.waiting.action.arguments)
        #expect(back.pending.first?.proposer == .onDeviceBrain)
        #expect(back.exchanges.first?.proposed == back.pending.map(\.id))
    }

    @Test func anOlderVaultOpensWithNoThreadAndTheStandardTime() throws {
        let data = try JSONEncoder().encode(Vault())
        var json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        json["keptThread"] = nil
        var app = try #require(json["app"] as? [String: Any])
        app["keepConversations"] = nil
        json["app"] = app
        let back = try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(back.keptThread == nil)
        #expect(back.app.keepConversations == .standard)
    }

    @Test func aTimeThisBuildCantReadKeepsNothing() throws {
        let data = try JSONEncoder().encode(AppSettings(lockAfter: .fiveMinutes, keepConversations: .oneWeek))
        var json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        json["keepConversations"] = "a century"
        let back = try JSONDecoder().decode(AppSettings.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(back.keepConversations == .untilLock)
        #expect(back.lockAfter == .fiveMinutes)
    }

    @Test func aCopyForAnotherDeviceLeavesTheThreadBehind() {
        var vault = Vault()
        vault.keptThread = Self.thread
        #expect(vault.forAnotherDevice().keptThread == nil)
    }

    // MARK: Put back as it was

    @Test func theConversationStillBelongsToItsBrainAndAccess() throws {
        let back = try Self.decoded(try Self.json(Self.thread))
        #expect(back.conversation.history(brain: .onDevice, policy: Self.calendarOn).count == 2)
        // Another brain, or a change of access, starts afresh: nothing kept reaches it.
        #expect(back.conversation.history(brain: .claude, policy: Self.calendarOn).isEmpty)
        #expect(back.conversation.history(brain: .onDevice, policy: AccessPolicy()).isEmpty)
    }

    @Test func aThreadThatSawSomeoneElsesWordsStillSaysSo() throws {
        var thread = Self.thread
        thread.sawOthers = true
        #expect(try Self.decoded(try Self.json(thread)).sawOthers)
        // A mark that can't be read is taken as set.
        var json = try Self.json(Self.thread)
        json["sawOthers"] = "no"
        #expect(try Self.decoded(json).sawOthers)
    }

    @Test func aChangeKeepsItsMarkForSomeoneElsesWords() throws {
        var action = ProposedAction(tool: "calendar.create", arguments: ["title": "Party"])
        action.fromOthers = true
        let kept = KeptPending(id: UUID(), action: action, summary: "Add Party", proposer: .cloudBrain)
        let back = try JSONDecoder().decode(KeptPending.self, from: JSONEncoder().encode(kept))
        #expect(back.fromOthers)
        #expect(back.restoredAction.fromOthers)
        #expect(ActionValidator.decide(back.restoredAction, policy: Self.calendarOn, from: back.proposer) == .needsConfirmation)
    }

    // MARK: Changes waiting for a tap

    @Test func aChangeWhoseSourceIsNowOffIsDropped() {
        #expect(Self.thread.pendingStillAllowed(by: Self.calendarOn).map(\.id) == [Self.waitingID])
        var readOnly = AccessPolicy()
        readOnly.set(Grant(access: .read), for: .calendar)
        #expect(Self.thread.pendingStillAllowed(by: readOnly).isEmpty)
        #expect(Self.thread.pendingStillAllowed(by: AccessPolicy()).isEmpty)
    }

    @Test func oneChangeThisBuildCantReadIsDroppedNotTheThread() throws {
        var thread = Self.thread
        let second = UUID()
        thread.pending.append(KeptPending(id: second, action: ProposedAction(tool: "reminders.create", arguments: ["title": "Bins"]),
                                          summary: "Add Bins", proposer: .skill))
        var json = try Self.json(thread)
        var pending = try #require(json["pending"] as? [[String: Any]])
        pending[0]["proposer"] = "someoneNew"
        json["pending"] = pending
        let back = try Self.decoded(json)
        #expect(back.pending.map(\.id) == [second])
        #expect(back.exchanges.count == 1)
        #expect(back.conversation == Self.conversation)
    }

    // MARK: What Settings says

    @Test func listedInWhatInglenookKnows() {
        #expect(Self.thread.listings == [
            "A conversation, 1 question, starting \u{201C}What's on Saturday?\u{201D}",
            "1 change waiting for your tap"
        ])
        #expect(KeptThread(touchedAt: Self.touched).isEmpty)
        #expect(KeptThread(touchedAt: Self.touched).listings.isEmpty)
        #expect(!KeptThread(touchedAt: Self.touched, pending: [Self.waiting]).isEmpty)
    }

    @Test func theChoicesAreNamedForSettings() {
        #expect(ConversationKeep.allCases.map(\.label) == ["Until Inglenook locks", "1 hour", "1 day", "1 week", "30 days", "For ever"])
        #expect(ConversationKeep.untilLock.seconds == nil)
        #expect(ConversationKeep.oneDay.footer.contains("for 1 day after its last message"))
        // One short line under the choice. The rest is behind How this works.
        for keep in ConversationKeep.allCases { #expect(keep.footer.count < 90, "\(keep)") }
        #expect(ConversationKeep.howItWorks.joined().contains("Past conversations"))
    }
}
