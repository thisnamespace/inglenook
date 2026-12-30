import Foundation
import Testing
@testable import InglenookCore

/// Steps and standing from Apple Health. Names, dates and figures are invented.
@Suite("Steps and standing")
struct MovementTests {
    static var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    static func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    /// Wednesday 13 January 2027, 09:00.
    static let now = date("2027-01-13T09:00:00Z")

    static func figures(steps: [String: Int] = ["2027-01-10": 8_000, "2027-01-12": 6_420, "2027-01-13": 3_001],
                        standing: [String: Int] = ["2027-01-12": 9, "2027-01-13": 2]) -> MovementFigures {
        func keyed(_ days: [String: Int]) -> [Date: Int] {
            Dictionary(uniqueKeysWithValues: days.map { (date($0.key + "T00:00:00Z"), $0.value) })
        }
        return MovementFigures(now: now, steps: keyed(steps), standHours: keyed(standing), calendar: utc)
    }

    static func both(cloud: CloudVisibility = .none) -> AccessPolicy {
        var policy = AccessPolicy()
        for id in [ConnectorID.healthSteps, .healthStanding] {
            policy.set(Grant(access: .readWrite, cloudVisibility: cloud, cloudMayAct: true), for: id)
        }
        return policy
    }

    // MARK: Off until switched on

    @Test func aFreshInstallAsksForNothing() {
        let vault = Vault.fresh
        for id in [ConnectorID.health, .healthSteps, .healthStanding] {
            #expect(vault.policy.grant(for: id).access == .off)
            #expect(!vault.policy.allows(.read, on: id))
        }
        #expect(vault.movement == .off)
        #expect(vault.movement.stepGoal == nil && !vault.movement.walkNudge && !vault.movement.standReminders)
        #expect(vault.movement.listings.isEmpty)
        #expect(vault.networkGuard.allowedHosts.isEmpty)
        #expect(Self.plan(vault.movement, stepsOn: false, standingOn: false).isEmpty)
        // Not even with the sources on: each nudge has a switch of its own.
        #expect(Self.plan(vault.movement).isEmpty)
    }

    @Test func eachIsSwitchedOnApartFromNutritionAndTheOther() {
        for id in [ConnectorID.health, .healthSteps, .healthStanding] {
            var policy = AccessPolicy()
            policy.set(Grant(access: .read), for: id)
            #expect(policy.enabledConnectors == [id])
        }
    }

    @Test func theyReachNoHostWriteNothingAndHaveNoAction() {
        for id in [ConnectorID.healthSteps, .healthStanding] {
            let manifest = ConnectorManifest.manifest(for: id)
            #expect(manifest.hosts.isEmpty && !manifest.userSuppliedHost)
            #expect(manifest.maxAccess == .read)
            #expect(ToolDescriptor.all.allSatisfy { $0.connector != id })
        }
        #expect(NetworkGuard(policy: Self.both(), brain: .onDevice).allowedHosts.isEmpty)
    }

    /// The app asks iOS only as a source is switched on, by itself or with others ticked, and for those kinds alone. It
    /// can't be built here, so this reads its source, as `OutsideClearingSourceTests` does.
    @Test func theAppAsksHealthOnlyAsASourceIsSwitchedOn() throws {
        let files = try RepositoryRulesTests.swiftFiles(in: RepositoryRulesTests.appFolders)
        let asking = files.filter { $0.source.contains("HealthMovementStore.requestAccess(") }
        #expect(asking.map { ($0.path as NSString).lastPathComponent } == ["AppModel+Movement.swift"])
        let opening = files.filter { $0.source.contains("openMovement(") }.map { ($0.path as NSString).lastPathComponent }
        #expect(Set(opening) == ["AppModel+Movement.swift", "AppModel+Connections.swift", "AppModel.swift"])
        let grant = try #require(OutsideClearingSourceTests.body(of: "func saveGrant(", in: OutsideClearingSourceTests.source(OutsideClearingSourceTests.model)))
        #expect(grant.contains("openMovement([id])"))
        let run = try #require(OutsideClearingSourceTests.body(of: "func switchOn(", in: OutsideClearingSourceTests.source("Shared/Model/AppModel+Connections.swift")))
        #expect(run.contains("openMovement(kinds)"))
    }

