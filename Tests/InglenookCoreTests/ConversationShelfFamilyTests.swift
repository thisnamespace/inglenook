import Foundation
import Testing
@testable import InglenookCore

/// Stage 3, D4: past conversations split into Mine and Family, and the check before one is shared.
/// Invented family: Sam (organiser) and Alex, with Ella and Noah (rule 7). Everything said is invented.
@Suite("Conversation shelf, family")
struct ConversationShelfFamilyTests {
    static let now = FamilyWiringTests.now
    static let sam = UUID(uuidString: "00000000-0000-0000-0000-00000000005A")!

    static func thread(_ turns: [(String, String)], sawOthers: [Int] = []) -> KeptThread {
        KeptThread(touchedAt: now, exchanges: turns.enumerated().map { index, turn in
            KeptExchange(question: turn.0, reply: turn.1, sawOthers: sawOthers.contains(index))
        })
    }

    static let present = FamilyConversationCheck.Private("Lego Orchid", .gift)
    static let dentist = FamilyConversationCheck.Private("Interview at Northgate", .calendar)

    static let mixed = thread([
        ("When is swimming?", "Tuesday at half past five."),
        ("Where can I get the Lego Orchid?", "The toy shop in town has it."),
        ("Is £45 a good price for wellies?", "That's on the high side."),
        ("What's on Thursday?", "Interview at Northgate at ten, then football."),
        ("What did the school email say?", "Bring a packed lunch on Friday.")
    ], sawOthers: [4])

    // MARK: The check

    @Test func aPrivateTurnIsFoundAndNamed() throws {
        let check = FamilyConversationCheck(Self.mixed, privateThings: [Self.present, Self.dentist], now: Self.now)
        #expect(check.findings.map(\.turn) == [1, 2, 3, 4])
        let gift = try #require(check.findings.first { $0.turn == 1 })
        #expect(gift.named == ["Lego Orchid"] && gift.reasons == [.gift])
        #expect(gift.sentence == "Question 2 names \u{201C}Lego Orchid\u{201D}: a gift idea.")
        #expect(check.findings.first { $0.turn == 2 }?.reasons == [.money])
        #expect(check.findings.first { $0.turn == 3 }?.reasons == [.calendar])
        #expect(check.findings.first { $0.turn == 4 }?.reasons == [.others])
        // A present is never shared, even with Share it all (Michael's decision 106, 27 Dec 2026).
        #expect(!check.canShareAll)
        #expect(check.shared(.shareAll, from: Self.sam) == nil)
        #expect(check.summary(to: "Alex") == "4 of 5 questions name something Alex can't see. A health detail, a security code or a present is never shared, so share it without those.")
    }

    @Test func aPlainConversationIsClear() {
        let check = FamilyConversationCheck(Self.thread([("When is swimming?", "Tuesday at half past five.")]),
                                            privateThings: [Self.present], now: Self.now)
        #expect(check.isClear && check.canShareAll)
        #expect(check.shared(.shareAll, from: Self.sam)?.turns.count == 1)
    }

    @Test func aWordInsideAnotherIsNotAMatch() {
        #expect(FamilyConversationCheck.names("Lego Orchid", in: "the lego orchid set"))
        #expect(!FamilyConversationCheck.names("Lego", in: "Legolas is in the film"))
    }

