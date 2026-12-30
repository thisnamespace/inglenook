import Foundation
import Testing
@testable import InglenookCore

/// The family's chat between two adults' phones, with a fake iCloud. Invented family: Sam and Alex, with Ella and Noah.
@Suite("The family's chat")
struct FamilyChatTests {
    static let now = FamilyJoiningTests.now
    static func later(_ minutes: Double) -> Date { now.addingTimeInterval(minutes * 60) }

    /// One adult's phone: what `AppModel.syncFamily` does with it, and the chat's own changes.
    struct Phone {
        var family: FamilyState
        let client: FakeICloud.Client

        @discardableResult
        mutating func sync(at date: Date = FamilyChatTests.now) async -> FamilySyncReport {
            await family.sync(over: client, marks: .none, now: date)
        }

        mutating func start(_ words: String, keep: ConversationKeep = .oneWeek, at date: Date = FamilyChatTests.now) throws -> UUID {
            let id = try family.replica!.startChat(title: words, keep: keep, now: date)
            try family.replica!.say(words, in: id, now: date)
            return id
        }

        @discardableResult
        mutating func say(_ words: String, in chat: UUID, at date: Date) throws -> UUID {
            try family.replica!.say(words, in: chat, now: date)
        }

        func chat(_ id: UUID) -> FamilyChat? { family.replica?.chat(id) }
        func texts(_ id: UUID) -> [String] { chat(id)?.messages.map(\.text) ?? [] }
    }

    static func phones(alexHasIt: Bool = true) async throws -> (sam: Phone, alex: Phone, cloud: FakeICloud) {
        let joined = try await FamilyJoiningTests.family()
        func phone(_ replica: FamilyReplica, _ client: FakeICloud.Client, on: Bool) -> Phone {
            var family = FamilyState(replica: replica)
            family.setSharingChat(on)
            return Phone(family: family, client: client)
        }
        return (phone(joined.sam.replica, joined.sam.client, on: true), phone(joined.alex.replica, joined.alex.client, on: alexHasIt), joined.cloud)
    }

    static func settle(_ sam: inout Phone, _ alex: inout Phone, at date: Date = now) async {
        for _ in 0..<3 {
            await sam.sync(at: date)
            await alex.sync(at: date)
        }
    }

    // MARK: Writing

    @Test func bothWriteInItAndSeeTheSame() async throws {
        var (sam, alex, cloud) = try await Self.phones()
        let id = try sam.start("We need a new hoover")
        await Self.settle(&sam, &alex)
        let theirs = try #require(alex.chat(id))
        #expect(theirs.title == "We need a new hoover" && theirs.messages.first?.name == "Sam" && theirs.hasNew)
        #expect(theirs.others.map(\.name) == ["Sam"])

        try alex.say("A light one, please", in: id, at: Self.later(2))
        await Self.settle(&sam, &alex)
        let mine = try #require(sam.chat(id))
        #expect(mine.messages.map(\.name) == ["You", "Alex"] && mine.hasNew)
        #expect(mine.messages.map(\.at) == [Self.now, Self.later(2)])
        sam.family.replica?.readChat(id)
        #expect(sam.chat(id)?.hasNew == false)

        // Nothing of it is readable in iCloud.
        for payload in await cloud.payloads {
            #expect(!String(decoding: payload, as: UTF8.self).contains("hoover"))
        }
    }

    /// Each writes with no connection, and both end up with one chat in one order, whichever syncs first.
    @Test(arguments: [true, false]) func whatWasWrittenOfflineComesTogether(samFirst: Bool) async throws {
        var (sam, alex, cloud) = try await Self.phones()
        let id = try sam.start("Hoover")
        await Self.settle(&sam, &alex)
        await cloud.setOffline("sam", true)
        await cloud.setOffline("alex", true)
        try sam.say("One", in: id, at: Self.later(1))
        try alex.say("Two", in: id, at: Self.later(2))
        try sam.say("Three", in: id, at: Self.later(3))
        try alex.say("Four", in: id, at: Self.later(4))
        let report = await sam.sync()
        #expect(report.offline)
        await cloud.setOffline("sam", false)
        await cloud.setOffline("alex", false)
        if samFirst { await sam.sync() } else { await alex.sync() }
        await Self.settle(&sam, &alex)
        #expect(sam.texts(id) == ["Hoover", "One", "Two", "Three", "Four"])
        #expect(alex.texts(id) == sam.texts(id))
    }

    /// Alex's phone is an hour slow. What they write after reading Sam's still comes after it, on both.
    @Test func aSlowClockDoesNotPutAnAnswerBeforeItsQuestion() async throws {
        var (sam, alex, _) = try await Self.phones()
        let id = try sam.start("Which one?", at: Self.now)
        await Self.settle(&sam, &alex)
        try alex.say("The red one", in: id, at: Self.later(-60))
        await Self.settle(&sam, &alex)
        #expect(sam.texts(id) == ["Which one?", "The red one"] && alex.texts(id) == sam.texts(id))
    }

    @Test func aMessageInSomeoneElsesNameIsNotShown() async throws {
        var (sam, alex, _) = try await Self.phones()
        let id = try sam.start("Hoover")
        await Self.settle(&sam, &alex)
        let samID = try #require(sam.family.replica?.memberID)
        let forged = SharedChatMessage(id: UUID(), chatID: id, from: samID, text: "I'll pay for it all", at: Self.now, order: Int(4e12), isAnswer: false,
                                       brain: nil, fromBefore: false)
        #expect(throws: FamilyReplicaError.self) { try alex.family.replica?.share(.chat(.message(forged)), choices: FamilySharingChoices(chat: true)) }
        // Written past the gate, it is still left out.
        alex.family.replica?.write(.chat(.message(forged)), now: Self.now)
        await Self.settle(&sam, &alex)
        #expect(sam.texts(id) == ["Hoover"])
    }

