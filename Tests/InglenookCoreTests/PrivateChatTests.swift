import Foundation
@testable import InglenookCore
import Testing

/// Private chats (Michael, 26 and 30 Dec 2026): nothing said in one is kept anywhere. Everything here is invented.
@Suite("Private chats") struct PrivateChatTests {
    static let calendar = StickersTests.london
    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    /// Words that must never be found in a saved vault.
    static let secret = "CANARY-private"

    static func ask(_ said: String, open: Bool = false) -> PrivateChatAsk? { PrivateChatAsk.read(said, isOpen: open) }

    static func saved(_ vault: Vault) throws -> String { String(decoding: try JSONEncoder().encode(vault), as: UTF8.self) }

    static func change(_ title: String, from: String? = nil) -> KeptPending {
        KeptPending(id: UUID(), action: ProposedAction(tool: "reminders.create", arguments: ["title": title]), summary: "Add reminder: \(title)",
                    from: from, proposer: .onDeviceBrain, by: "Apple")
    }

    // MARK: Asked for in words

    @Test func itStartsInSoManyWords() {
        for said in ["Private chat", "private chat please", "Start a private chat", "Can we have a private chat?", "Let\u{2019}s talk privately", "let's talk privately now",
                     "I'd like to talk in private", "Don't save this", "Don\u{2019}t save this.", "Please don't save this conversation", "Do not save this chat", "Off the record",
                     "Well, don't save this"] {
            #expect(Self.ask(said) == .start(then: nil), "\(said)")
        }
    }

    @Test func aQuestionSaidWithItIsAskedThereAndNowhereElse() {
        #expect(Self.ask("Don't save this: is Ella's cough getting worse?") == .start(then: "is Ella's cough getting worse?"))
        #expect(Self.ask("Private chat. I\u{2019}m worried about Robin") == .start(then: "I\u{2019}m worried about Robin"))
        #expect(Self.ask("Let's talk privately about Ella's school") == .start(then: "I want to talk about Ella's school"))
        #expect(Self.ask("Don't save this but I'm thinking of leaving my job") == .start(then: "I'm thinking of leaving my job"))
        #expect(Self.ask("I'm worried about Robin, don't save this") == .start(then: "I'm worried about Robin"))
        #expect(Self.ask("Is Robin unhappy at work? Don't save this please.") == .start(then: "Is Robin unhappy at work?"))
    }

    @Test func otherWordsAreLeftAlone() {
        for said in ["Private chat with Gran at 5 on Friday", "Don't save this recipe", "Add a private conversation with the teacher to the calendar", "Save this",
                     "What's on this week?", "Book a private room for the party", "Don't save money on the car seat", ""] {
            #expect(Self.ask(said) == nil, "\(said)")
        }
    }

    @Test func itEndsInWordsAndOnlyWhenTheyMeanIt() {
        for said in ["End private chat", "End the private chat please", "Can you close the private chat?", "Stop this private chat"] {
            #expect(Self.ask(said, open: true) == .end, "\(said)")
            #expect(Self.ask(said) == .end, "\(said)")
        }
        #expect(Self.ask("End this chat", open: true) == .end)
        #expect(Self.ask("End this chat") == nil)
        #expect(Self.ask("When does the school chat end?", open: true) == nil)
    }

    @Test func whetherItIsPrivateIsAnsweredTruthfully() {
        #expect(Self.ask("Is this private?") == .isItPrivate && Self.ask("Are you saving this?", open: true) == .isItPrivate)
        #expect(PrivateChatWords.ordinary(.oneDay, offersPrivate: true).contains("kept on this device for 1 day"))
        #expect(PrivateChatWords.ordinary(.forever, offersPrivate: true).contains("until you delete it"))
        #expect(PrivateChatWords.ordinary(.untilLock, offersPrivate: true).contains("isn't saved"))
    }

    // MARK: A child's own device