    @Test func newWithoutThoseCarriesNone() throws {
        let check = FamilyConversationCheck(Self.mixed, privateThings: [Self.present, Self.dentist], now: Self.now)
        let shared = try #require(check.shared(.newWithout, from: Self.sam))
        #expect(shared.turns.map(\.question) == ["When is swimming?"])
        let bytes = String(decoding: try FamilyRecord(item: .conversation(shared), counter: 1, deviceID: UUID()).encoded(), as: UTF8.self)
        for words in ["Lego Orchid", "£45", "Northgate", "packed lunch"] { #expect(!bytes.contains(words), "\(words)") }
        #expect(check.shared(.cancel, from: Self.sam) == nil)
    }

    @Test func aHealthTurnIsNeverSharedEvenWhenAllIsChosen() throws {
        let thread = Self.thread([("When is swimming?", "Tuesday at half past five."),
                                  ("When is Ella's asthma review?", "Thursday at nine.")])
        let check = FamilyConversationCheck(thread, privateThings: [], now: Self.now)
        #expect(check.findings.first?.reasons.contains(.health) == true)
        #expect(!check.canShareAll)
        #expect(check.shared(.shareAll, from: Self.sam) == nil)
        #expect(check.shared(.newWithout, from: Self.sam)?.turns.count == 1)
        // And the gate makes sure.
        let all = SharedConversation(from: Self.sam, turns: check.turns, at: Self.now)
        #expect(FamilyShareGate.check(.conversation(all), me: Self.sam, members: []) == FamilyRules.mayShare(.health, by: .user))
    }

    @Test func theLabelMapAndWaitingChangesNeverGo() throws {
        var conversation = Conversation()
        conversation.record(question: "When does Ella swim?", reply: "Ella swims on Tuesday.", brain: .onDevice, policy: AccessPolicy())
        var kept = KeptThread(touchedAt: Self.now, conversation: conversation,
                              exchanges: [KeptExchange(question: "When does Ella swim?", reply: "Ella swims on Tuesday.")])
        kept.pending = [KeptPending(id: UUID(), action: ProposedAction(tool: "reminders.create", arguments: ["title": "Pack goggles"]),
                                    summary: "Add reminder: Pack goggles", proposer: .onDeviceBrain)]
        let labelled = kept.labelled(with: NameMask(labels: ["Child B": "Ella"]))
        #expect(labelled.names != nil && labelled.exchanges[0].question.contains("Child B"))

        let check = FamilyConversationCheck(labelled, privateThings: [], now: Self.now)
        let shared = try #require(check.shared(.shareAll, from: Self.sam))
        // The names are put back, and neither the labels nor anything waiting goes.
        #expect(shared.turns == [.init(question: "When does Ella swim?", reply: "Ella swims on Tuesday.")])
        let bytes = String(decoding: try FamilyRecord(item: .conversation(shared), counter: 1, deviceID: UUID()).encoded(), as: UTF8.self)
        for words in ["Child B", "Pack goggles", "pending", "names", "onDevice", "policy"] { #expect(!bytes.contains(words), "\(words)") }
    }

    @Test func privateThingsComeFromUnsharedCalendarsGiftsAndBought() {
        let shared = SharedPersonTag(memberID: Self.sam, collection: .calendar, title: "Family", account: "iCloud")
        let events = [
            FamilyEvent(id: "1", title: "Swimming lesson", start: Self.now, end: Self.now, calendarID: "fam", calendarTitle: "Family"),
            FamilyEvent(id: "2", title: "Interview at Northgate", start: Self.now, end: Self.now, calendarID: "work", calendarTitle: "Work"),
            FamilyEvent(id: "3", title: "Surprise party planning", start: Self.now, end: Self.now, calendarID: "fam", calendarTitle: "Family")
        ]
        let reminders = [FamilyReminder(id: "r", title: "Collect the bike", listID: "mine", listTitle: "Errands")]
        var onlyMe = OnlyMe()
        onlyMe.calendars = ["fam-private"]
        let hidden = FamilyEvent(id: "4", title: "Ring the jeweller", start: Self.now, end: Self.now, calendarID: "fam-private", calendarTitle: "Family")
        var collection = ItemCollection(name: "Lego Botanical", owner: "Ella")
        collection.items = [CollectionItem(name: "Bonsai Tree", state: .want, bought: BoughtMark(on: Self.now))]
        let gifts = GiftBook(ideas: [GiftIdea(personID: UUID(), what: "Lego Orchid")])
        let found = FamilyConversationCheck.privateThings(events: events + [hidden], reminders: reminders, sharedTags: [shared],
                                                          onlyMe: onlyMe, gifts: gifts, collections: [collection])
        #expect(Set(found) == [.init("Interview at Northgate", .calendar), .init("Collect the bike", .list),
                               .init("Ring the jeweller", .onlyMe), .init("Lego Orchid", .gift), .init("Bonsai Tree", .bought)])
    }

    // MARK: Mine and Family

