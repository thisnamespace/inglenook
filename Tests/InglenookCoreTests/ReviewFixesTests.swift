import Foundation
import Testing
@testable import InglenookCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The review of 14 Dec 2026: the rules behind the lock setting, the Sent log's summary, Ask's
/// starters and shortcuts, the first-run list and the key check. Everything here is invented.
@Suite("Review fixes")
struct ReviewFixesTests {
    static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    /// 15 Mar 2027, 12:00 UTC.
    static let now = Date(timeIntervalSince1970: 1_805_112_000)

    // MARK: The lock setting

    @Test func aNewInstallLocksAtOnce() {
        #expect(Vault.fresh.app.lockAfter == .atOnce)
        #expect(LockDelay.atOnce.mustLock(awayFor: 0))
        #expect(LockDelay.atOnce.mustLock(awayFor: 0.2))
    }

    @Test func aGraceEndsWhenItsTimeIsUp() {
        #expect(!LockDelay.oneMinute.mustLock(awayFor: 59))
        #expect(LockDelay.oneMinute.mustLock(awayFor: 60))
        #expect(!LockDelay.fiveMinutes.mustLock(awayFor: 299))
        #expect(LockDelay.fiveMinutes.mustLock(awayFor: 300))
    }

    @Test(arguments: LockDelay.allCases)
    func aTimeThatCantBeTrustedLocks(delay: LockDelay) {
        #expect(delay.mustLock(awayFor: -1))
        #expect(delay.mustLock(awayFor: .nan))
        #expect(delay.mustLock(awayFor: .infinity))
    }

    @Test func noGraceIsLongerThanFiveMinutes() {
        #expect(LockDelay.allCases.map(\.seconds).max() == 300)
    }

    @Test func theLockSettingSurvivesTheVault() throws {
        var vault = Vault()
        vault.app.lockAfter = .fiveMinutes
        vault.app.setupHidden = true
        let read = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
        #expect(read.app == vault.app)
    }