    /// Decided in one place: whoever "You are" names, and only a child's profile has none.
    @Test func aChildsOwnDeviceHasNone() throws {
        let family = try Self.family()
        var vault = family.vault
        #expect(vault.offersPrivateChats)
        vault.profiles.owner = family.ella.id
        #expect(!vault.offersPrivateChats)
        vault.profiles.owner = nil
        #expect(vault.offersPrivateChats && Vault().offersPrivateChats)
        #expect(PrivateChatWords.notHere(withQuestion: false) == "This device doesn't have private chats, so this is an ordinary conversation.")
        // A question that wasn't to be saved isn't asked where it would be.
        #expect(PrivateChatWords.notHere(withQuestion: true).contains("haven't asked or kept"))
        #expect(!PrivateChatWords.ordinary(.oneDay, offersPrivate: false).contains("private chat"))
    }

    @Test func theMenuTheWordsAndAChangeOfPersonAllAskIt() throws {
        let chat = try Self.source("Shared/Model/AppModel+PrivateChat.swift"), model = try Self.source("Shared/Model/AppModel.swift")
        #expect(try Self.body("startPrivateChat(", in: chat).contains("vault.offersPrivateChats else { return }"))
        #expect(chat.contains("guard vault.offersPrivateChats else {"))
        #expect(try Self.body("update(_ change", in: model).contains("if privateChat != nil, !vault.offersPrivateChats { endPrivateChat() }"))
        #expect(try Self.source("Shared/Views/PrivateChatViews.swift").contains("model.brainAvailable && model.vault.offersPrivateChats"))
    }

    /// Ending one goes back to the conversation it was started from, and another private one still does.
    @Test func endingOneGoesBackToTheConversationBefore() throws {
        let chat = try Self.source("Shared/Model/AppModel+PrivateChat.swift"), model = try Self.source("Shared/Model/AppModel.swift")
        #expect(try Self.body("startPrivateChat(", in: chat).contains("cameFrom: left.cameFrom"))
        #expect(try Self.body("endPrivateChat(", in: chat).contains("bringBack(to: chat.cameFrom"))
        #expect(try Self.body("newConversation(", in: model).contains("cameFrom: chat.cameFrom"))
        #expect(try Self.body("bringBack(", in: model).contains("$0.conversations.open(id, now: now)"))
    }

    // MARK: Nothing of it is written

    /// It can't be put in the vault by mistake: there is no way to encode one.
    @Test func thereIsNoWayToWriteOneDown() {
        let type: Any.Type = PrivateChat.self
        #expect(!(type is any Encodable.Type))
    }

    @Test func onlyTheOrdinaryChangesWaitingAreKeptAtALock() throws {
        let ordinary = Self.change("Ring the vet"), skill = Self.change("Pack the kit", from: "Skill: Swimming")
        let its = Self.change(Self.secret), shown = Self.change(Self.secret + " shown")
        var chat = PrivateChat(before: .listed, waitingSince: Self.now.addingTimeInterval(-600))
        chat.proposed(its.id)
        let kept = chat.kept(of: [ordinary, its, shown, skill], shown: [shown.id], now: Self.now)
        #expect(kept.pending.map(\.id) == [ordinary.id, skill.id])
        #expect(kept.exchanges.isEmpty && kept.conversation.isEmpty && kept.handedOver == nil)
        // Timed from when they were first kept, so a private chat keeps nothing for longer.
        #expect(kept.touchedAt == Self.now.addingTimeInterval(-600))
        var vault = Vault()
        vault.keptThread = kept
        let json = try Self.saved(vault)
        #expect(!json.contains(Self.secret) && json.contains("Ring the vet"))
    }

    @Test func withNothingElseWaitingNothingIsKept() {
        var chat = PrivateChat()
        let its = Self.change(Self.secret)
        chat.proposed(its.id)
        #expect(chat.kept(of: [its], shown: [], now: Self.now).isEmpty)
    }