    /// Words said to be from this phone that it didn't write aren't taken in, and its own go again over changed ones.
    @Test func whatThisPhoneWroteIsAsItWasWrittenHere() async throws {
        var (sam, alex, _) = try await Self.phones()
        let id = try sam.start("Hoover")
        await Self.settle(&sam, &alex)
        let samID = try #require(sam.family.replica?.memberID), samsPhone = try #require(sam.family.replica?.deviceID)
        var replica = try #require(alex.family.replica)
        let new = SharedChatMessage(id: UUID(), chatID: id, from: samID, text: "I'll pay", at: Self.now, order: Int(4e12), isAnswer: false, brain: nil, fromBefore: false)
        let record = FamilyRecord(item: .chat(.message(new)), counter: 1, deviceID: samsPhone, author: samID, at: Self.now)
        replica.entries[record.name] = FamilyReplica.Entry(record: record, serverTag: nil, pending: true, sealedEpoch: nil)
        let mine = try #require(sam.chat(id)?.messages.first)
        var changed = new
        changed.id = mine.id
        changed.text = "Two hoovers"
        let over = FamilyRecord(item: .chat(.message(changed)), counter: 5, deviceID: samsPhone, author: samID, at: Self.now)
        replica.entries[over.name]?.record = over
        replica.entries[over.name]?.pending = true
        alex.family.replica = replica
        await alex.sync()
        await Self.settle(&sam, &alex)
        #expect(sam.texts(id) == ["Hoover"])
        #expect(alex.texts(id).contains("Hoover") && !alex.texts(id).contains("Two hoovers"))
    }

    /// Off and on again, everything is read from the start, this phone's own words with it.
    @Test func itsOwnWordsComeBackWhenItIsSwitchedOnAgain() async throws {
        var (sam, alex, _) = try await Self.phones()
        let id = try sam.start("Hoover")
        await Self.settle(&sam, &alex)
        sam.family.setSharingChat(false)
        await sam.sync()
        #expect(sam.family.chats.isEmpty)
        sam.family.setSharingChat(true)
        await Self.settle(&sam, &alex)
        #expect(sam.texts(id) == ["Hoover"])
    }

    // MARK: Taking back