    @Test func anOlderVaultLocksAtOnceAndShowsTheList() throws {
        let read = try JSONDecoder().decode(Vault.self, from: Data(#"{"version":1}"#.utf8))
        #expect(read.app == .standard)
    }

    @Test func aLockChoiceFromANewerBuildFallsBackToAtOnce() throws {
        let newer = Data(#"{"version":1,"app":{"lockAfter":"oneHour","setupHidden":true}}"#.utf8)
        let read = try JSONDecoder().decode(Vault.self, from: newer)
        #expect(read.app.lockAfter == .atOnce)
        #expect(read.app.setupHidden)
    }

    // MARK: Words for the lock screen

    @Test func aVaultThatWontOpenSaysSoInWords() {
        let message = VaultError.cannotOpen.localizedDescription
        #expect(message == "Inglenook's data on this device can't be opened with this device's key.")
        #expect(!VaultError.wrongKeySize.localizedDescription.contains("VaultError"))
    }

    // MARK: The Sent log

    static func sent(_ host: String, hoursAgo: Double, _ sources: [ConnectorID] = []) -> EgressRecord {
        EgressRecord(date: now.addingTimeInterval(-hoursAgo * 3600), host: host, purpose: "Ask", sources: sources, bytesSent: 10)
    }

    @Test func anEmptyWeekSaysNothingWasSent() {
        let old = [Self.sent("api.anthropic.com", hoursAgo: 24 * 8, [.calendar])]
        #expect(LedgerSummary.recent(old, now: Self.now).text == "Nothing sent in the last 7 days.")
        #expect(LedgerSummary.recent([], now: Self.now).sends == 0)
    }

    @Test func oneHostIsNamedWithItsSources() {
        let ledger = [
            Self.sent("api.anthropic.com", hoursAgo: 1, [.reminders, .calendar]),
            Self.sent("api.anthropic.com", hoursAgo: 30, [.calendar]),
            Self.sent("api.anthropic.com", hoursAgo: 24 * 9, [.photos])
        ]
        #expect(LedgerSummary.recent(ledger, now: Self.now).text
                == "In the last 7 days: 2 sends, all to api.anthropic.com. Shared: Calendars, Reminders.")
    }

    @Test func severalHostsAreListedBusiestFirst() {
        let ledger = [
            Self.sent("Apple Maps", hoursAgo: 2), Self.sent("api.openai.com", hoursAgo: 3),
            Self.sent("api.openai.com", hoursAgo: 4)
        ]
        let summary = LedgerSummary.recent(ledger, now: Self.now)
        #expect(summary.hosts == ["api.openai.com", "Apple Maps"])
        #expect(summary.text == "In the last 7 days: 3 sends, to 2 places: api.openai.com, Apple Maps. No sources went with them.")
    }

    @Test func aSingleSendReadsAsOne() {
        let summary = LedgerSummary.recent([Self.sent("api.anthropic.com", hoursAgo: 1)], now: Self.now)
        #expect(summary.text == "In the last 7 days: 1 send, to api.anthropic.com. No sources went with them.")
    }

    @Test func theLogIsGroupedByDayNewestFirst() {
        let ledger = [
            Self.sent("a", hoursAgo: 1), Self.sent("b", hoursAgo: 2), Self.sent("c", hoursAgo: 30)
        ]
        let days = LedgerSummary.byDay(ledger, calendar: Self.utc)
        #expect(days.map { $0.records.map(\.host) } == [["a", "b"], ["c"]])
        #expect(days.first?.day == Self.utc.startOfDay(for: Self.now))
    }

    // MARK: Ask's starters and shortcuts

    static func policy(_ on: [ConnectorID]) -> AccessPolicy {
        var policy = AccessPolicy()
        for id in on { policy.set(Grant(access: .read), for: id) }
        return policy
    }

    @Test func aFreshInstallHasNoStarters() {
        #expect(AskStarters.questions(policy: AccessPolicy()).isEmpty)
    }

    @Test func startersFollowWhatIsOn() {
        #expect(AskStarters.questions(policy: Self.policy([.reminders])) == ["What's left to do today?"])
        let all = AskStarters.questions(policy: Self.policy([.calendar, .reminders, .photos]))
        #expect(all.count == 4)
        #expect(all.first == "What's on this week?")
    }

    @Test(arguments: [
        ("clean up my photos", AskShortcut.cleanUpPhotos),
        ("Can you delete duplicate pictures?", .cleanUpPhotos),
        ("Tidy the screenshots", .cleanUpPhotos),
        ("find photos of the dog", .findPhotos),
        ("Show me screenshots from last week", .findPhotos),
        ("tidy my calendar", .tidy),
        ("Are there duplicate events?", .tidy),
        ("Clean up my inbox", .cleanUpMail),
        ("Unsubscribe me from these newsletters", .cleanUpMail),
        ("Show me the dates in my email", .mailDates),
        ("Pin this photo to the kitchen", .pinAtHome)
    ] as [(String, AskShortcut)])
    func aQuestionAboutAScreenOffersIt(question: String, shortcut: AskShortcut) {
        #expect(AskShortcut.match(question) == shortcut)
    }

    @Test(arguments: ["What's on this week?", "Add swimming on Tuesday at 5", "Delete the dentist event", "Who took the photo?"])
    func otherQuestionsOfferNothing(question: String) {
        #expect(AskShortcut.match(question) == nil)
    }

    @Test func aShortcutNeedsItsSourceOn() {
        #expect(!AskShortcut.cleanUpPhotos.isAvailable(policy: AccessPolicy()))
        #expect(AskShortcut.cleanUpPhotos.isAvailable(policy: Self.policy([.photos])))
        #expect(AskShortcut.tidy.isAvailable(policy: Self.policy([.reminders])))
        #expect(!AskShortcut.tidy.isAvailable(policy: Self.policy([.photos])))
        #expect(!AskShortcut.mailDates.isAvailable(policy: Self.policy([.calendar])))
        #expect(AskShortcut.cleanUpMail.isAvailable(policy: Self.policy([.gmail])))
    }

    @Test(arguments: [
        ("What's on this week?", [ConnectorID.calendar]),
        ("Who's free on Saturday morning?", [.calendar]),
        ("What's left to do today?", [.calendar, .reminders]),
        ("What\u{2019}s on?", [.calendar]),
        ("Remind me to buy stamps", [.reminders]),
        ("Is anything overdue?", [.reminders]),
        ("Tell me a joke", [])
    ] as [(String, [ConnectorID])])
    func askKnowsWhichSourcesAQuestionIsAbout(question: String, sources: [ConnectorID]) {
        #expect(AskSourcesOff.about(question) == sources)
    }

    @Test func askSaysOnlyWhatIsOff() {
        #expect(AskSourcesOff.unseen(by: "What's left to do today?", policy: AccessPolicy()) == [.calendar, .reminders])
        #expect(AskSourcesOff.unseen(by: "What's left to do today?", policy: Self.policy([.calendar])) == [.reminders])
        #expect(AskSourcesOff.unseen(by: "What's on this week?", policy: Self.policy([.calendar])).isEmpty)
        #expect(AskSourcesOff.unseen(by: "Tell me a joke", policy: AccessPolicy()).isEmpty)
    }

    // MARK: The first-run list

    @Test func theListShowsWhereEachStepStandsOnAFreshInstall() {
        let vault = Vault.fresh
        #expect(SetupStep.calendars.status(in: vault) == "Off")
        #expect(SetupStep.reminders.status(in: vault) == "Off")
        #expect(SetupStep.briefing.status(in: vault) == BriefingSettings.off.level.label)
        #expect(SetupStep.brain.status(in: vault) == BrainKind.onDevice.name)
        // Nothing is ticked on a new vault but the brain, which is optional.
        #expect(!SetupStep.calendars.isDone(in: vault))
        #expect(!SetupStep.reminders.isDone(in: vault))
        #expect(!SetupStep.briefing.isDone(in: vault))
        #expect(SetupStep.brain.isDone(in: vault))
        #expect(!vault.app.welcomeSeen)
        #expect(!vault.app.setupHidden)
    }

    @Test func aStepSaysWhatItsSourceReadsInTheManifestsWords() {
        #expect(SetupStep.calendars.line == ConnectorManifest.manifest(for: .calendar).reads)
        #expect(SetupStep.reminders.line == ConnectorManifest.manifest(for: .reminders).reads)
    }

    // MARK: Checking a key

    @Test func theCheckCarriesTheKeyAndNothingElse() throws {
        let request = try BrainKeyCheck.request(settings: BrainSettings(kind: .claude), apiKey: " sk-invented ")
        #expect(request.url?.absoluteString == "https://api.anthropic.com/v1/models")
        #expect(request.httpMethod == "GET")
        #expect(request.httpBody == nil)
        #expect(request.value(forHTTPHeaderField: "x-api-key") == "sk-invented")
    }

    @Test(arguments: [BrainKind.claude, .openAI, .gemini])
    func theCheckGoesOnlyToTheBrainsOwnHost(kind: BrainKind) throws {
        let settings = BrainSettings(kind: kind)
        let request = try BrainKeyCheck.request(settings: settings, apiKey: "invented")
        #expect(settings.hosts == [request.url?.host ?? ""])
        #expect(request.url?.query == nil)
        #expect(request.httpBody == nil)
    }

    @Test func theCheckNeedsAKey() {
        #expect(throws: BrainError.missingAPIKey) {
            try BrainKeyCheck.request(settings: BrainSettings(kind: .openAI), apiKey: "  ")
        }
        #expect(throws: BrainError.onDeviceHasNoRequest) {
            try BrainKeyCheck.request(settings: .onDevice, apiKey: nil)
        }
    }