    /// What is kept while one is open is never a past conversation, whatever Settings says.
    @Test func itNeverJoinsPastConversations() {
        let kept = PrivateChat().kept(of: [Self.change("Ring the vet")], shown: [], now: Self.now)
        for keep in ConversationKeep.allCases {
            var shelf = ConversationShelf()
            let added = shelf.add(kept, keep: keep, now: Self.now)
            #expect(added == nil && shelf.listed.isEmpty, "\(keep)")
        }
    }

    @Test func aHalfTypedQuestionOrFormIsNotPutBack() throws {
        let place = KeptPlace(savedAt: Self.now, askDraft: Self.secret,
                              form: .event(KeptEvent(existingID: nil, title: Self.secret, location: "", isAllDay: false, start: Self.now, end: Self.now, person: "Ella", calendarID: "")))
        #expect(place.withoutPrivateChat().isEmpty)
        var vault = Vault()
        vault.keptPlace = place.withoutPrivateChat()
        #expect(try !Self.saved(vault).contains(Self.secret))
    }

    @Test func theSentLogListsTheSearchWithoutItsWords() throws {
        let line = EgressRecord(date: Self.now, host: "api.anthropic.com", purpose: WebSearch.purpose, sources: [.webSearch], bytesSent: 900, searches: [Self.secret],
                                sentText: Self.secret, removed: [])
        let logged = line.withoutSearchWords
        #expect(logged.id == line.id && logged.host == line.host && logged.bytesSent == 900 && logged.purpose == line.purpose && logged.date == line.date)
        var vault = Vault()
        vault.record(logged)
        #expect(vault.ledger.count == 1)
        #expect(try !Self.saved(vault).contains(Self.secret))
        #expect(vault.lastWebSearch(at: Self.now) == nil)
        // The chat itself can still say what it sent.
        #expect(WebSearch.sentReadBack(line).contains(Self.secret))
    }

    @Test func whatWasSentSaysTheWordsAreNotKept() {
        let search = CleanSearch(text: "soft play near Leeds", removed: [], byModel: true)
        #expect(WhatWasSent.webSearch(search, with: .claude, isPrivate: true).lines.contains { $0.contains("without its words") })
        #expect(!WhatWasSent.webSearch(search, with: .claude, isPrivate: true).lines.contains { $0.contains("exact words") })
        #expect(WhatWasSent.webSearch(search, with: .claude).lines.contains { $0.contains("exact words") })
    }

    /// Time passing never moves what is said next out of it, into a conversation that is kept.
    @Test func onlyThePersonOrALockEndsIt() {
        let last = Self.now.addingTimeInterval(-9 * 86_400)
        for way in ThreadWay.allCases {
            #expect(ThreadStart.decide(way, last: last, now: Self.now, calendar: Self.calendar, isPrivate: true) == .carryOn)
        }
        #expect(ThreadStart.decide(.reply, last: last, now: Self.now, calendar: Self.calendar) != .carryOn)
    }

    // MARK: What a brain may propose in it

    @Test func aFactIsOnlyOfferedWhenAsked() {
        let fact = ProposedAction(tool: "memory.save", arguments: ["text": "Robin is looking for a job"]), event = ProposedAction(tool: "calendar.create", arguments: ["title": "Dentist"])
        let reply = BrainReply(reply: "Dentist on Friday.", actions: [fact, event], skills: [], memories: ["Robin is looking for a job"])
        let unasked = PrivateChatKeeps.trimmed(reply, for: "Is Robin all right?")
        #expect(unasked.leftOut && unasked.reply.actions == [event] && unasked.reply.memories.isEmpty && unasked.reply.reply == reply.reply)
        let asked = PrivateChatKeeps.trimmed(reply, for: "Remember that Robin is looking for a job")
        #expect(!asked.leftOut && asked.reply == reply)
        let plain = PrivateChatKeeps.trimmed(BrainReply(reply: "Yes."), for: "Is Robin all right?")
        #expect(!plain.leftOut)
    }

    // MARK: Keeping something only on a yes