    /// What was taken back with no connection still goes from the others after the chat is switched off here, and so does
    /// this adult's yes to a company.
    @Test func whatWasTakenBackIsSentAfterItIsSwitchedOff() async throws {
        var (sam, alex, cloud) = try await Self.phones()
        let id = try sam.start("Hoover")
        await Self.settle(&sam, &alex)
        let oops = try alex.say("CANARY", in: id, at: Self.later(1))
        try alex.family.replica?.agree(to: .claude, in: id, now: Self.later(1))
        await Self.settle(&sam, &alex)
        #expect(sam.texts(id) == ["Hoover", "CANARY"] && sam.chat(id)?.stillToAgree(to: .claude).isEmpty == true)
        await cloud.setOffline("alex", true)
        try alex.family.replica?.takeBackFromChat(oops, in: id, now: Self.later(2))
        await alex.sync()
        alex.family.setSharingChat(false, now: Self.later(3))
        await alex.sync()
        let kept = alex.family.replica?.entries.filter { $0.key.hasPrefix(SharedChat.prefix) }.map { $0.value.record } ?? []
        #expect(kept.count == 2)
        for record in kept { #expect(record.deleted && record.item == nil) }
        await cloud.setOffline("alex", false)
        await alex.sync()
        await sam.sync()
        #expect(sam.texts(id) == ["Hoover"])
        #expect(sam.chat(id)?.stillToAgree(to: .claude).map(\.name) == ["Alex"])
        #expect(alex.family.replica?.entries.keys.contains { $0.hasPrefix(SharedChat.prefix) } == false)
    }

    @Test func yourOwnMessageGoesFromBoth() async throws {
        var (sam, alex, cloud) = try await Self.phones()
        let id = try sam.start("Hoover")
        let oops = try sam.say("CANARY", in: id, at: Self.later(1))
        await Self.settle(&sam, &alex)
        #expect(alex.texts(id) == ["Hoover", "CANARY"])
        // Alex can't take Sam's back.
        #expect(throws: FamilyReplicaError.refused(FamilyChatWords.notYours)) { try alex.family.replica?.takeBackFromChat(oops, in: id) }
        try sam.family.replica?.takeBackFromChat(oops, in: id, now: Self.later(2))
        #expect(sam.texts(id) == ["Hoover"])
        // Until Alex's phone syncs it still has it, as the screen says.
        #expect(alex.texts(id) == ["Hoover", "CANARY"])
        await Self.settle(&sam, &alex)
        #expect(alex.texts(id) == ["Hoover"])
        let opened = try await FamilyWiringTests.openedRecords(cloud, with: sam.family)
        let gone = try #require(opened[SharedChat.name(message: oops)])
        #expect(gone.deleted && gone.item == nil)
    }

    /// Alex writes in it with no connection as Sam deletes it. It goes from both, with what Alex wrote.
    @Test func deletingTheChatTakesAllOfItFromBoth() async throws {
        var (sam, alex, cloud) = try await Self.phones()
        let id = try sam.start("Hoover")
        let option = try sam.family.replica!.addOption(ChatOptionDraft(name: "The red one"), in: id, now: Self.now)
        await Self.settle(&sam, &alex)
        try alex.say("Late", in: id, at: Self.later(1))
        try alex.family.replica?.setView(of: option, in: id, likes: true, now: Self.later(1))
        sam.family.replica?.deleteChat(id, now: Self.later(2))
        await Self.settle(&sam, &alex)
        #expect(sam.chat(id) == nil && alex.chat(id) == nil && alex.family.chats.isEmpty)
        let opened = try await FamilyWiringTests.openedRecords(cloud, with: sam.family)
        let left = opened.filter { $0.key.hasPrefix(SharedChat.prefix) && !$0.value.deleted }
        #expect(left.isEmpty)
    }

    @Test func itGoesFromBothWhenItsTimeIsUp() async throws {
        var (sam, alex, _) = try await Self.phones()
        let id = try sam.start("Hoover", keep: .oneDay)
        await Self.settle(&sam, &alex)
        // Either may choose longer, for both.
        try alex.family.replica?.keepChat(id, for: .oneWeek, now: Self.later(1))
        await Self.settle(&sam, &alex)
        #expect(sam.chat(id)?.keep == .oneWeek)
        await sam.sync(at: Self.later(6 * 24 * 60))
        #expect(sam.chat(id) != nil)
        await sam.sync(at: Self.later(7 * 24 * 60))
        #expect(sam.chat(id) == nil)
        await alex.sync(at: Self.later(60))
        #expect(alex.chat(id) == nil)
    }

    @Test func aNewOneStartsWithThePersonsOwnTime() {
        #expect(FamilyChatRules.starting(.thirtyDays) == .thirtyDays && FamilyChatRules.starting(.forever) == .forever)
        // Gone before the other adult has seen it is no use.
        #expect(FamilyChatRules.starting(.oneHour) == .oneDay && !FamilyChatRules.keeps.contains(.untilLock))
    }

    // MARK: Switching it on

    @Test func itIsOffUntilEachSwitchesItOn() async throws {
        #expect(!FamilySharingChoices.none.chat && !FamilyState().chatNotice && !MultiDevice.inThisBuild)
        var (sam, alex, _) = try await Self.phones(alexHasIt: false)
        let id = try sam.start("Hoover")
        await Self.settle(&sam, &alex)
        // Nothing of it is on a phone that hasn't switched it on, seen or not.
        #expect(alex.family.chats.isEmpty && alex.family.replica?.entries.keys.contains { $0.hasPrefix(SharedChat.prefix) } == false)
        #expect(throws: FamilyReplicaError.refused(FamilyChatWords.off)) { try alex.family.replica?.startChat(title: "Hello", keep: .oneDay) }
        alex.family.setSharingChat(true)
        await alex.sync()
        #expect(alex.texts(id) == ["Hoover"])
        // Off again, this phone's copy goes and Sam's stays.
        alex.family.setSharingChat(false)
        #expect(alex.family.replica?.entries.keys.contains { $0.hasPrefix(SharedChat.prefix) } == false)
        await Self.settle(&sam, &alex)
        #expect(sam.texts(id) == ["Hoover"])
    }

    @Test func someoneWhoJoinsLaterIsNotInIt() async throws {
        var (sam, _, _) = try await Self.phones()
        let id = try sam.start("Hoover")
        let gran = FamilyMember(name: "Gran", colour: .green, devices: [FamilyDevice(name: "Gran's iPhone", publicKey: FamilyDeviceKey().publicKey)])
        try sam.family.replica?.share(.member(gran), now: Self.now)
        #expect(sam.chat(id)?.others.map(\.name) == ["Alex"])
        let next = try sam.start("Something new")
        #expect(Set(sam.chat(next)?.others.map(\.name) ?? []) == ["Alex", "Gran"])
    }

    // MARK: Options

    @Test func eachSaysWhatTheyThinkOfAnOptionAndOneIsChosen() async throws {
        var (sam, alex, _) = try await Self.phones()
        let id = try sam.start("Hoover")
        let red = try sam.family.replica!.addOption(ChatOptionDraft(name: "The red one", price: "£120", link: "https://example.com/red"), in: id, now: Self.later(1))
        let grey = try sam.family.replica!.addOption(ChatOptionDraft(name: "The grey one"), in: id, now: Self.later(2))
        await Self.settle(&sam, &alex)
        try sam.family.replica?.setView(of: red, in: id, likes: true, now: Self.later(3))
        try alex.family.replica?.setView(of: red, in: id, likes: true, now: Self.later(3))
        try alex.family.replica?.setView(of: grey, in: id, likes: false, now: Self.later(3))
        await Self.settle(&sam, &alex)
        let options = try #require(sam.chat(id)?.options)
        #expect(options.map(\.name) == ["The red one", "The grey one"])
        #expect(options[0].views == "You and Alex like it." && options[1].views == "Alex has ruled it out.")
        #expect(options[0].link == URL(string: "https://example.com/red"))
        #expect(alex.chat(id)?.options[1].views == "You have ruled it out.")

        // A view taken back is nobody's.
        try sam.family.replica?.setView(of: red, in: id, likes: nil, now: Self.later(4))
        try alex.family.replica?.choose(red, in: id, now: Self.later(5))
        await Self.settle(&sam, &alex)
        #expect(sam.chat(id)?.options[0].views == "Alex likes it." && sam.chat(id)?.chosen?.chosenBy == "Alex")
        // Either may undo it, and choose again.
        sam.family.replica?.unchoose(in: id, now: Self.later(6))
        await Self.settle(&sam, &alex)
        #expect(alex.chat(id)?.chosen == nil)
        try sam.family.replica?.choose(grey, in: id, now: Self.later(7))
        await Self.settle(&sam, &alex)
        #expect(alex.chat(id)?.chosen?.name == "The grey one" && sam.chat(id)?.chosen?.chosenBy == "You")
    }

    /// Both choose at the same moment with no connection: one is chosen, and it is the same one on both.
    @Test func twoChoicesAtOnceSettleOnOne() async throws {
        var (sam, alex, _) = try await Self.phones()
        let id = try sam.start("Hoover")
        let red = try sam.family.replica!.addOption(ChatOptionDraft(name: "Red"), in: id, now: Self.later(1))
        let grey = try sam.family.replica!.addOption(ChatOptionDraft(name: "Grey"), in: id, now: Self.later(2))
        await Self.settle(&sam, &alex)
        try sam.family.replica?.choose(red, in: id, now: Self.later(3))
        try alex.family.replica?.choose(grey, in: id, now: Self.later(3))
        await Self.settle(&sam, &alex)
        let chosen = try #require(sam.chat(id)?.chosen)
        #expect(chosen.id == alex.chat(id)?.chosen?.id)
        #expect(sam.chat(id)?.options.filter { $0.isChosen }.count == 1)
    }

    @Test func anOptionIsReadFromWhatIsTyped() throws {
        let red = try #require(ChatOptionDraft.typed("option: the red one, £120"))
        #expect(ChatOptionDraft.typed("option: the red one, £120, has a bag")?.price == "£120")
        #expect(red.name == "the red one" && red.price == "£120" && red.line.isEmpty && red.link.isEmpty)
        let full = try #require(ChatOptionDraft.typed("Option: The red one for £119.99, has a bag, https://example.com/red."))
        #expect(full.name == "The red one" && full.price == "£119.99" && full.line == "has a bag" && full.link == "https://example.com/red")
        #expect(ChatOptionDraft.typed("The other option is the red one") == nil && ChatOptionDraft.typed("option:  ") == nil)
        let answer = ChatOptionDraft.from(answer: "The Bramble Light is £95. It weighs under three kilos.")
        #expect(answer.name == "The Bramble Light" && answer.price == "£95" && answer.line.isEmpty)
    }

    @Test func onlyASafeLinkIsKept() {
        #expect(ChatLink.checked("https://www.example.com/red?size=2") != nil)
        for bad in ["http://example.com", "javascript:alert(1)", "https://sam:secret@example.com", "https://", "https://nowhere", "inglenook://open",
                    "https://example.com/a b", "https://example.com/" + String(repeating: "a", count: 500)] {
            #expect(ChatLink.checked(bad) == nil, "\(bad)")
        }
        #expect(throws: FamilyReplicaError.refused(FamilyChatWords.badLink)) { try ChatOptionDraft(name: "Red", link: "http://example.com").cleaned() }
    }

    // MARK: What is kept out

    /// An option's price and link are words too.
    @Test func everyPartOfAnOptionIsChecked() async throws {
        var (sam, _, _) = try await Self.phones()
        let id = try sam.start("Hoover")
        let price = ChatOptionDraft(name: "Red", price: "security code 482913"), link = ChatOptionDraft(name: "Red", link: "https://example.com/security-code/482913")
        for draft in [price, link] {
            #expect(throws: FamilyReplicaError.refused(FamilyChatWords.securityCode)) { try sam.family.replica?.addOption(draft, in: id) }
        }
        let gift = [FamilyConversationCheck.Private("Lego Orchid", .gift)]
        let present = ChatOptionDraft(name: "This", link: "https://www.example.com/toys/lego-orchid?size=2")
        #expect(present.texts.contains { FamilyChatRules.refusal(of: $0, kept: gift) != nil })
        let plain = ChatOptionDraft(name: "The red one", price: "£120", line: "Cordless", link: "https://www.example.com/hoovers/red")
        #expect(!plain.texts.contains { FamilyChatRules.refusal(of: $0, kept: gift) != nil })
        let added = try sam.family.replica?.addOption(plain, in: id)
        #expect(added != nil)
    }

    /// The names iCloud can read hold nothing to try each adult and company against.
    @Test func aRecordsNameDoesNotSayWhoThinksWhat() {
        let chat = UUID(), option = UUID(), sam = UUID()
        let names = [UUID(), UUID()].flatMap { salt in
            [SharedChat.view(SharedChatView(chatID: chat, optionID: option, by: sam, likes: true, salt: salt)).recordName,
             SharedChat.agreement(SharedChatAgreement(chatID: chat, by: sam, company: .claude, at: Self.now, salt: salt)).recordName]
        }
        #expect(Set(names).count == 4)
    }

    @Test func theGateRefusesHealthAndCodes() async throws {
        var (sam, _, _) = try await Self.phones()
        let id = try sam.start("Hoover")
        for words in ["Your verification code is 482913", "I start chemotherapy on Monday"] {
            #expect(throws: FamilyReplicaError.self, "\(words)") { try sam.family.replica?.say(words, in: id) }
            #expect(FamilyChatRules.refusal(of: words, kept: []) != nil, "\(words)")
        }
        #expect(sam.texts(id) == ["Hoover"])
        #expect(throws: FamilyReplicaError.refused(FamilyChatWords.tooLong)) { try sam.family.replica?.say(String(repeating: "word ", count: 1_300), in: id) }
    }

    @Test func aGiftForSomeoneInItAndAnythingOnlyMeIsRefused() throws {
        let alex = FamilyMember(name: "Alex", colour: .blue), sam = FamilyMember(name: "Sam", colour: .teal)
        var profiles = ProfileBook.empty
        let theirs = try FamilyMatch.add(alex, to: &profiles)
        let ella = try profiles.addProfile(named: "Ella", stage: .child)
        let forAlex = GiftPerson(name: "Alex", profileID: theirs.id), forElla = GiftPerson(name: "Ella", profileID: ella.id), unknown = GiftPerson(name: "Mum")
        let gifts = GiftBook(people: [forAlex, forElla, unknown], ideas: [
            GiftIdea(personID: forAlex.id, what: "Lego Orchid"), GiftIdea(personID: forElla.id, what: "Dinosaur torch"), GiftIdea(personID: unknown.id, what: "Blue scarf"),
        ])
        let start = Self.now
        let events = [FamilyEvent(id: "a", title: "Interview at Northgate", start: start, end: start.addingTimeInterval(3_600), calendarID: "private"),
                      FamilyEvent(id: "b", title: "Swimming gala", start: start, end: start.addingTimeInterval(3_600), calendarID: "work")]
        let kept = FamilyChatRules.kept(events: events, reminders: [], onlyMe: OnlyMe(calendars: ["private"]), gifts: gifts, collections: [],
                                        adults: [sam, alex], profiles: profiles)
        #expect(FamilyChatRules.refusal(of: "Shall we get the Lego Orchid?", kept: kept)?.contains("gift ideas") == true)
        // Nobody can say who Mum is, so hers is kept out too.
        #expect(FamilyChatRules.refusal(of: "What about a blue scarf", kept: kept) != nil)
        #expect(FamilyChatRules.refusal(of: "I have my interview at Northgate", kept: kept)?.contains("Only me") == true)
        // A child's present is just what two parents would talk about, and so is a calendar that isn't marked.
        #expect(FamilyChatRules.refusal(of: "Shall we get Ella the dinosaur torch?", kept: kept) == nil)
        #expect(FamilyChatRules.refusal(of: "The swimming gala is on Friday", kept: kept) == nil)
    }

    // MARK: Asking Inglenook

    @Test func itIsAskedOnlyByName() {
        #expect(FamilyChatRules.question(in: "Inglenook, which is lighter?", name: nil) == "Which is lighter?")
        #expect(FamilyChatRules.question(in: "ingle what do you think", name: nil) == "What do you think")
        #expect(FamilyChatRules.question(in: "Inglenook is it far?", name: nil) == "Is it far?" && FamilyChatRules.question(in: "Ingle, is red better?", name: nil) == "Is red better?")
        #expect(FamilyChatRules.question(in: "Which one is best, Inglenook?", name: nil) == "Which one is best?")
        #expect(FamilyChatRules.question(in: "Hey Mary, any ideas?", name: "Mary") == "Any ideas?")
        for quiet in ["Which one is best?", "Let's ask Inglenook", "Inglenook is on my phone", "Inglenook needs an update", "Mary is coming on Friday"] {
            #expect(FamilyChatRules.question(in: quiet, name: "Mary") == nil, "\(quiet)")
        }
    }

    /// Nothing goes to a company until both have said yes to it, in this chat.
    @Test func aCloudBrainWaitsForEveryAdult() async throws {
        var (sam, alex, _) = try await Self.phones()
        let id = try sam.start("Hoover")
        await Self.settle(&sam, &alex)
        let claude = BrainSettings(kind: .claude)
        let first = try #require(sam.chat(id))
        #expect(!first.mayGo(to: .claude) && first.mayGo(to: .onDevice))
        #expect(FamilyChatRules.answerer(for: .onDevice, in: first, onDeviceReady: true) == .brain(.onDevice))
        #expect(FamilyChatRules.answerer(for: claude, in: first, onDeviceReady: false)
            == .waits("You and Alex haven't agreed to this chat going to Anthropic yet, so nothing was sent."))
        try sam.family.replica?.agree(to: .claude, in: id)
        await Self.settle(&sam, &alex)
        let second = try #require(sam.chat(id))
        #expect(FamilyChatRules.answerer(for: claude, in: second, onDeviceReady: true)
            == .onDeviceInstead("Alex hasn't agreed to this chat going to Anthropic, so Apple's on-device brain answered."))
        #expect(alex.chat(id)?.askedOfMe == [.claude] && alex.chat(id)?.askers(of: .claude) == "Sam")
        try alex.family.replica?.agree(to: .claude, in: id)
        await Self.settle(&sam, &alex)
        let third = try #require(sam.chat(id))
        #expect(FamilyChatRules.answerer(for: claude, in: third, onDeviceReady: true) == .brain(claude))
        let both = third.heard(by: .claude)
        #expect(both.count == 2 && third.stillMayGo(to: .claude, heard: both))
        // One company's yes is not another's, and one chat's is not the next one's.
        #expect(!third.mayGo(to: .openAI))
        let next = try sam.start("Something else")
        #expect(sam.chat(next)?.mayGo(to: .claude) == false)
        // Taken back, it stops.
        try alex.family.replica?.agree(to: .claude, in: id, false)
        await Self.settle(&sam, &alex)
        let last = try #require(sam.chat(id))
        #expect(!last.mayGo(to: .claude) && !last.stillMayGo(to: .claude, heard: both))
    }

    /// Gran wrote in it and has left, whether or not there was a yes: Gran's words stay on the phone, and so do answers that
    /// may repeat them.
    @Test(arguments: [true, false]) func whatSomeoneWhoLeftWroteGoesToNoCompany(saidYes: Bool) async throws {
        var (sam, _, _) = try await Self.phones()
        let gran = FamilyMember(name: "Gran", colour: .green, devices: [FamilyDevice(name: "Gran's iPhone", publicKey: FamilyDeviceKey().publicKey)])
        try sam.family.replica?.share(.member(gran), now: Self.now)
        let id = try sam.start("We need a new hoover")
        let alexID = try #require(sam.chat(id)?.others.first { $0.name == "Alex" }?.id)
        sam.family.replica?.invent("CANARY of Gran's", from: gran.id, in: id, at: Self.later(1))
        sam.family.replica?.invent("Light, please", from: alexID, in: id, at: Self.later(2))
        try sam.family.replica?.say("CANARY repeated", in: id, isAnswer: true, brain: .onDevice, now: Self.later(3))
        try sam.say("Ingle, which one?", in: id, at: Self.later(4))
        try sam.family.replica?.agree(to: .claude, in: id, now: Self.later(5))
        sam.family.replica?.inventYes(to: .claude, by: alexID, in: id, at: Self.later(5))
        if saidYes { sam.family.replica?.inventYes(to: .claude, by: gran.id, in: id, at: Self.later(5)) }
        #expect(sam.chat(id)?.mayGo(to: .claude) == saidYes)
        try sam.family.replica?.remove(gran.id, now: Self.later(6))
        let chat = try #require(sam.chat(id))
        #expect(chat.mayGo(to: .claude) && chat.leavesOut(for: .claude) && !chat.leavesOut(for: .onDevice))
        func said(_ brain: ChatRecipient) throws -> String {
            let told = try #require(FamilyChatRules.told("Which one?", in: chat, family: sam.family, policy: FamilyWiringTests.generousPolicy(), brain: brain,
                                                         now: Self.later(7), calendar: StickersTests.london))
            return told.words.history.map(\.text).joined(separator: "\n")
        }
        let away = try said(.claude), here = try said(.onDevice)
        #expect(away == "Sam: We need a new hoover\nAlex: Light, please")
        #expect(here.contains("CANARY of Gran's") && here.contains("CANARY repeated"))
    }

    /// A yes to an Ollama computer is to whose it is, at the address it had.
    @Test func aYesToAnOllamaComputerIsToThatOne() async throws {
        var (sam, alex, _) = try await Self.phones()
        let id = try sam.start("Hoover")
        await Self.settle(&sam, &alex)
        let sams = BrainSettings(kind: .ollama, ollamaHost: "192.168.1.20:11434"), moved = BrainSettings(kind: .ollama, ollamaHost: "192.168.1.99:11434")
        let to = try #require(sam.chat(id)?.recipient(for: sams))
        try sam.family.replica?.agree(to: to, in: id)
        await Self.settle(&sam, &alex)
        let theirs = try #require(alex.chat(id))
        #expect(theirs.askedOfMe == [to] && theirs.name(of: to) == "Sam's Ollama computer")
        try alex.family.replica?.agree(to: to, in: id)
        await Self.settle(&sam, &alex)
        let mine = try #require(sam.chat(id)), other = try #require(alex.chat(id))
        #expect(mine.mayGo(to: to) && mine.name(of: to) == "your Ollama computer")
        #expect(!mine.mayGo(to: mine.recipient(for: moved)) && !other.mayGo(to: other.recipient(for: sams)))
    }

    /// Only a name that was in what went is put back in an answer both read.
    @Test func anAnswerNamesNobodyWhoWasNotInTheChat() throws {
        let mask = NameMask(profiles: .empty, people: ["Alex", "Ottilie"])
        let words = CloudWords(question: "Alex: Is it Person B?")
        let told = FamilyChatRules.Told(system: "", words: words, names: [])
        let shielded = try CloudShield(names: mask).plainClean(words)
        #expect(shielded.words.question == "Person A: Is it Person B?")
        let back = try #require(FamilyChatRules.restoring(shielded, names: mask, told: told))
        #expect(back.unmasking("Person A, it isn't Person B.") == "Alex, it isn't Person B.")
        #expect(FamilyChatRules.restoring(nil, names: mask, told: told) == nil)
    }

    @Test func aBrainIsToldTheChatAndOnlyWhatTheyShare() async throws {
        var (sam, alex, _) = try await Self.phones()
        let id = try sam.start("We need a new hoover")
        await Self.settle(&sam, &alex)
        try alex.say("Light, please", in: id, at: Self.later(1))
        await Self.settle(&sam, &alex)
        try sam.family.replica?.agree(to: .claude, in: id)
        try alex.family.replica?.agree(to: .claude, in: id)
        await Self.settle(&sam, &alex)
        let samID = try #require(sam.family.replica?.memberID)
        try sam.family.replica?.share(.fact(SharedFact(text: "The stairs are steep", sharedBy: samID)), now: Self.now)
        _ = try sam.family.replica?.addOption(ChatOptionDraft(name: "The red one", price: "£120"), in: id, now: Self.later(2))
        try sam.say("Ingle, is it worth it?", in: id, at: Self.later(3))
        var policy = FamilyWiringTests.generousPolicy()
        policy.setAllowedShortcuts(["CANARY shortcut"])
        let chat = try #require(sam.chat(id))
        let told = try #require(FamilyChatRules.told("Is it worth it?", in: chat, family: sam.family, policy: policy, brain: .claude, now: Self.later(3), calendar: StickersTests.london))
        #expect(told.words.question == "Sam: Is it worth it?" && told.words.questionTyped)
        let history = told.words.history.map(\.text).joined(separator: "\n")
        #expect(history == "Sam: We need a new hoover\nAlex: Light, please\nOption: The red one, £120")
        #expect(told.words.history.map(\.role) == [.user])
        #expect(told.words.items.map(\.title) == ["The stairs are steep"])
        // Nothing of one adult's: not what else they let Inglenook do, or its Shortcuts.
        #expect(!told.system.contains("CANARY") && !told.system.contains("calendar.delete") && !told.system.contains("photos"))
        #expect(told.system.contains("calendar.create") && told.system.contains("Alex"))
        // With no question of its own it answers the last message, whoever wrote it, and that isn't Sam's typing.
        let last = try #require(FamilyChatRules.told(nil, in: chat, family: sam.family, policy: policy, brain: .onDevice, now: Self.later(3), calendar: StickersTests.london))
        #expect(!last.words.questionTyped && last.words.question == "Sam: Ingle, is it worth it?")
    }

    /// Whatever the grants say, a change waits for the tap of whoever's phone it is on.
    @Test func whatIsProposedAlwaysWaits() {
        let reply = BrainReply(reply: "I can add that.", actions: [
            ProposedAction(tool: "reminders.create", arguments: ["title": "Get the red one", "extra": "x"]),
            ProposedAction(tool: "calendar.delete", arguments: ["eventID": "a"]), ProposedAction(tool: "memory.save", arguments: ["text": "They like red"]),
        ])
        let proposed = FamilyChatRules.proposed(in: reply)
        #expect(proposed.map(\.tool) == ["reminders.create"] && proposed.first?.arguments == ["title": "Get the red one"])
        for action in proposed {
            for proposer in [Proposer.onDeviceBrain, .cloudBrain] {
                #expect(ActionValidator.decide(action, policy: FamilyWiringTests.generousPolicy(), from: proposer) == .needsConfirmation)
            }
        }
    }

    // MARK: From a conversation

    @Test func aConversationStartsOneWithoutWhatTheOtherCannotSee() async throws {
        var (sam, alex, _) = try await Self.phones()
        var thread = ConversationShelfFamilyTests.mixed
        thread.exchanges[0].brain = BrainSettings(kind: .claude)
        let check = FamilyConversationCheck(thread, privateThings: [ConversationShelfFamilyTests.present, ConversationShelfFamilyTests.dentist], now: Self.now)
        #expect(FamilyChatRules.carried(thread, check: check, choice: .shareAll) == nil && FamilyChatRules.carried(thread, check: check, choice: .cancel) == nil)
        let carried = try #require(FamilyChatRules.carried(thread, check: check, choice: .newWithout))
        #expect(carried.map(\.text) == ["When is swimming?", "Tuesday at half past five."])
        #expect(carried.map(\.isAnswer) == [false, true] && carried[1].brain == .claude)
        let id = try sam.family.replica!.startChat(from: carried, keep: .oneWeek, now: Self.now)
        await Self.settle(&sam, &alex)
        let theirs = try #require(alex.chat(id))
        #expect(theirs.messages.map(\.fromBefore) == [true, true])
        #expect(theirs.messages[1].answeredBy == "Answered by Claude (Anthropic)")
        for text in alex.texts(id) { #expect(!text.contains("Orchid") && !text.contains("Northgate")) }
    }

    /// All of it may go but for something marked Only me, which stays out as when it is typed.
    @Test func whatIsMarkedOnlyMeStaysOutOfAChat() {
        let thread = ConversationShelfFamilyTests.mixed
        let interview = FamilyConversationCheck.Private("Interview at Northgate", .onlyMe)
        let marked = FamilyConversationCheck(thread, privateThings: [interview], now: Self.now), plain = FamilyConversationCheck(thread, privateThings: [], now: Self.now)
        #expect(marked.canShareAll && !FamilyChatRules.mayCarryAll(marked))
        #expect(FamilyChatRules.carried(thread, check: marked, choice: .shareAll) == nil)
        let rest = FamilyChatRules.carried(thread, check: marked, choice: .newWithout) ?? []
        #expect(!rest.isEmpty && !rest.contains { $0.text.contains("Northgate") })
        #expect(FamilyChatRules.mayCarryAll(plain) && FamilyChatRules.carried(thread, check: plain, choice: .shareAll) != nil)
    }

    @Test func askRobinTooIsReadByPlainCode() {
        let others = ["Robin Ashby"]
        for said in ["Ask Robin too", "ask robin as well please", "Can you bring Robin in?", "Let's talk to Robin about this", "Start a chat with Robin Ashby"] {
            #expect(FamilyChatAsk.read(said, others: others) == .askToo, "\(said)")
        }
        #expect(FamilyChatAsk.read("Open our family chat", others: others) == .open && FamilyChatAsk.read("family chat", others: []) == .open)
        for other in ["Ask Robin to buy milk", "What does Robin have on today?", "Ask Sam too", "Add milk to the list"] {
            #expect(FamilyChatAsk.read(other, others: others) == nil, "\(other)")
        }
    }

    // MARK: The vault

    @Test func anOlderFamilyOpensAndACopyHasNoChat() async throws {
        var (sam, _, _) = try await Self.phones()
        _ = try sam.start("CANARY hoover")
        sam.family.chatNotice = true
        var vault = Vault.fresh
        vault.family = sam.family
        let data = try JSONEncoder().encode(vault)
        let back = try JSONDecoder().decode(Vault.self, from: data)
        #expect(back.family?.chats.first?.title == "CANARY hoover" && back.family?.chatNotice == true)
        let copy = try JSONEncoder().encode(vault.forAnotherDevice())
        #expect(!String(decoding: copy, as: UTF8.self).contains("CANARY"))

        // One saved before there was a chat.
        var stored = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(sam.family)) as? [String: Any])
        for key in ["chatNotice", "chatNoticeAsked"] { stored[key] = nil }
        var sharing = try #require(stored["sharing"] as? [String: Any])
        sharing["chat"] = nil
        stored["sharing"] = sharing
        var replica = try #require(stored["replica"] as? [String: Any])
        for key in ["takesChats", "newInChats", "chatBellDue", "chatBellTag"] { replica[key] = nil }
        stored["replica"] = replica
        let older = try JSONDecoder().decode(FamilyState.self, from: JSONSerialization.data(withJSONObject: stored))
        #expect(!older.sharing.chat && !older.chatNotice && older.replica?.members.count == sam.family.replica?.members.count)
    }
}

