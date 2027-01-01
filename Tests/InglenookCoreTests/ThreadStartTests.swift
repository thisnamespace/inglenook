import Foundation
@testable import InglenookCore
import Testing

/// Which conversation a question goes in, and splitting an old long one (Michael, 30 Dec 2026). Everything said is invented.
@Suite("Starting a conversation") struct ThreadStartTests {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }()

    static func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: 3, day: day, hour: hour, minute: minute))!
    }

    static func decide(_ way: ThreadWay, _ last: Date?, _ now: Date) -> ThreadStart {
        .decide(way, last: last, now: now, calendar: calendar)
    }

    // MARK: Which conversation

    @Test func talkAndWhatIsHandedOverStartANewOneAfterFiveMinutes() {
        for way in [ThreadWay.talk, .handedOver] {
            #expect(Self.decide(way, Self.at(9, 10), Self.at(9, 10, 4)) == .carryOn)
            #expect(Self.decide(way, Self.at(9, 10), Self.at(9, 10, 5)) == .startNew)
            #expect(Self.decide(way, Self.at(9, 10), Self.at(9, 11)) == .startNew)
            // Two minutes over midnight still follows on.
            #expect(Self.decide(way, Self.at(9, 23, 59), Self.at(10, 0, 1)) == .carryOn)
            // A clock put back an hour can't tell, so it starts afresh.
            #expect(Self.decide(way, Self.at(9, 11), Self.at(9, 10)) == .startNew)
        }
    }

    @Test func aReplyCarriesOnToday() {
        #expect(Self.decide(.reply, Self.at(9, 8), Self.at(9, 22)) == .carryOn)
        // Over midnight, for three hours.
        #expect(Self.decide(.reply, Self.at(9, 23), Self.at(10, 1, 59)) == .carryOn)
        #expect(Self.decide(.reply, Self.at(9, 23), Self.at(10, 2)) == .startNewAndSaySo)
        #expect(Self.decide(.reply, Self.at(9, 20), Self.at(10, 8)) == .startNewAndSaySo)
        #expect(Self.decide(.reply, Self.at(1, 8), Self.at(9, 8)) == .startNewAndSaySo)
    }

    @Test func anEmptyConversationIsAlreadyNew() {
        for way in ThreadWay.allCases { #expect(Self.decide(way, nil, Self.at(9, 8)) == .carryOn) }
    }

    /// The first thing said decides, and what follows stays with it however long the pause.
    @Test func aSpokenConversationWithLongPausesIsOne() {
        #expect(ThreadWay.spoken(turn: 1, begunBy: .talk) == .talk)
        #expect(ThreadWay.spoken(turn: 1, begunBy: .reply) == .reply)
        let second = ThreadWay.spoken(turn: 2, begunBy: .talk)
        #expect(Self.decide(second, Self.at(9, 23, 50), Self.at(10, 4)) == .carryOn)
    }

    // MARK: Lock and unlock, and how long it is kept

    @Test func whatIsKeptAcrossALockStillKnowsWhenItWasLastUsed() throws {
        let kept = KeptThread(touchedAt: Self.at(9, 9), exchanges: [KeptExchange(question: "Bins?", reply: "Tuesday.", at: Self.at(9, 9))])
        let back = try JSONDecoder().decode(KeptThread.self, from: JSONEncoder().encode(kept))
        #expect(back.exchanges.first?.at == Self.at(9, 9))
        // Talk after the unlock starts a new one, and a reply that evening doesn't.
        #expect(Self.decide(.talk, back.touchedAt, Self.at(9, 18)) == .startNew)
        #expect(Self.decide(.reply, back.touchedAt, Self.at(9, 18)) == .carryOn)
    }

    @Test func theOldOneIsKeptAsLongAsWasChosenAndNoBrainIsSentIt() throws {
        var old = Conversation()
        old.record(question: "Bins?", reply: "Tuesday.", brain: .claude, policy: AccessPolicy())
        let thread = KeptThread(touchedAt: Self.at(9, 9), conversation: old, exchanges: [KeptExchange(question: "Bins?", reply: "Tuesday.")])
        var shelf = ConversationShelf()
        shelf.add(thread, keep: .oneDay, now: Self.at(9, 18))
        #expect(shelf.listed.map(\.title) == ["Bins?"])
        // The new one starts with nothing to send.
        #expect(Conversation().history(brain: .claude, policy: AccessPolicy()).isEmpty)
        // Opened again, it has its own turns back.
        let id = try #require(shelf.listed.first?.id)
        var opened = shelf
        let again = opened.open(id, now: Self.at(9, 19))
        #expect(again?.conversation.history(brain: .claude, policy: AccessPolicy()).count == 2)
        shelf.purge(keep: .oneDay, now: Self.at(10, 9))
        #expect(shelf.isEmpty)
        // Until Inglenook locks keeps none at all.
        var none = ConversationShelf()
        none.add(thread, keep: .untilLock, now: Self.at(9, 18))
        #expect(none.isEmpty)
    }

    /// An older vault opens, with turns that have no time of their own.
    @Test func aTurnKeptBeforeTurnsHadATimeStillOpens() throws {
        let data = try JSONEncoder().encode(KeptExchange(question: "Bins?", reply: "Tuesday.", at: Self.at(9, 9)))
        var json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        json["at"] = nil
        let back = try JSONDecoder().decode(KeptExchange.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(back.at == nil && back.question == "Bins?")
        var shelf = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(ConversationShelf())) as? [String: Any])
        shelf["splitAsked"] = nil
        let older = try JSONDecoder().decode(ConversationShelf.self, from: JSONSerialization.data(withJSONObject: shelf))
        #expect(!older.splitAsked && older.picksUp)
    }

    // MARK: A title of its own

    @Test(arguments: [
        ("What's on this week?", "What's on this week?"),
        ("Can you fix my calendar? There's lots of clashes and duplicate calendars.", "Fix my calendar"),
        ("please add the vet on Saturday at 10", "Add the vet on Saturday at 10"),
        ("Bins?", "Bins?"),
        ("", ""),
        ("which cordless hoover would be the best one for a house with a big dog", "Which cordless hoover would be the best one for\u{2026}")
    ])
    func aTitleIsShortAndItsOwn(question: String, title: String) {
        #expect(ConversationTitle.of(question) == title)
        #expect(ConversationTitle.of(question).count <= ConversationTitle.most + 1)
    }

    // MARK: Splitting the old long one

    static let claude = BrainSettings(kind: .claude)
    static var host: String { claude.hosts.first ?? "" }

    static func sent(_ date: Date, _ purpose: String = "Question", outcome: SendOutcome = .answered) -> EgressRecord {
        EgressRecord(date: date, host: host, purpose: purpose, sources: [], bytesSent: 10, outcome: outcome)
    }

    static func asked(_ question: String, cloud: Bool = true) -> KeptExchange {
        KeptExchange(question: question, brain: claude, reply: "About \(question)", sentTo: cloud ? host : nil)
    }

    /// Three days in one thread, with a turn the device answered itself in the middle.
    static var long: KeptThread {
        var said = Conversation()
        for word in ["paint", "rollers", "bins", "cake", "candles"] {
            said.record(question: word, reply: "About \(word)", brain: .claude, policy: AccessPolicy())
        }
        return KeptThread(touchedAt: at(5, 9, 10), conversation: said,
                          exchanges: [asked("paint"), asked("rollers"), asked("what's on", cloud: false), asked("bins"), asked("cake"), asked("candles")])
    }

    /// The Sent log, newest first, with one that failed and one from another feature.
    static let sends = [sent(at(5, 9, 9)), sent(at(5, 9)), sent(at(4, 12), outcome: .failed), sent(at(4, 11), "Price check"),
                        sent(at(3, 20)), sent(at(1, 10, 4)), sent(at(1, 10))]

    @Test func aLongThreadIsSplitWhereThreeHoursPassed() throws {
        #expect(ThreadSplit.count(Self.long, sends: Self.sends) == 3)
        let parts = ThreadSplit.parts(of: Self.long, sends: Self.sends)
        // The one with no time of its own goes with the one after it.
        #expect(parts.map { $0.exchanges.map(\.question) } == [["paint", "rollers"], ["what's on", "bins"], ["cake", "candles"]])
        #expect(parts.map(\.touchedAt) == [Self.at(1, 10, 4), Self.at(3, 20), Self.at(5, 9, 10)])
        // What a brain may be sent is split with them.
        #expect(parts.map { $0.conversation.turns.map(\.text) } == [
            ["paint", "About paint", "rollers", "About rollers"], ["bins", "About bins"], ["cake", "About cake", "candles", "About candles"]
        ])
        #expect(parts.allSatisfy { $0.conversation.brain == .claude })
    }

    @Test func exactlyThreeHoursIsOneConversationAndNoTimesIsLeftAlone() {
        #expect(ThreadSplit.cuts([Self.at(1, 9), Self.at(1, 12)]).isEmpty)
        #expect(ThreadSplit.cuts([Self.at(1, 9), nil, Self.at(1, 12, 1)]) == [1])
        // Over midnight in one sitting.
        #expect(ThreadSplit.cuts([Self.at(1, 23, 30), Self.at(2, 0, 30)]).isEmpty)
        // The Sent log was cleared, or everything was answered on the device.
        #expect(ThreadSplit.count(Self.long, sends: []) == 1)
        // One made since turns have a time of their own: its gaps were somebody's choice.
        let own = KeptThread(touchedAt: Self.at(5, 9), exchanges: [
            KeptExchange(question: "a", reply: "b", at: Self.at(1, 9)), KeptExchange(question: "c", reply: "d", at: Self.at(5, 9))
        ])
        #expect(ThreadSplit.count(own, sends: []) == 1)
    }

    @Test func splittingKeepsEveryTurnAndIsUndone() throws {
        var shelf = ConversationShelf()
        shelf.add(Self.long, keep: .oneDay, now: Self.at(5, 9, 11))
        let offer = try #require(shelf.worthSplitting(sends: Self.sends))
        #expect(offer.parts == 3)
        let made = shelf.split(offer.id, sends: Self.sends, now: Self.at(5, 9, 12))
        #expect(made == 3)
        // Newest first, each with its own title, and none lost though two are older than the day chosen.
        shelf.purge(keep: .oneDay, now: Self.at(5, 9, 13))
        #expect(shelf.listed.map(\.title) == ["Cake", "What's on", "Paint"])
        #expect(shelf.listed.reduce(0) { $0 + $1.thread.exchanges.count } == 6)

        // One is carried on, then all are joined again: nothing is lost.
        let newest = try #require(shelf.listed.first)
        let opened = shelf.open(newest.id, now: Self.at(5, 10))
        var more = try #require(opened)
        #expect(shelf.partsLeft(with: newest.id) == 3)
        let whileOpen = shelf.joinAgain(offer.id, mask: NameMask(labels: [:]), now: Self.at(5, 10))
        #expect(!whileOpen)
        more.exchanges.append(KeptExchange(question: "balloons", reply: "Red.", at: Self.at(5, 10)))
        shelf.add(more, keep: .oneDay, now: Self.at(5, 10))
        let joined = shelf.joinAgain(offer.id, mask: NameMask(labels: [:]), now: Self.at(5, 11))
        #expect(joined)
        #expect(shelf.listed.map(\.id) == [offer.id])
        #expect(shelf.listed.first?.thread.exchanges.map(\.question) == ["paint", "rollers", "what's on", "bins", "cake", "candles", "balloons"])
        #expect(shelf.listed.first?.thread.conversation.turns.count == 10)
    }

    @Test func itIsOfferedOnce() {
        var shelf = ConversationShelf()
        shelf.add(Self.long, keep: .forever, now: Self.at(5, 9, 11))
        shelf.splitAsked = true
        #expect(shelf.worthSplitting(sends: Self.sends) == nil)
    }

    // MARK: The app keeps to it

    /// Read from the source: each way in says how the words came, so none falls back into the old thread.
    @Test func everyWayInSaysHowTheWordsCame() throws {
        func source(_ path: String) throws -> String { try OutsideClearingSourceTests.source(path) }
        let model = try source("Shared/Model/AppModel.swift")
        let say = try #require(OutsideClearingSourceTests.body(of: "    func say(_ question: String", in: model))
        #expect(say.contains("startThread(from: way"))
        let ask = try source("Shared/Views/AskView.swift")
        #expect(ask.contains("model.say(\"Add this to the calendar: \\(phrase)\", from: .handedOver, handedOver: true)"))
        #expect(ask.contains("model.say(ask.prompt, from: .handedOver, feature: ask.feature, handedOver: true)"))
        // The box sends it as a reply, through `sendFromBox`, which any attached picture goes with.
        #expect(ask.contains("model.sendFromBox(text, handedOver: pasted)"))
        #expect(try source("Shared/Model/AppModel+AskFiles.swift").contains("await say(words, from: .reply, handedOver: handedOver, files: files)"))
        #expect(try source("Shared/Views/HomeTalk.swift").contains("HandsFreeCall.shared.begin(from: .talk)"))
        #expect(try source("Shared/Views/AskBox.swift").contains("await begin(.talk, from: .talk)"))
    }
}