    @Test func ollamaIsAskedAtTheAddressTyped() throws {
        let settings = BrainSettings(kind: .ollama, ollamaHost: "192.168.1.20:11434")
        let request = try BrainKeyCheck.request(settings: settings, apiKey: nil)
        #expect(request.url?.absoluteString == "http://192.168.1.20:11434/api/tags")
    }

    @Test func modelsAreReadFromEachProvidersAnswer() {
        let claude = Data(#"{"data":[{"id":"model-b","type":"model"},{"id":"model-a","type":"model"}]}"#.utf8)
        #expect(BrainKeyCheck.models(in: claude, kind: .claude) == ["model-a", "model-b"])

        let openAI = Data(#"{"data":[{"id":"chat-one"},{"id":"text-embedding-one"},{"id":"whisper-one"}]}"#.utf8)
        #expect(BrainKeyCheck.models(in: openAI, kind: .openAI) == ["chat-one"])

        let gemini = Data(#"""
        {"models":[{"name":"models/talker","supportedGenerationMethods":["generateContent"]},
                   {"name":"models/embedder","supportedGenerationMethods":["embedContent"]}]}
        """#.utf8)
        #expect(BrainKeyCheck.models(in: gemini, kind: .gemini) == ["talker"])

        let ollama = Data(#"{"models":[{"name":"llama-invented:latest"}]}"#.utf8)
        #expect(BrainKeyCheck.models(in: ollama, kind: .ollama) == ["llama-invented:latest"])

        #expect(BrainKeyCheck.models(in: Data("not json".utf8), kind: .claude).isEmpty)
    }

    @Test func aRefusedKeySaysSo() {
        let refused = BrainKeyCheck.problem(BrainError.provider(status: 401, message: "no"), kind: .claude)
        #expect(refused.hasPrefix("Claude (Anthropic) refused the key (401)."))
        let busy = BrainKeyCheck.problem(BrainError.provider(status: 529, message: "busy"), kind: .claude)
        #expect(busy.contains("The key may still be fine"))
        #expect(BrainKeyCheck.worked(.claude, models: 1) == "The key works: 1 model to choose from.")
        #expect(BrainKeyCheck.worked(.ollama, models: 3) == "Ollama answered: 3 models.")
    }

    // MARK: The walk-through

    @Test func theWalkThroughAsksSixThingsInOrder() {
        #expect(OnboardingStep.questions == [.people, .calendars, .reminders, .briefing, .brain, .lock])
        #expect(OnboardingStep.welcome.progress == nil)
        #expect(OnboardingStep.people.progress == "1 of 6")
        #expect(OnboardingStep.lock.progress == "6 of 6")
        #expect(OnboardingStep.done.progress == nil)
        #expect(OnboardingStep.welcome.previous == nil)
        #expect(OnboardingStep.welcome.next == .people)
        #expect(OnboardingStep.done.next == nil)
        #expect(OnboardingStep.done.previous == .lock)
    }

    @Test func everyQuestionSaysWhereToChangeItLater() {
        for step in OnboardingStep.questions {
            #expect(step.changeLater?.hasPrefix("You can change this later in Settings") == true)
        }
    }

    @Test func tipsShowUntilPutAwayAndAnOlderVaultShowsThem() throws {
        #expect(AppSettings().showTips)
        let older = Data(#"{"lockAfter":"atOnce","setupHidden":true}"#.utf8)
        #expect(try JSONDecoder().decode(AppSettings.self, from: older).showTips)
        let hidden = try JSONEncoder().encode(AppSettings(showTips: false))
        #expect(try !JSONDecoder().decode(AppSettings.self, from: hidden).showTips)
    }
}