/// How the other phone hears of a message while it is locked, and what iCloud learns.
@Suite("The family chat's notice")
struct FamilyChatNoticeTests {
    static func at(_ hour: Int) -> Date { StickersTests.london.date(from: DateComponents(year: 2027, month: 1, day: 14, hour: hour))! }

    @Test func theBellRingsAfterTheWordsAndSaysNothing() async throws {
        var (sam, alex, cloud) = try await FamilyChatTests.phones()
        await cloud.clearLog()
        let id = try sam.start("CANARY hoover")
        let report = await sam.sync()
        let log = await cloud.log
        let bell = log.lastIndex { $0.hasPrefix("save bell.") } ?? -1, words = log.lastIndex { $0.hasPrefix("save chat.message.") } ?? -1
        #expect(words >= 0 && words < bell)
        #expect(report.sentLog(at: FamilyChatTests.now)?.purpose.contains("something new in the family chat") == true)
        let stored = await cloud.records.values.map(\.record).filter { $0.type == .chatBell }
        #expect(stored.count == 1 && stored[0].payload.count == 36 && !stored[0].name.contains(id.uuidString))

        // Rung once for each time something is written, on the same record, and not for reading or liking.
        await cloud.clearLog()
        await sam.sync()
        await alex.sync()
        let quiet = await cloud.log
        #expect(!quiet.contains { $0.hasPrefix("save bell.") })
        try sam.say("Another", in: id, at: FamilyChatTests.later(1))
        await sam.sync()
        let again = await cloud.records.values.map(\.record).filter { $0.type == .chatBell }
        #expect(again.count == 1 && again[0].payload != stored[0].payload)
    }