    @Test func mineAndFamilyListApart() async throws {
        var phones = try await FamilyWiringTests.phones()
        let me = try #require(phones.sam.replica?.memberID)
        var shelf = ConversationShelf()
        shelf.add(Self.thread([("When is swimming?", "Tuesday.")]), keep: .forever, now: Self.now)
        shelf.add(Self.thread([("Bins this week?", "Recycling on Wednesday.")]), keep: .forever, now: Self.now)
        let bins = try #require(shelf.listed.first { $0.title == "Bins this week?" })
        let check = FamilyConversationCheck(bins.thread, privateThings: [], now: Self.now)
        let shared = try #require(check.shared(.shareAll, from: me))
        try phones.sam.replica?.shareConversation(shared, now: Self.now)
        shelf.markShared(bins.id, as: shared, now: Self.now)

        #expect(shelf.listed(on: .mine).map(\.title) == ["When is swimming?"])
        #expect(shelf.listed(on: .family).map(\.title) == ["Bins this week?"])
        #expect(shelf.listed(on: .family).first?.family?.byLine == "Shared by you")
        #expect(shelf.matching("recycling", on: .mine).isEmpty && shelf.matching("recycling", on: .family).count == 1)

        // On Alex's phone it is under Family, from Sam, and Alex's own stay under Mine.
        await phones.syncSam()
        await phones.syncAlex()
        var alexShelf = ConversationShelf()
        alexShelf.add(Self.thread([("Football kit?", "In the boot.")]), keep: .forever, now: Self.now)
        #expect(alexShelf.receive(from: try #require(phones.alex.replica), keep: .forever, now: Self.now) == 1)
        #expect(alexShelf.listed(on: .mine).map(\.title) == ["Football kit?"])
        let received = try #require(alexShelf.listed(on: .family).first)
        #expect(received.title == "Bins this week?" && received.family?.byLine == "Shared by Sam")
        // Words someone else wrote, with no brain or access of their own here.
        #expect(received.thread.sawOthers && received.thread.conversation.isEmpty && received.thread.exchanges[0].brain == nil)
        // Taken in once.
        #expect(alexShelf.receive(from: try #require(phones.alex.replica), keep: .forever, now: Self.now) == 0)
    }

    @Test func newWithoutLeavesTheWholeOneUnderMine() throws {
        var shelf = ConversationShelf()
        shelf.add(Self.mixed, keep: .forever, now: Self.now)
        let check = FamilyConversationCheck(Self.mixed, privateThings: [Self.present, Self.dentist], now: Self.now)
        let shared = try #require(check.shared(.newWithout, from: Self.sam))
        shelf.addShared(shared, keep: .forever, now: Self.now)
        #expect(shelf.listed(on: .mine).first?.thread.exchanges.count == 5)
        #expect(shelf.listed(on: .family).first?.thread.exchanges.map(\.question) == ["When is swimming?"])
    }