    static func family() throws -> (vault: Vault, ella: FamilyProfile) {
        var vault = Vault()
        let sam = try vault.profiles.addProfile(named: "Sam")
        let ella = try vault.profiles.addProfile(named: "Ella", stage: .child)
        vault.profiles.owner = sam.id
        vault.startBooks()
        vault.nextWeek.turn(on: true, now: now, calendar: calendar)
        return (vault, ella)
    }

    static func keeps(_ said: String, after before: PrivateChatKeeps.Before = .init(), in vault: Vault) -> Bool {
        PrivateChatKeeps.wouldKeep(said, after: before, in: vault, now: now, calendar: calendar)
    }

    @Test func whatWouldBeKeptIsAskedAbout() throws {
        let vault = try Self.family().vault
        for said in ["Add to Ella's story: she sang to the ducks today", "Ella took her first steps today", "Remind me to ask the nursery about her shoes",
                     "I've finished The Quiet Harbour, loved it", "Next week would be easier if we had fewer clubs", "We get to ballet on the 43 bus", "We've run out of glue",
                     "We're low on nappies", "Add milk to the shopping list", "Home is Leeds"] {
            #expect(Self.keeps(said, in: vault), "\(said)")
        }
        #expect(Self.keeps("fewer clubs after school", after: .init(nextWeek: .question), in: vault))
        #expect(Self.keeps("ballet", after: .init(way: true), in: vault) && Self.keeps("Leeds", after: .init(home: true), in: vault))
    }

    /// Food is noted only with Use what we have on, and said to be gone only when it was noted.
    @Test func foodSaidIsAskedAbout() throws {
        var vault = try Self.family().vault
        let have = "We've got half a cabbage and some mince", gone = "We've used up the cabbage"
        #expect(!Self.keeps(have, in: vault))
        vault.meals.pantry.switchOn(today: "2027-01-10")
        #expect(Self.keeps(have, in: vault) && !Self.keeps(gone, in: vault))
        let said = try #require(PantryTyped.read(have, now: Self.now, calendar: Self.calendar))
        if case .have(let items) = said { for item in items { vault.meals.pantry.say(item) } }
        #expect(Self.keeps(gone, in: vault))
    }

    @Test func aMomentNotToBeBroughtUpAgainIsAskedAbout() throws {
        let vault = try Self.family().vault
        #expect(Self.keeps("Don't bring that up again", after: .init(moment: true), in: vault))
    }

    @Test func aQuestionIsAnsweredAsItWouldBe() throws {
        let vault = try Self.family().vault
        for said in ["What did Gran say about the beach?", "What am I reading?", "Ask me about next week", "How are the trains?", "When should I do the washing?",
                     "What's on this week?", "How do I tell Ella we might move house?", "What shall we eat?"] {
            #expect(!Self.keeps(said, in: vault), "\(said)")
        }
        #expect(!Self.keeps("no, leave it", after: .init(way: true), in: vault))
    }

    // MARK: What it says

    @Test func itSaysWhoAnswersAndWhoMayHoldIt() {
        #expect(PrivateChatWords.brain(.onDevice) == "Apple's on-device AI answers, on this device.")
        #expect(PrivateChatWords.brain(.claude) == "Claude (Anthropic) answers. Anthropic may still hold what it was sent.")
        #expect(PrivateChatWords.brain(.claude, asked: [.claude, .onDevice]) == PrivateChatWords.brain(.claude))
        // Asked before the brain was changed or stood in for: that company may hold it too.
        #expect(PrivateChatWords.brain(.onDevice, asked: [.openAI]).contains("OpenAI may still hold what it was sent."))
        #expect(PrivateChatWords.brain(.claude, asked: [.gemini]).contains("Anthropic and Google may still hold what they were sent."))
        #expect(PrivateChatWords.brain(.privateCloud).contains("Apple says it keeps nothing it is sent."))
    }