    @Test func aBellThatFailsRingsAtTheNextSync() async throws {
        var (sam, _, cloud) = try await FamilyChatTests.phones()
        _ = try sam.start("Hoover")
        await cloud.failSaves(of: ["bell."])
        let report = await sam.sync()
        #expect(report.offline)
        await cloud.failSaves(of: [])
        await sam.sync()
        let bells = await cloud.records.values.filter { $0.record.type == .chatBell }
        #expect(bells.count == 1)
    }

    @Test func itIsSaidAtAnyLevelButOffAndNotOnceItIsQuiet() {
        for level in BriefingLevel.allCases {
            var outside = LockScreenSettings(level: level)
            #expect(!FamilyChatNotice.isDue(outside, now: Self.at(12), calendar: StickersTests.london))
            outside.familyChat = true
            #expect(FamilyChatNotice.isDue(outside, now: Self.at(12), calendar: StickersTests.london) == (level != .off))
            #expect(!FamilyChatNotice.isDue(outside, now: Self.at(23), calendar: StickersTests.london))
            #expect(!FamilyChatNotice.isDue(outside, now: Self.at(5), calendar: StickersTests.london))
            outside.evening = EveningSettings(quietFrom: 19 * 60)
            #expect(!FamilyChatNotice.isDue(outside, now: Self.at(20), calendar: StickersTests.london))
        }
        #expect(FamilyChatNotice.body == "New message in your family chat" && NotificationPreview.familyChat.placeholder == FamilyChatNotice.body)
        #expect(LockScreenItem(notificationID: FamilyChatNotice.notificationID) == .nudge)
    }