    @Test func onlyForTheAdultWhoseDeviceItIs() throws {
        var book = ProfileBook.empty
        #expect(HealthNutrition.person(in: book) == nil)
        let child = try book.addProfile(named: "Percy", stage: .child)
        let adult = try book.addProfile(named: "Robin")
        book.owner = child.id
        #expect(HealthNutrition.person(in: book) == nil)
        #expect(HealthNutrition.problem(in: book) != nil)
        book.owner = adult.id
        #expect(HealthNutrition.person(in: book)?.id == adult.id)
        // Every read in the app goes through that one test.
        let app = try OutsideClearingSourceTests.source("Shared/Model/AppModel+Movement.swift")
        let on = try #require(OutsideClearingSourceTests.body(of: "func movementOn(", in: app))
        #expect(on.contains("HealthNutrition.person(in:"))
        let read = try #require(OutsideClearingSourceTests.body(of: "func readMovement(", in: app))
        #expect(read.contains("stepsOn || standingOn"))
    }

    // MARK: Never copied

    @Test func theFiguresCannotBeWritten() {
        #expect(!((Self.figures() as Any) is any Encodable))
        #expect(!((MovementDay(day: Self.now, steps: 3_001) as Any) is any Encodable))
    }

    /// Everything that is written or goes anywhere, from a vault with it all on: no figure, and the goal
    /// in the vault alone.
    @Test func noFigureIsInTheVaultTheWidgetFileOrWhatTravels() throws {
        var vault = Vault(policy: Self.both(), briefing: BriefingSettings(level: .details, hour: 7, minute: 0))
        vault.policy.set(Grant(access: .read), for: .calendar)
        vault.movement = MovementSettings(stepGoal: 9_500, walkNudge: true, standReminders: true)
        var conversation = Conversation()
        conversation.record(question: "How many steps?", reply: "3,001 steps so far today.", brain: .onDevice, policy: vault.policy, sawHealth: true)
        vault.keptThread = KeptThread(touchedAt: Self.now, conversation: conversation,
                                      exchanges: [KeptExchange(question: "How many steps?", reply: "3,001 steps so far today.", sawHealth: true)])
        let whole = String(decoding: try JSONEncoder().encode(vault), as: UTF8.self)
        #expect(!whole.contains("3,001") && !whole.contains("How many steps"))
        #expect(whole.contains("9500"))

        #expect(vault.forAnotherDevice().movement == .off)
        let outside = String(decoding: try JSONEncoder().encode(vault.lockScreenSettings), as: UTF8.self)
        let travelling = try vault.ownDeviceRecords().values.map { String(decoding: $0, as: UTF8.self) }.joined()
        for text in [outside, travelling] {
            #expect(!text.contains("9500") && !text.contains("stepGoal") && !text.contains("3,001"))
        }
        #expect(OwnDeviceSection(rawValue: "movement") == nil)
        #expect(NeverOutside.Kind.allCases.contains(.health))
    }

    /// The Board, the widget and what is shared with the family are built from files that never name them.
    @Test func theBoardTheWidgetAndTheFamilyNeverNameThem() throws {
        let files = try RepositoryRulesTests.swiftFiles(in: ["Widget", "Shared/Briefing", "Shared/Intents", "ShareExtension", "Sources/InglenookCore/Family",
                                                            "Sources/InglenookCore/Sync", "Sources/InglenookCore/Connector"])
        let board = try RepositoryRulesTests.swiftFiles(in: ["Shared/Views"]).filter { $0.path.contains("Board") }
        #expect(!files.isEmpty && !board.isEmpty)
        for file in files + board {
            for word in ["MovementFigures", "movement.figures", "HealthMovementStore", "HomeMovementCard", "healthSteps", "stepGoal"] {
                #expect(!file.source.contains(word), "\(file.path) names \(word)")
            }
        }
    }