    @Test func deletingASharedOneOnSamsPhoneDoesNotTouchAlexs() async throws {
        var phones = try await FamilyWiringTests.phones()
        let me = try #require(phones.sam.replica?.memberID)
        var samShelf = ConversationShelf()
        samShelf.add(Self.thread([("Bins this week?", "Recycling on Wednesday.")]), keep: .forever, now: Self.now)
        let bins = try #require(samShelf.listed.first)
        let shared = try #require(FamilyConversationCheck(bins.thread, privateThings: [], now: Self.now).shared(.shareAll, from: me))
        try phones.sam.replica?.shareConversation(shared, now: Self.now)
        samShelf.markShared(bins.id, as: shared, now: Self.now)
        await phones.syncSam()
        await phones.syncAlex()
        var alexShelf = ConversationShelf()
        alexShelf.receive(from: try #require(phones.alex.replica), keep: .forever, now: Self.now)
        #expect(alexShelf.listed(on: .family).count == 1)

        // Sam deletes it: gone from Sam's list, and the family's copy goes from iCloud without its words.
        samShelf.delete(bins.id, now: Self.now)
        for id in samShelf.familyIDs(of: [bins.id]) { try phones.sam.replica?.takeBackConversation(id, now: Self.now) }
        await phones.syncSam()
        await phones.syncAlex()
        alexShelf.receive(from: try #require(phones.alex.replica), keep: .forever, now: Self.now)
        #expect(samShelf.listed(on: .family).isEmpty)
        #expect(alexShelf.listed(on: .family).map(\.title) == ["Bins this week?"])
        let records = try await FamilyWiringTests.openedRecords(phones.cloud, with: phones.sam)
        let gone = try #require(records[FamilyItem.conversationName(shared.id)])
        #expect(gone.deleted)
        #expect(!String(decoding: try gone.encoded(), as: UTF8.self).contains("Recycling"))
    }

    @Test func oneDeletedHereDoesNotComeBack() async throws {
        var phones = try await FamilyWiringTests.phones()
        let me = try #require(phones.sam.replica?.memberID)
        try phones.sam.replica?.shareConversation(SharedConversation(from: me, turns: [.init(question: "Bins?", reply: "Wednesday.")], at: Self.now),
                                                  now: Self.now)
        await phones.syncSam()
        await phones.syncAlex()
        var alexShelf = ConversationShelf()
        alexShelf.receive(from: try #require(phones.alex.replica), keep: .forever, now: Self.now)
        let received = try #require(alexShelf.listed.first)
        alexShelf.delete(received.id, now: Self.now)
        alexShelf.deleteForGood(received.id)
        #expect(alexShelf.receive(from: try #require(phones.alex.replica), keep: .forever, now: Self.now) == 0)
        #expect(alexShelf.isEmpty)
    }

    @Test func untilLockTakesNothingIn() async throws {
        var phones = try await FamilyWiringTests.phones()
        let me = try #require(phones.sam.replica?.memberID)
        try phones.sam.replica?.shareConversation(SharedConversation(from: me, turns: [.init(question: "Bins?", reply: "Wednesday.")], at: Self.now),
                                                  now: Self.now)
        await phones.syncSam()
        await phones.syncAlex()
        var alexShelf = ConversationShelf()
        #expect(alexShelf.receive(from: try #require(phones.alex.replica), keep: .untilLock, now: Self.now) == 0)
        #expect(alexShelf.isEmpty)
    }

    @Test func onlyTheOneWhoHadItSharesIt() async throws {
        var phones = try await FamilyWiringTests.phones()
        let alex = try #require(phones.alex.replica?.memberID)
        #expect(throws: FamilyReplicaError.self) {
            try phones.sam.replica?.shareConversation(SharedConversation(from: alex, turns: [.init(question: "Bins?", reply: "Wednesday.")],
                                                                         at: Self.now), now: Self.now)
        }
        #expect(FamilyRules.mayShare(.conversation, by: .assistant) != .allowed)
    }

    @Test func leavingTakesTheOthersConversationsAndKeepsYourOwn() throws {
        var shelf = ConversationShelf()
        shelf.add(Self.thread([("Mine?", "Yes.")]), keep: .forever, now: Self.now)
        let mine = try #require(shelf.listed.first)
        shelf.markShared(mine.id, as: SharedConversation(from: Self.sam, turns: [.init(question: "Mine?", reply: "Yes.")], at: Self.now), now: Self.now)
        var theirs = PastConversation(thread: Self.thread([("Theirs?", "Yes.")]))
        theirs.family = FamilyShelfMark(sharedID: UUID(), fromName: "Alex", sharedAt: Self.now)
        shelf.all.append(theirs)
        shelf.leftFamily()
        #expect(shelf.listed.map(\.title) == ["Mine?"] && shelf.listed(on: .mine).count == 1 && !shelf.hasFamily)
    }

    // MARK: Picking up never crosses brains

    @Test func aFamilyConversationIsOnlyEverOffered() async throws {
        var phones = try await FamilyWiringTests.phones()
        let me = try #require(phones.sam.replica?.memberID)
        try phones.sam.replica?.shareConversation(SharedConversation(from: me, turns: [
            .init(question: "Which cordless hoover should we get?", reply: "The Vortex cordless hoover is light and quiet.")
        ], at: Self.now), now: Self.now)
        await phones.syncSam()
        await phones.syncAlex()
        var alexShelf = ConversationShelf()
        alexShelf.receive(from: try #require(phones.alex.replica), keep: .forever, now: Self.now)
        let found = alexShelf.pickUp("What about that Vortex cordless hoover?", names: []) { _ in true }
        guard case .offer = found else { Issue.record("Expected an offer, got \(found)"); return }
        // The same words in a conversation of Alex's own carry on.
        var own = ConversationShelf()
        own.add(Self.thread([("Which cordless hoover should we get?", "The Vortex cordless hoover is light and quiet.")]),
                keep: .forever, now: Self.now)
        let ownFound = own.pickUp("What about that Vortex cordless hoover?", names: []) { _ in true }
        guard case .carryOn = ownFound else { Issue.record("Expected to carry on, got \(ownFound)"); return }
    }
}