    /// Only a switch goes outside the vault, and only with Family, the chat and its notice all on.
    @Test func onlyASwitchGoesOutside() async throws {
        var (sam, _, _) = try await FamilyChatTests.phones()
        _ = try sam.start("CANARY hoover")
        var vault = Vault.fresh
        vault.policy.set(Grant(access: .read), for: .calendar)
        vault.policy.set(Grant(access: .read), for: .family)
        vault.briefing = BriefingSettings(level: .details)
        vault.family = sam.family
        #expect(vault.lockScreenSettings.familyChat == nil)
        vault.family?.chatNotice = true
        let outside = vault.lockScreenSettings
        #expect(outside.familyChat == true)
        let written = try JSONEncoder().encode(outside)
        #expect(!String(decoding: written, as: UTF8.self).contains("CANARY"))
        #expect(try JSONDecoder().decode(LockScreenSettings.self, from: written) == outside)
        vault.briefing.level = .off
        #expect(vault.lockScreenSettings.familyChat == nil)
        vault.briefing.level = .summary
        vault.policy.set(.off, for: .family)
        #expect(vault.lockScreenSettings.familyChat == nil)
        vault.policy.set(Grant(access: .read), for: .family)
        vault.family?.setSharingChat(false)
        #expect(vault.lockScreenSettings.familyChat == nil && vault.family?.chatNotice == false)
    }