    // MARK: What the person chose

    @Test func aVaultFromBeforeOpensWithNothingChosen() throws {
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(Vault.fresh)) as? [String: Any])
        json["movement"] = nil
        let opened = try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(opened.movement == .off)
        // One this build can't read is nothing chosen, and the vault still opens.
        json["movement"] = "later"
        #expect(try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: json)).movement == .off)
        json["movement"] = ["stepGoal": 7_000, "walkNudge": "maybe"]
        let part = try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: json)).movement
        #expect(part.stepGoal == 7_000 && !part.walkNudge)
    }

    @Test func whatIsChosenIsKeptListedAndStaysThroughARestore() throws {
        var vault = Vault.fresh
        vault.movement = MovementSettings(stepGoal: 8_000, walkNudge: true, walkAt: 15 * 60 + 30, standReminders: true)
        let back = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
        #expect(back.movement == vault.movement)
        #expect(back.movement.listings == ["Step goal: 8,000 a day", "An afternoon nudge at 15:30", "Reminders to stand, 10:00 to 17:00, Monday to Friday"])
        #expect(vault.restoring(.fresh).movement == vault.movement)
        vault.movement.setStepGoal(nil)
        #expect(vault.movement.stepGoal == nil && vault.movement.listings.count == 2)
    }

    @Test func whatIsChosenStaysInsideItsLimits() {
        var settings = MovementSettings(stepGoal: 5, walkAt: 6 * 60, standFrom: 2 * 60, standUntil: 24 * 60, standEvery: 7, standDays: [0, 3, 9])
        #expect(settings.stepGoal == 1_000 && settings.walkAt == 12 * 60)
        #expect(settings.standFrom == 7 * 60 && settings.standUntil == 21 * 60 + 30)
        #expect(settings.standEvery == 60 && settings.standDays == [3])
        settings.setStandHours(from: 12 * 60, until: 9 * 60)
        #expect(settings.standUntil == settings.standFrom)
        settings.setStepGoal(1_000_000)
        #expect(settings.stepGoal == 50_000)
    }

    // MARK: Words

    @Test func nothingToShowIsNeverSaidAsNone() {
        #expect(MovementDay(day: Self.now, steps: 0, standHours: 0) == MovementDay(day: Self.now))
        let empty = Self.figures(steps: ["2027-01-13": 0], standing: [:])
        #expect(!empty.hasSteps && !empty.hasStandHours && empty.days.count == 7)
        #expect(MovementWords.steps(empty.days.last?.steps) == "No steps to show")
        #expect(MovementWords.standHours(nil) == "No stand hours to show")
        for about in [MovementQuestion.About.steps, .standing, .both] {
            for span in [MovementQuestion.Span.today, .yesterday, .week] {
                let words = Self.answer(MovementQuestion(about: about, span: span), empty, goal: 8_000)
                #expect(words?.contains("to show") == true)
                #expect(words?.contains("Health app") == true)
                #expect(words?.contains("0 steps") == false && words?.contains("0 stand") == false)
            }
        }
        let shown = MovementBrief.items(empty, goal: nil, stepsOn: true, standingOn: true, now: Self.now, calendar: Self.utc)
        #expect(shown.allSatisfy { $0.detail?.contains("not the same as none done") == true })
    }

    @Test func figuresAreWordedPlainly() {
        #expect([0, 7, 999, 1_000, 12_345, 1_234_567].map(MovementWords.number) == ["0", "7", "999", "1,000", "12,345", "1,234,567"])
        #expect(MovementWords.steps(1) == "1 step")
        #expect(MovementWords.standHours(1) == "1 stand hour")
        #expect(MovementWords.goalLine(3_001, goal: nil) == nil)
        #expect(MovementWords.goalLine(3_001, goal: 8_000) == "Goal: 8,000")
        #expect(MovementWords.goalLine(8_000, goal: 8_000) == "Goal of 8,000 reached")
        #expect(MovementWords.goalLine(nil, goal: 8_000) == "Goal: 8,000")
    }

    // MARK: Asked in Ask, with no brain

    static func answer(_ question: MovementQuestion, _ figures: MovementFigures = figures(), goal: Int? = nil, stepsOn: Bool = true,
                       standingOn: Bool = true) -> String? {
        MovementAnswer.words(question, figures: figures, goal: goal, stepsOn: stepsOn, standingOn: standingOn, now: now, calendar: utc)
    }

    @Test func questionsAreReadByPlainCode() {
        let read = { MovementQuestion.read($0) }
        #expect(read("How am I doing this week?") == MovementQuestion(about: .both, span: .week))
        #expect(read("How many steps have I done?") == MovementQuestion(about: .steps, span: .today))
        #expect(read("how many steps did I do yesterday") == MovementQuestion(about: .steps, span: .yesterday))
        #expect(read("What are my steps over the last 7 days?") == MovementQuestion(about: .steps, span: .week))
        #expect(read("How many stand hours have I got so far today?") == MovementQuestion(about: .standing, span: .today))
        let steps = MovementQuestion(about: .steps, span: .today)
        #expect(MovementQuestion.read("And yesterday?", after: steps) == MovementQuestion(about: .steps, span: .yesterday))
        #expect(MovementQuestion.read("What about standing?", after: steps) == MovementQuestion(about: .standing, span: .today))
    }

    @Test func anythingElseIsLeftToTheUsualWay() {
        for text in ["How am I doing?", "What's on this week?", "How many steps has Ella done?", "Break this into steps", "And Saturday?",
                     "How many steps are in the recipe?", "Add a walk tomorrow at 10", "How many steps did I do last week?", "And yesterday?",
                     "How many steps have I done? And what's on?"] {
            #expect(MovementQuestion.read(text) == nil, "\(text)")
        }
        #expect(MovementQuestion.read("And Saturday?", after: MovementQuestion(about: .steps, span: .today)) == nil)
        #expect(MovementQuestion.read("And?", after: MovementQuestion(about: .steps, span: .today)) == nil)
    }

    @Test func theAnswerIsKindAndSaysWhatIsThere() {
        #expect(Self.answer(.init(about: .steps, span: .today)) == "3,001 steps so far today.")
        #expect(Self.answer(.init(about: .steps, span: .today), goal: 8_000) == "3,001 steps so far today. Your goal is 8,000.")
        #expect(Self.answer(.init(about: .steps, span: .yesterday), goal: 6_000) == "6,420 steps yesterday. That's your goal of 6,000 reached.")
        #expect(Self.answer(.init(about: .both, span: .week), goal: 8_000)
                == "17,421 steps over the last 7 days, about 5,807 a day. You reached your goal of 8,000 on 1 day. About 6 stand hours a day over the last 7 days.")
        #expect(Self.answer(.init(about: .both, span: .today), standingOn: false) == "3,001 steps so far today.")
        #expect(Self.answer(.init(about: .standing, span: .today), standingOn: false) == nil)
        // Never how far short, a run of days, or a word of blame.
        for span in [MovementQuestion.Span.today, .yesterday, .week] {
            let words = (Self.answer(.init(about: .both, span: span), goal: 50_000) ?? "").lowercased()
            for blame in ["only", "short", "missed", "failed", "streak", "in a row", "behind", "should", "less than"] {
                #expect(!words.contains(blame), "\(words)")
            }
        }
    }

    // MARK: Brains

    @Test func onlyApplesOnDeviceBrainIsShownThem() {
        // Whatever is asked for, on every brain there is.
        for cloud in CloudVisibility.allCases {
            let policy = Self.both(cloud: cloud)
            let items = MovementBrief.items(Self.figures(), goal: 8_000, stepsOn: true, standingOn: true, now: Self.now, calendar: Self.utc)
            #expect(items.count == 2)
            #expect(Set(items.map(\.source)).isSubset(of: MovementBrief.sources))
            for brain in BrainKind.allCases {
                let seen = ContextGate.filter(items, policy: policy, brain: brain)
                #expect(seen == (brain == .onDevice ? items : []), "\(brain)")
            }
            for id in MovementBrief.sources {
                #expect(policy.cloudVisibility(for: id, yourKey: true) == .none)
                #expect(policy.cloudVisibility(for: id, yourKey: false) == .none)
                #expect(ConnectorManifest.manifest(for: id).cloudVisibilityChoices == [.none])
            }
        }
    }

    @Test func theBrainIsShownEachDayWithinTheLengthItReads() throws {
        let full = Dictionary(uniqueKeysWithValues: (7...13).map { ("2027-01-" + ($0 < 10 ? "0\($0)" : "\($0)"), 40_000 + $0) })
        let items = MovementBrief.items(Self.figures(steps: full), goal: 50_000, stepsOn: true, standingOn: false, now: Self.now, calendar: Self.utc)
        let item = try #require(items.first)
        #expect(ContextShare.fit(items, limit: 40) == items, "Cut short")
        #expect(item.detail?.contains("Tue 40,012, today so far 40,013. Daily goal 50,000") == true)
    }

    @Test func theFiguresGoOnlyWithAQuestionAboutThem() {
        for text in ["How many steps should I aim for given my steps?", "Have I stood up enough today?", "Am I active enough?", "How am I doing?",
                     "Tell me how active I've been lately"] {
            #expect(MovementQuestion.isAbout(text), "\(text)")
        }
        for text in ["What's on tomorrow?", "Remind me to check my steps", "Add a walk on Tuesday", "Is that good?", "Break this into steps"] {
            #expect(!MovementQuestion.isAbout(text), "\(text)")
        }
        #expect(MovementQuestion.isAbout("Is that good?", followsHealth: true))
        #expect(!MovementQuestion.isAbout("What's on tomorrow?", followsHealth: true))
        #expect(!MovementQuestion.isAbout("Add that to my calendar", followsHealth: true))
    }

    @Test func anAnswerFromThemProposesNothing() {
        var reply = BrainReply(reply: "You're at 3,001.", actions: [ProposedAction(tool: "calendar.create", arguments: ["title": "3,001 steps"])],
                               skills: [], memories: ["Sam walked 3,001 steps"], mentions: ["e1"])
        #expect(reply.proposesSomething)
        #expect(reply.wordsOnly == BrainReply(reply: "You're at 3,001.", mentions: ["e1"]))
        #expect(!reply.wordsOnly.proposesSomething)
        reply = BrainReply(reply: "Fine.")
        reply.unreadActions = 1
        #expect(reply.proposesSomething && reply.wordsOnly.unreadActions == 0)
        // The app does it before anything proposed is looked at.
        let ask = try? OutsideClearingSourceTests.body(of: "    func ask(_ question: String", in: OutsideClearingSourceTests.source(OutsideClearingSourceTests.model))
        let cut = ask?.range(of: "reply = reply.wordsOnly"), read = ask?.range(of: "MailRule.actions(in: reply")
        #expect(cut != nil && read != nil && cut!.upperBound < read!.lowerBound)
    }

    // MARK: A conversation that holds them

    static func thread() -> Conversation {
        var conversation = Conversation()
        conversation.record(question: "What's on Saturday?", reply: "Swimming for Ella.", brain: .onDevice, policy: both())
        conversation.record(question: "How many steps?", reply: "3,001 steps so far today.", brain: .onDevice, policy: both(), sawHealth: true)
        conversation.record(question: "And Sunday?", reply: "Nothing on.", brain: .onDevice, policy: both())
        return conversation
    }

    @Test func noOtherBrainEverGetsTheConversation() {
        for brain in BrainKind.allCases where brain != .onDevice {
            for about in [true, false] { #expect(Self.thread().history(brain: brain, policy: Self.both(), aboutHealth: about).isEmpty) }
            // A turn can't be put down as another brain's with the figures in it.
            var conversation = Conversation()
            conversation.record(question: "How many steps?", reply: "3,001 steps.", brain: brain, policy: Self.both(), sawHealth: true)
            #expect(conversation.isEmpty)
            // Asking that brain next starts afresh.
            var next = Self.thread()
            next.record(question: "Hello", reply: "Hello.", brain: brain, policy: Self.both())
            #expect(next.turns.map(\.text) == ["Hello", "Hello."])
        }
        // Nor the same brain once the access has changed.
        #expect(Self.thread().history(brain: .onDevice, policy: AccessPolicy(), aboutHealth: true).isEmpty)
    }

    @Test func theOnDeviceBrainGetsThoseTurnsOnlyForAQuestionAboutThem() {
        #expect(Self.thread().history(brain: .onDevice, policy: Self.both(), aboutHealth: true).count == 6)
        let other = Self.thread().history(brain: .onDevice, policy: Self.both())
        #expect(other.count == 4 && !other.contains { $0.text.contains("steps") })
    }

    @Test func theTurnsWithFiguresAreNeverKept() throws {
        let exchanges = [KeptExchange(question: "What's on Saturday?", reply: "Swimming for Ella."),
                         KeptExchange(question: "How many steps?", reply: "3,001 steps so far today.", sawHealth: true)]
        let kept = KeptThread(touchedAt: Self.now, conversation: Self.thread(), exchanges: exchanges)
        #expect(kept.exchanges.map(\.question) == ["What's on Saturday?"])
        #expect(kept.conversation.turns.count == 4)
        // Encoded on its own, too, and whatever was done to it since.
        let mapped = Self.thread().mappingText { $0.uppercased() }
        for data in [try JSONEncoder().encode(kept), try JSONEncoder().encode(Self.thread()), try JSONEncoder().encode(mapped)] {
            let text = String(decoding: data, as: UTF8.self)
            #expect(!text.contains("3,001") && !text.localizedCaseInsensitiveContains("how many steps"))
        }
        // A thread of nothing else leaves nothing to keep, so no past conversation is made of it.
        var only = Conversation()
        only.record(question: "How many steps?", reply: "3,001.", brain: .onDevice, policy: Self.both(), sawHealth: true)
        #expect(KeptThread(touchedAt: Self.now, conversation: only, exchanges: [exchanges[1]]).isEmpty)
        // What was kept before this was added still opens, brain and access with it.
        let back = try JSONDecoder().decode(Conversation.self, from: JSONEncoder().encode(Self.thread()))
        #expect(back.brain == .onDevice && back.policy == Self.both() && back.turns.count == 4)
    }

    @Test func continueInClaudeNeverHoldsThem() async throws {
        let items = MovementBrief.items(Self.figures(), goal: 8_000, stepsOn: true, standingOn: true, now: Self.now, calendar: Self.utc)
        let plain = Handover.make(question: "What shall we do?", conversation: Self.thread(), context: items, policy: Self.both(cloud: .full))
        let shielded = try await Handover.make(question: "What shall we do?", conversation: Self.thread(), context: items,
                                               policy: Self.both(cloud: .full), shield: Vault.fresh.appShield()) { _ in ShieldModelResult(found: []) }
        for made in [plain, shielded] {
            #expect(!made.text.contains("3,001") && !made.text.contains("How many steps") && !made.text.contains("Steps of the person"))
            #expect(made.sources.isEmpty)
        }
    }

    // MARK: Nudges

    static func plan(_ settings: MovementSettings, stepsOn: Bool = true, standingOn: Bool = true, today: Int? = 3_001, level: BriefingLevel = .summary,
                     events: [FamilyEvent] = [], room: Int = 24, now: Date = now) -> [MovementNudge] {
        MovementNudges.plan(settings, stepsOn: stepsOn, standingOn: standingOn, today: today, level: level, events: events, owner: ["Robin", "Rob"],
                            room: room, now: now, calendar: utc)
    }

    static func event(_ start: String, _ end: String, person: String? = nil, allDay: Bool = false) -> FamilyEvent {
        FamilyEvent(id: start, title: "Dentist", start: date(start), end: date(end), isAllDay: allDay, calendarID: "c", person: person)
    }

    static let walking = MovementSettings(stepGoal: 8_000, walkNudge: true, walkAt: 15 * 60)
    static let standing = MovementSettings(standReminders: true, standFrom: 10 * 60, standUntil: 12 * 60)

    @Test func oneWalkADayIsPlannedAheadAndNotOnceTheGoalIsReached() {
        let plan = Self.plan(Self.walking)
        #expect(plan.count == 7 && plan.allSatisfy { $0.kind == .walk })
        #expect(plan.first?.fire == Self.date("2027-01-13T15:00:00Z"))
        #expect(Self.plan(Self.walking, today: 8_000).first?.fire == Self.date("2027-01-14T15:00:00Z"))
        // Nothing to show is not reached, and neither is a goal nobody set.
        #expect(Self.plan(Self.walking, today: nil).count == 7)
        #expect(Self.plan(MovementSettings(walkNudge: true), today: 90_000).count == 7)
        #expect(Self.plan(Self.walking, now: Self.date("2027-01-13T15:00:00Z")).count == 6)
        #expect(Self.plan(Self.walking, stepsOn: false).isEmpty)
    }

    @Test func remindersToStandKeepToTheHoursAndDaysChosen() {
        let plan = Self.plan(Self.standing)
        // Wednesday to Friday, then Monday and Tuesday, three a day.
        #expect(plan.count == 15 && plan.allSatisfy { $0.kind == .stand })
        #expect(plan.prefix(4).map(\.fire) == ["2027-01-13T10:00:00Z", "2027-01-13T11:00:00Z", "2027-01-13T12:00:00Z", "2027-01-14T10:00:00Z"].map(Self.date))
        #expect(plan.dropLast().allSatisfy { !$0.body.contains("Open Inglenook") })
        #expect(plan.last?.body.hasSuffix("Open Inglenook to keep these coming.") == true)
        #expect(Self.plan(Self.standing, standingOn: false).isEmpty)
        var noDays = Self.standing
        for day in 1...7 { noDays.setStandDay(day, false) }
        #expect(Self.plan(noDays).isEmpty)
    }

    @Test func neitherComesInTheQuietHours() {
        let late = MovementSettings(walkNudge: true, walkAt: 23 * 60, standReminders: true, standFrom: 0, standUntil: 24 * 60, standEvery: 30, standDays: Set(1...7))
        let hours = Self.plan(late, now: Self.date("2027-01-13T00:00:00Z")).map { Self.utc.component(.hour, from: $0.fire) }
        #expect(!hours.isEmpty)
        #expect(hours.allSatisfy { $0 >= NudgeBuilder.quietUntilHour && $0 < NudgeBuilder.quietFromHour })
    }

    @Test func anEventOfTheirsIsLeftAlone() {
        func first(_ events: [FamilyEvent]) -> Date? { Self.plan(Self.standing, events: events).first?.fire }
        let ten = Self.date("2027-01-13T10:00:00Z"), eleven = Self.date("2027-01-13T11:00:00Z")
        #expect(first([Self.event("2027-01-13T09:30:00Z", "2027-01-13T11:00:00Z")]) == eleven)
        #expect(first([Self.event("2027-01-13T09:30:00Z", "2027-01-13T10:30:00Z", person: "robin")]) == eleven)
        // Someone else's, all day, or not happening.
        #expect(first([Self.event("2027-01-13T09:30:00Z", "2027-01-13T10:30:00Z", person: "Ella")]) == ten)
        #expect(first([Self.event("2027-01-13T00:00:00Z", "2027-01-14T00:00:00Z", allDay: true)]) == ten)
        var cancelled = Self.event("2027-01-13T09:30:00Z", "2027-01-13T10:30:00Z")
        cancelled.cancelled = true
        #expect(first([cancelled]) == ten)
        // The walk too, that day only.
        let walk = Self.plan(Self.walking, events: [Self.event("2027-01-13T14:30:00Z", "2027-01-13T16:00:00Z")])
        #expect(walk.first?.fire == Self.date("2027-01-14T15:00:00Z") && walk.count == 6)
    }

    @Test func aNudgeHoldsNoFigureAndSaysNothingAboutSitting() {
        #expect(Self.plan(Self.walking).first?.title == "Fancy a walk?")
        for nudge in Self.plan(Self.walking) + Self.plan(Self.standing) {
            let words = nudge.title + " " + nudge.body
            #expect(words.rangeOfCharacter(from: .decimalDigits) == nil)
            for word in ["sitting", "sat ", "steps", "goal", "Health", "should", "Dentist"] { #expect(!words.contains(word)) }
            #expect(LockScreenItem(notificationID: LockScreenItem.movementPrefix + nudge.key) == .nudge)
        }
        for preview in [NotificationPreview.walk, .stand] { #expect(!preview.placeholder.localizedCaseInsensitiveContains("health")) }
        // The same at each level that sends any, and none with the briefing off.
        #expect(Self.plan(Self.walking, level: .details) == Self.plan(Self.walking, level: .summary))
        #expect(Self.plan(Self.walking, level: .off).isEmpty && Self.plan(Self.standing, level: .off).isEmpty)
    }

    @Test func theyTakeOnlyTheRoomCheckInsLeave() {
        #expect(MovementNudges.room(besideAsks: CheckInPlanner.budget) == 0)
        #expect(MovementNudges.room(besideAsks: CheckInPlanner.budget + 5) == 0)
        #expect(MovementNudges.room(besideAsks: CheckInPlanner.budget - 3) == 3)
        let everything = MovementSettings(walkNudge: true, standReminders: true, standFrom: 7 * 60, standUntil: 21 * 60, standEvery: 30, standDays: Set(1...7))
        for asks in 0...CheckInPlanner.budget {
            let room = MovementNudges.room(besideAsks: asks)
            let plan = Self.plan(everything, room: room)
            #expect(plan.count <= room && asks + plan.count <= CheckInPlanner.budget)
        }
        #expect(Self.plan(everything, room: 0).isEmpty)
        // The one a day comes before the many.
        #expect(Self.plan(everything, room: 3).allSatisfy { $0.kind == .walk })
        #expect(Set(Self.plan(everything).map(\.key)).count == Self.plan(everything).count)
    }

    /// These are cut to the room before the check-ins' asks go to iOS, and none is planned without asking for the room.
    @Test func theAppMakesRoomBeforeTheAsksGoToIOS() throws {
        let sync = try #require(OutsideClearingSourceTests.body(of: "func syncCheckIns() async", in: OutsideClearingSourceTests.source("Shared/Model/AppModel+CheckIns.swift")))
        let room = try #require(sync.range(of: "syncMovement()"))
        let asks = try #require(sync.range(of: "CheckInScheduler.reschedule("))
        #expect(room.upperBound < asks.lowerBound)
        let plan = try #require(OutsideClearingSourceTests.body(of: "func syncMovement() async", in: OutsideClearingSourceTests.source("Shared/Model/AppModel+Movement.swift")))
        #expect(plan.contains("MovementNudges.room(besideAsks: plannedCheckInAsks("))
        #expect(try OutsideClearingSourceTests.source("Shared/Model/MovementScheduler.swift").contains("prefix = LockScreenItem.movementPrefix"))
    }
}