    @Test func itSaysWhatHappensBeforeAndAfter() {
        #expect(PrivateChatWords.now.contains("None of it is saved") && PrivateChatWords.now.contains("when you end it or Inglenook locks"))
        // What was kept before is never said to be unsaved.
        #expect(PrivateChatWords.before(.listed)?.contains("as it was") == true && PrivateChatWords.before(.nothing) == nil)
        #expect(PrivateChatWords.sentLog.contains("without the words of a web search") && PrivateChatWords.changes.contains("stays"))
        #expect(PrivateChat.Ended.byPerson(changes: 0, before: .nothing).words == "The private chat has ended. None of it was saved.")
        // Whichever way the conversation before was kept, it is said to come back, and to be back.
        for before in [PrivateChat.Before.listed, .setAside] {
            #expect(PrivateChatWords.before(before)?.contains("comes back when you end it") == true)
            #expect(PrivateChat.Ended.byPerson(changes: 0, before: before).words.hasSuffix("This is the conversation from before."))
        }
        #expect(PrivateChat.Ended.byPerson(changes: 1, before: .nothing).words.contains("1 change you hadn't confirmed went with it."))
        #expect(PrivateChat.Ended.byLock.words.contains("when Inglenook locked"))
        #expect(ConversationButton.label(started: true, waiting: 0, assistant: "Inglenook", isPrivate: true) == "Open the private chat")
    }

    // MARK: The app keeps to it

    private static func source(_ path: String) throws -> String { try OutsideClearingSourceTests.source(path) }

    private static func body(_ signature: String, in source: String) throws -> String {
        try #require(OutsideClearingSourceTests.body(of: "    func " + signature, in: source), "\(signature)")
    }

    /// Every way a conversation reaches the vault asks whether this one is private first.
    @Test func everyPathThatKeepsAConversationLooksFirst() throws {
        let model = try Self.source("Shared/Model/AppModel.swift")
        let pack = try Self.body("packKeptThread(", in: model)
        let looks = try #require(pack.range(of: "if let privateChat {")), turns = try #require(pack.range(of: "exchanges.compactMap"))
        #expect(looks.lowerBound < turns.lowerBound)
        // What is written as Inglenook locks or is left goes through it, and nothing else writes a thread.
        let writes = model.components(separatedBy: "vault.keptThread = ").dropFirst()
        #expect(writes.count == 2 && writes.allSatisfy { $0.hasPrefix("packKeptThread()") })
        let new = try Self.body("newConversation(", in: model)
        let stays = try #require(new.range(of: "if let chat = privateChat {")), adds = try #require(new.range(of: "conversations.add("))
        #expect(stays.lowerBound < adds.lowerBound)
        #expect(try Self.body("openConversation(", in: model).contains("endPrivateChat()"))
        let lock = try Self.body("lock()", in: model)
        #expect(lock.contains("forgetPrivateChat()"))
        #expect(try Self.source("Shared/Model/AppModel+KeptPlace.swift").contains("if privateChat != nil { place = place.withoutPrivateChat() }"))
    }

    @Test func nothingIsLearnedAndNoWordsAreLogged() throws {
        let model = try Self.source("Shared/Model/AppModel.swift")
        let say = try Self.body("say(_ question: String", in: model)
        let privately = try #require(say.range(of: "await answerPrivateChat(asked")), starts = try #require(say.range(of: "startThread(from: way"))
        #expect(privately.lowerBound < starts.lowerBound)
        let asks = try #require(say.range(of: "asksBeforeKeeping(asked")), keeps = try #require(say.range(of: "answerStories(asked"))
        #expect(asks.lowerBound < keeps.lowerBound)
        #expect(model.contains("PrivateChatKeeps.trimmed(reply, for: question)") && model.contains("case .runAndTell where chat == nil:"))
        #expect(try Self.source("Shared/Model/AppModel+WebSearch.swift").contains("logged(isPrivate ? line.withoutSearchWords : line)"))
        #expect(try Self.source("Shared/Model/AppModel+Sizes.swift").contains("countsSizes: Bool { privateChat == nil"))
        #expect(try Self.source("Shared/Model/AppModel+HomeAbilities.swift").contains("vault.homeAbilityPhone == .adult, privateChat == nil"))
    }