    /// The app can't be built here, so its side is read: the push has no words, and what shows them opens nothing.
    @Test func thePushAndWhatAnswersItHoldNoWords() throws {
        let transport = try OutsideClearingSourceTests.source("Shared/Sources/FamilyCloudKit.swift")
        let asks = try #require(OutsideClearingSourceTests.body(of: "func setChatNotice(", in: transport))
        #expect(asks.contains("shouldSendContentAvailable = true") && asks.contains("RecordType.chatBell"))
        for word in ["alertBody", "title =", "desiredKeys", "soundName", "shouldBadge"] { #expect(!asks.contains(word), "\(word)") }
        let notifier = try OutsideClearingSourceTests.source("Shared/Model/FamilyChatNotifier.swift")
        for word in ["AppModel", "vault.", "FamilyState", "CloudKit", "CKContainer", "userInfo"] { #expect(!notifier.contains(word), "\(word)") }
        #expect(notifier.contains("FamilyChatNotice.isDue(LockScreenStore.load()"))
        let model = try OutsideClearingSourceTests.source("Shared/Model/AppModel+FamilyChat.swift")
        #expect(model.contains("let wants = family.wantsChatNotice && familyChatOn"))
        // A model's answer never runs a change by itself from here.
        #expect(!model.contains("perform(") && !model.contains("performMarked("))
    }
}
