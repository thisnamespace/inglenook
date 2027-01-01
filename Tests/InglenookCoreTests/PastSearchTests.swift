import Foundation
@testable import InglenookCore
import Testing

/// Which AI may be shown what was said before. Everything said is invented.
@Suite("Searching past conversations") struct PastSearchTests {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    static let holiday = "What did we decide about the holiday?"
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }()

    static func policy(_ cloud: CloudVisibility = .full, calendar: CloudVisibility = .full) -> AccessPolicy {
        var policy = AccessPolicy()
        policy.set(Grant(access: .read, cloudVisibility: cloud), for: .conversations)
        policy.set(Grant(access: .read, cloudVisibility: calendar), for: .calendar)
        return policy
    }

    struct Said: Sendable {
        var question: String, reply: String, brain: BrainKind
        var change: @Sendable (inout KeptExchange) -> Void = { _ in }
    }

    /// A conversation as Ask keeps it: what each AI was told is recorded with the access of the time.
    static func thread(_ said: [Said], under policy: AccessPolicy? = policy(), daysAgo: Double = 5) -> KeptThread {
        var conversation = Conversation()
        let at = now.addingTimeInterval(-daysAgo * 86_400)
        let turns = said.map { said in
            if let policy { conversation.record(question: said.question, reply: said.reply, brain: said.brain, policy: policy) }
            var turn = KeptExchange(question: said.question, brain: BrainSettings(kind: said.brain), reply: said.reply,
                                    sentTo: said.brain.leavesDevice ? "api.example.com" : nil, at: at)
            said.change(&turn)
            return turn
        }
        return KeptThread(touchedAt: at, conversation: conversation, exchanges: turns)
    }

    static func shelf(_ threads: KeptThread...) -> ConversationShelf { PastConversationsTests.shelf(threads) }

    static let cornwall = Said(question: "Where shall we go on holiday?", reply: "Cornwall in May, by train.", brain: .claude)
    static let wales = Said(question: "Is a holiday in Wales cheaper?", reply: "Wales is nearer, so yes.", brain: .openAI)

    static func found(_ shelf: ConversationShelf, _ brain: BrainKind, _ policy: AccessPolicy = policy(), question: String = holiday, names: [String] = [],
                      keep: ConversationKeep = .forever) -> PastFound {
        PastSearch.found(question, in: shelf, brain: brain, policy: policy, keep: keep, now: now, names: names, calendar: calendar)
    }

    static func words(_ found: PastFound) -> String { found.items.map { "\($0.title) \($0.detail ?? "")" }.joined(separator: "\n") }

    @Test func offToStartWith() {
        #expect(!Vault.fresh.policy.allows(.read, on: .conversations))
        for kind in BrainKind.allCases { #expect(Self.found(Self.shelf(Self.thread([Self.cornwall])), kind, Vault.fresh.policy).isEmpty, "\(kind)") }
        // On, and still at Nothing for every AI off the device.
        var on = AccessPolicy()
        on.set(Grant(access: .readWrite), for: .conversations)
        #expect(on.grant(for: .conversations).access == .read, "No AI can change one")
        let found = Self.found(Self.shelf(Self.thread([Self.cornwall], under: on)), .claude, on)
        #expect(found.items.isEmpty && found.elsewhere.count == 1)
        #expect(ToolDescriptor.all.allSatisfy { $0.connector != .conversations })
    }

    @Test func aCloudBrainSeesOnlyItsOwnConversations() {
        let shelf = Self.shelf(Self.thread([Self.cornwall]), Self.thread([Self.wales], daysAgo: 2))
        let claude = Self.found(shelf, .claude)
        #expect(Self.words(claude).contains("Cornwall") && !Self.words(claude).contains("Wales"))
        #expect(claude.from.count == 1 && claude.elsewhere.map(\.brain) == [.openAI])
        #expect(PastWords.elsewhere(claude.elsewhere[0], asked: .claude).contains("ChatGPT"))
        #expect(!Self.words(Self.found(shelf, .openAI)).contains("Cornwall"))
        // Apple's, on this device, may look at both.
        let here = Self.words(Self.found(shelf, .onDevice))
        #expect(here.contains("Cornwall") && here.contains("Wales"))
        for turn in Self.found(shelf, .claude).items { #expect(turn.id.hasPrefix("past-") && turn.source == .conversations) }
    }

    /// The AI changed part-way: neither is shown the other's part, nor its question as the title.
    @Test func aConversationWithTwoAIsIsReadTurnByTurn() {
        let shelf = Self.shelf(Self.thread([Self.cornwall, Self.wales]))
        #expect(Self.words(Self.found(shelf, .openAI)).contains("Wales"))
        #expect(!Self.words(Self.found(shelf, .openAI)).contains("Where shall we go"))
        #expect(Self.found(shelf, .claude).items.isEmpty, "The access its part was under wasn't kept")
        #expect(Self.found(shelf, .claude).elsewhere.first?.brain == nil)
    }

    @Test func privateCloudAndOllamaSeeNone() {
        for kind in [BrainKind.privateCloud, .ollama] {
            var said = Self.cornwall
            said.brain = kind
            let found = Self.found(Self.shelf(Self.thread([said])), kind)
            #expect(found.items.isEmpty && found.from.isEmpty && found.elsewhere.count == 1, "\(kind)")
        }
    }

    @Test func healthPastedAndDeletedNeverCome() {
        let changes: [(String, @Sendable (inout KeptExchange) -> Void)] = [
            ("pasted", { $0.pasted = true }), ("a picture", { $0.attached = "A picture" }), ("Siri", { $0.handedOver = true }),
            ("plain code", { $0.plainly = true }), ("eating", { $0.reply += " I made myself sick after dinner." })
        ]
        for brain in [BrainKind.claude, .onDevice] {
            for (name, change) in changes {
                var said = Self.cornwall
                said.brain = brain
                said.change = change
                #expect(Self.found(Self.shelf(Self.thread([said])), brain).items.isEmpty, "\(name), \(brain)")
            }
            var said = Self.cornwall
            said.brain = brain
            var shelf = Self.shelf(Self.thread([said]))
            #expect(!Self.found(shelf, brain).items.isEmpty)
            #expect(Self.found(shelf, brain, keep: .oneDay).isEmpty, "Its time is up")
            shelf.delete(shelf.listed[0].id, now: Self.now)
            #expect(Self.found(shelf, brain).isEmpty)
        }
        // A turn with Apple Health's figures is never on the shelf to start with.
        var health = Self.cornwall
        health.change = { $0.sawHealth = true }
        #expect(Self.found(Self.shelf(Self.thread([health])), .onDevice).isEmpty)
    }

    @Test func aSourceSwitchedOffSinceTakesItsConversationsWithIt() {
        let shelf = Self.shelf(Self.thread([Self.cornwall]))
        #expect(!Self.found(shelf, .claude).items.isEmpty)
        #expect(Self.found(shelf, .claude, Self.policy(calendar: .summary)).items.isEmpty, "It may see less of the calendar now")
        var off = Self.policy()
        off.set(Grant(access: .off), for: .calendar)
        #expect(Self.found(shelf, .claude, off).items.isEmpty)
        // Seeing more now than then is no reason to hold one back.
        #expect(!Self.found(Self.shelf(Self.thread([Self.cornwall], under: Self.policy(calendar: .none))), .claude).items.isEmpty)
        // One from before the access was kept with it.
        #expect(Self.found(Self.shelf(Self.thread([Self.cornwall], under: nil)), .claude).items.isEmpty)
    }

    @Test func familyOnesAreLeftOut() {
        var shelf = Self.shelf(Self.thread([Self.cornwall]))
        shelf.all[0].family = FamilyShelfMark(sharedID: UUID(), fromName: nil, sharedAt: Self.now)
        for kind in [BrainKind.claude, .onDevice] { #expect(Self.found(shelf, kind).isEmpty, "\(kind)") }
    }

    /// "Child B" may be another child by now, so the old labels are put back and the words masked afresh.
    @Test func namesAreTodaysAndNotTheOldLabels() async throws {
        let said = Said(question: "Where shall Percy go on holiday?", reply: "Percy would like Cornwall.", brain: .claude)
        let old = NameMask(labels: ["Child Z": "Percy"])
        let found = Self.found(Self.shelf(Self.thread([said]).labelled(with: old)), .claude, names: ["Percy"])
        #expect(Self.words(found).contains("Percy") && !Self.words(found).contains("Child Z"))

        var vault = Vault.fresh
        vault.policy = Self.policy()
        vault.profiles.people = [FamilyProfile(name: "Percy", stage: .child)]
        let shield = try #require(vault.cloudShield(for: .claude, now: Self.now, calendar: Self.calendar))
        let sent = try await shield.clean(CloudWords(question: Self.holiday, items: found.items), model: { _ in ShieldModelResult(found: []) })
        let text = sent.words.items.map { "\($0.title) \($0.detail ?? "")" }.joined()
        #expect(!text.contains("Percy") && !text.contains("Child Z") && text.contains("Cornwall"))
    }

    @Test func titlesAndDaysHoldsNoWords() throws {
        let policy = Self.policy(.summary)
        let found = Self.found(Self.shelf(Self.thread([Self.cornwall], under: policy)), .claude, policy)
        let item = try #require(ContextGate.filter(found.items, policy: policy, brain: .claude).first)
        #expect(item.detail == nil && item.when != nil && !item.title.contains("Cornwall"))
        #expect(ConnectorManifest.manifest(for: .conversations).label(for: CloudVisibility.summary) == "Titles and days")
        for kind in [BrainKind.privateCloud, .ollama] { #expect(ContextGate.filter(found.items, policy: Self.policy(), brain: kind).isEmpty) }
    }

    @Test func staysInsideItsLimits() {
        let long = String(repeating: "The holiday could be by the sea. ", count: 200)
        func many(_ brain: BrainKind) -> ConversationShelf {
            PastConversationsTests.shelf((0..<6).map { index in
                Self.thread((0..<5).map { Said(question: "Holiday idea \(index) \($0)?", reply: "\(index) \($0) " + long, brain: brain) }, daysAgo: Double(index + 1))
            })
        }
        for (brain, most) in [(BrainKind.claude, PastSearch.turnLimit), (.onDevice, PastSearch.turnLimitHere)] {
            let found = Self.found(many(brain), brain)
            #expect((1...PastSearch.mostTurns).contains(found.items.count) && (1...PastSearch.mostConversations).contains(found.from.count))
            #expect(found.items.allSatisfy { ($0.detail?.count ?? 0) <= most })
            #expect(found.items.reduce(0) { $0 + ($1.detail?.count ?? 0) } <= PastSearch.wholeLimit)
            #expect(Set(found.items.map(\.id)).count == found.items.count)
            // A small window keeps them as they were cut here.
            #expect(ContextShare.fit(found.items, limit: 40) == found.items)
        }
    }

    @Test func aQuestionAboutGranIsNotOne() {
        for question in [Self.holiday, "What did we say about the boiler?", "Remind me what we said about the hoover", "What did you tell me about the boiler last week?",
                         "What did we talk about yesterday?", "Did we decide on the climbing wall?", "You told me a recipe with leeks, what was it?",
                         "What did you say last time about the hoover?", "What did we talk about last time?"] { #expect(PastSearch.isAbout(question), "\(question)") }
        for question in ["What did Gran say about the beach?", "What did Ella say yesterday?", "When was the last time we went to the zoo?", "What did you just say?",
                         "What did we decide at the meeting?", "What did we agree with Gran?", "What's on today?", "What have we got on this week?", "You said Tuesday",
                         "Add what's left to the shopping list", "Who decided to have a dog?", ""] { #expect(!PastSearch.isAbout(question), "\(question)") }
    }

    /// Plain code that answers before any AI leaves these alone.
    @Test func noPlainAnswerTakesIt() {
        for question in [Self.holiday, "What did we say about the boiler?", "What did we talk about yesterday?"] {
            #expect(DiaryQuestion.read(question, after: nil, people: [:], now: Self.now, calendar: Self.calendar) == nil, "\(question)")
            #expect(OwnAnswers.answer(question, gifts: Vault.fresh.gifts, collections: Vault.fresh.collections, profiles: Vault.fresh.profiles, aloud: false) == nil)
        }
    }

    /// Nothing said of what it was about: the day, or the last one. A name is looked for as a name.
    @Test func aDayOrANameFindsOne() {
        let party = Said(question: "Ideas for Ella's party?", reply: "A climbing wall.", brain: .onDevice)
        let boiler = Said(question: "Why is the boiler low?", reply: "It may need topping up.", brain: .onDevice)
        let shelf = Self.shelf(Self.thread([party], daysAgo: 4), Self.thread([boiler], daysAgo: 1))
        #expect(Self.words(Self.found(shelf, .onDevice, question: "What did we talk about last time?")).contains("boiler"))
        #expect(Self.words(Self.found(shelf, .onDevice, question: "What did we talk about yesterday?")).contains("boiler"))
        let ella = Self.words(Self.found(shelf, .onDevice, question: "What did we say about Ella?", names: ["Ella", "Sam"]))
        #expect(ella.contains("climbing") && !ella.contains("boiler"))
        #expect(Self.found(shelf, .onDevice, question: "What did we say about the caravan?").isEmpty)
    }

    /// Rule 4: what someone else wrote, a web page said or a cloud AI answered can't lead to a change made without a tap.
    @Test func othersWordsMakeChangesWait() {
        func waits(_ said: Said, _ brain: BrainKind) -> Bool? { Self.found(Self.shelf(Self.thread([said])), brain).items.first?.fromOthers }
        var invited = Self.cornwall
        invited.change = { $0.sawOthers = true }
        #expect(waits(invited, .claude) == true)
        var web = Self.cornwall
        web.change = { $0.sources = AnswerSource(url: "https://example.com", title: "Trains").map { [$0] } }
        #expect(waits(web, .claude) == true)
        #expect(waits(Self.cornwall, .claude) == false)
        #expect(waits(Self.cornwall, .onDevice) == true, "Claude said it, and Apple's may be let act by itself")
        var own = Self.cornwall
        own.brain = .onDevice
        #expect(waits(own, .onDevice) == false)
    }

    /// The app asks for them only for the person's own question, keeps it out of the everyday lane, and offers one way back.
    @Test func onlyAQuestionOfTheirOwnInAskReadsThem() throws {
        let app = try OutsideClearingSourceTests.source("Shared/Model/AppModel.swift")
        #expect(app.contains("let asksAboutPast = feature == .ask && !handedOver && PastSearch.isAbout(asked)"))
        #expect(app.contains("!aboutBooks && !asksAboutPast"))
        #expect(app.contains("let past = isTurn && feature == .ask && typed && !isEveryday && !aboutHealth && !aboutBooks && about == nil ? lookBack("))
        #expect(app.contains("if vault.policy.allows(.read, on: .conversations), PastSearch.isAbout(question) { return }"))
        // No other way in: not for a skill, the Mac connector, a widget or Siri.
        for file in try RepositoryRulesTests.swiftFiles(in: ["Shared", "Widget", "ShareExtension", "Sources"]) where file.source.contains("PastSearch.found(") {
            #expect(file.path.hasSuffix("PastFoundRow.swift"), "\(file.path)")
        }
    }
}