    /// An answer that comes once its conversation has ended is in no other: `remember` looks for the turn itself, and a day
    /// out asked for in a private chat goes with it.
    @Test func anAnswerStaysInTheConversationItWasAskedIn() throws {
        let model = try Self.source("Shared/Model/AppModel.swift")
        let remember = try Self.body("remember(_ id: Exchange.ID", in: model)
        let looks = try #require(remember.range(of: "guard isHere(id) else { return }")), records = try #require(remember.range(of: "conversation.record("))
        #expect(looks.lowerBound < records.lowerBound)
        for (file, answers) in [("CalendarCheck", "answerCalendarCheck("), ("Movement", "answerMovement("), ("MailAsk", "answerMail("), ("HealthPlan", "answerPlan("),
                                ("DayOutAsk", "answerDayOut(")] {
            let body = try Self.body(answers, in: Self.source("Shared/Model/AppModel+\(file).swift"))
            #expect(body.contains("isHere(id) else {"), "\(file)")
        }
        let desks = try Self.body("forgetPrivateDesks(", in: Self.source("Shared/Model/AppModel+PrivateChat.swift"))
        #expect(desks.contains("if dayOuts.isPrivate {") && desks.contains("homePins.askedFor = nil"))
        #expect(try Self.source("Shared/Model/AppModel+NextWeek.swift").contains("case .helped where privateChat != nil, .skip where privateChat != nil:"))
    }

    /// Every question from the conversation says which turn it answers, and an answer is looked at against that before it
    /// marks the conversation, is decided on or is kept. One that came after a lock is sealed before that.
    @Test func anAnswerActsOnlyInTheConversationItWasAskedIn() throws {
        let model = try Self.source("Shared/Model/AppModel.swift"), looks = "guard stillOpen(mark), isSameChat() else { throw LockedMeanwhile() }"
        let say = try Self.body("say(_ question: String", in: model)
        #expect(say.components(separatedBy: "try await ask(").count == 3 && say.components(separatedBy: "away: away, turn: exchange.id,").count == 3)
        let ask = try Self.body("ask(_ question: String", in: model)
        #expect(ask.contains("if let turn, !isHere(turn) { return false }"))
        let seals = try #require(ask.range(of: "fileAway(AwayAnswer(")), marks = try #require(ask.range(of: "threadSawOthers = false"))
        let decides = try #require(ask.range(of: "ActionValidator.decide(action")), keeps = try #require(ask.range(of: "SkillBook.propose("))
        #expect(ask[seals.upperBound..<marks.lowerBound].contains(looks) && ask[marks.upperBound..<decides.lowerBound].contains(looks))
        #expect(ask[decides.upperBound..<keeps.lowerBound].contains(looks))
        let everyday = try Self.body("askEveryday(", in: Self.source("Shared/Model/AppModel+Everyday.swift"))
        #expect(everyday.contains("privateChat?.id == chat && isHere(id)"))
        let sealed = try #require(everyday.range(of: "fileAway(AwayAnswer(")), marked = try #require(everyday.range(of: "threadSawOthers = false"))
        #expect(everyday[sealed.upperBound..<marked.lowerBound].contains(looks))
    }

    /// Nothing outside the conversation is handed it: not Handoff or Spotlight, the watch, the widget or a notification.
    @Test func nothingElseIsToldOfIt() throws {
        for file in try RepositoryRulesTests.swiftFiles(in: ["Shared", "Widget", "Watch", "WatchWidget", "ShareExtension"]) {
            #expect(!file.source.contains("NSUserActivity") && !file.source.contains("CSSearchable"), "\(file.path)")
            let mayName = ["AppModel", "PrivateChat", "AskView", "HomeTalk", "WhatWasSent", "PastFoundRow"].contains { file.path.contains($0) }
            // The page of settings about them, `privateChats`, may be found from anywhere: it holds none.
            if !mayName { #expect(!file.source.replacingOccurrences(of: "privateChats", with: "").contains("privateChat"), "\(file.path)") }
        }
    }
}
