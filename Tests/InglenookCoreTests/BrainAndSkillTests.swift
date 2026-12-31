import Foundation
import Testing
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import InglenookCore

@Suite("Brain requests")
struct BrainRequestTests {
    func body(_ request: URLRequest) throws -> [String: Any] {
        let data = try #require(request.httpBody)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test func onDeviceBrainHasNoRequest() {
        #expect(throws: BrainError.onDeviceHasNoRequest) {
            try BrainRequest.make(settings: .onDevice, apiKey: nil, system: "s", user: "u")
        }
    }

    @Test(arguments: [BrainKind.claude, .openAI, .gemini])
    func cloudBrainsNeedAKey(kind: BrainKind) {
        #expect(throws: BrainError.missingAPIKey) {
            try BrainRequest.make(settings: BrainSettings(kind: kind), apiKey: "  ", system: "s", user: "u")
        }
    }

    @Test func claudeRequest() throws {
        let request = try BrainRequest.make(settings: BrainSettings(kind: .claude), apiKey: "k", system: "sys", user: "hello")
        #expect(request.url?.absoluteString == "https://api.anthropic.com/v1/messages")
        #expect(request.value(forHTTPHeaderField: "x-api-key") == "k")
        #expect(request.value(forHTTPHeaderField: "anthropic-version") == "2023-06-01")
        let json = try body(request)
        #expect(json["system"] as? String == "sys")
        #expect(json["model"] as? String == "claude-sonnet-5-6")
    }

    @Test func openAIRequestAsksNotToStore() throws {
        let request = try BrainRequest.make(settings: BrainSettings(kind: .openAI), apiKey: "k", system: "sys", user: "hello")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer k")
        #expect(try body(request)["store"] as? Bool == false)
    }

    @Test func geminiRequestAsksNotToStore() throws {
        let request = try BrainRequest.make(settings: BrainSettings(kind: .gemini), apiKey: "k", system: "sys", user: "hello")
        #expect(request.url?.host == "generativelanguage.googleapis.com")
        #expect(request.value(forHTTPHeaderField: "x-goog-api-key") == "k")
        #expect(try body(request)["store"] as? Bool == false)
    }

    @Test func ollamaUsesTheUsersHost() throws {
        let settings = BrainSettings(kind: .ollama, ollamaHost: "192.168.1.20:11434")
        let request = try BrainRequest.make(settings: settings, apiKey: nil, system: "s", user: "u")
        #expect(request.url?.absoluteString == "http://192.168.1.20:11434/api/chat")
    }

    @Test func everyRequestPassesTheGuardForItsOwnBrain() throws {
        for kind in [BrainKind.claude, .openAI, .gemini, .ollama] {
            let settings = BrainSettings(kind: kind, ollamaHost: "10.0.0.5:11434")
            let request = try BrainRequest.make(settings: settings, apiKey: "k", system: "s", user: "u")
            let guardian = NetworkGuard(policy: AccessPolicy(), brain: settings)
            try guardian.check(try #require(request.url))
        }
    }

    @Test func readsEachProvidersReply() throws {
        let claude = #"{"content":[{"type":"text","text":"Hi"}]}"#
        let openAI = #"{"choices":[{"message":{"content":"Hi"}}]}"#
        let gemini = #"{"candidates":[{"content":{"parts":[{"text":"Hi"}]}}]}"#
        let ollama = #"{"message":{"content":"Hi"}}"#
        #expect(try BrainRequest.text(from: Data(claude.utf8), kind: .claude) == "Hi")
        #expect(try BrainRequest.text(from: Data(openAI.utf8), kind: .openAI) == "Hi")
        #expect(try BrainRequest.text(from: Data(gemini.utf8), kind: .gemini) == "Hi")
        #expect(try BrainRequest.text(from: Data(ollama.utf8), kind: .ollama) == "Hi")
    }
}

@Suite("Brain replies")
struct BrainReplyTests {
    @Test func readsJSONInsideACodeFence() {
        let text = """
        Here you go:
        ```json
        {"reply": "Added swimming.", "actions": [{"tool": "calendar.create", "arguments": {"title": "Swimming"}}],
         "memories": ["Ella swims on Tuesdays"]}
        ```
        """
        let reply = BrainReply.parse(text)
        #expect(reply.reply == "Added swimming.")
        #expect(reply.actions.map(\.tool) == ["calendar.create"])
        #expect(reply.memories == ["Ella swims on Tuesdays"])
    }

    @Test func plainTextBecomesTheReply() {
        #expect(BrainReply.parse("  Nothing on today.  ") == BrainReply(reply: "Nothing on today."))
    }

    @Test func readsSkillDrafts() {
        let text = #"{"reply":"ok","skills":[{"name":"Sunday clash check","instruction":"Check next week","schedule":{"kind":"weekly","weekday":1,"hour":18,"minute":0}}]}"#
        let skill = BrainReply.parse(text).skills.first
        #expect(skill?.name == "Sunday clash check")
        #expect(skill?.tools == [])
        #expect(skill?.schedule == SkillSchedule(kind: .weekly, weekday: 1, hour: 18, minute: 0))
    }
}

@Suite("Skills")
struct SkillTests {
    var london: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    func date(_ text: String) -> Date {
        let formatter = ISO8601DateFormatter()
        return formatter.date(from: text)!
    }

    @Test func aSkillCannotUseMoreThanTheGrantAllows() {
        let draft = SkillDraft(name: "Add pickups", instruction: "Add school pickups", tools: ["calendar.create"])
        var policy = AccessPolicy()
        policy.set(Grant(access: .read), for: .calendar)
        #expect(SkillBook.problems(with: draft, policy: policy) == ["It needs write access to Calendars"])
        policy.set(Grant(access: .readWrite), for: .calendar)
        #expect(SkillBook.problems(with: draft, policy: policy).isEmpty)
    }

    @Test func unknownActionsAndBadTimesAreProblems() {
        let draft = SkillDraft(name: "x", instruction: "y", tools: ["files.delete"], schedule: SkillSchedule(kind: .daily, hour: 25))
        let problems = SkillBook.problems(with: draft, policy: AccessPolicy())
        #expect(problems.contains("It needs something Inglenook can't do"))
        #expect(problems.contains("Choose a time, then approve."))
    }

    @Test func brainSkillsArriveAsProposals() {
        var skills: [Skill] = []
        SkillBook.propose([SkillDraft(name: "Weekly check", instruction: "Check")], into: &skills)
        SkillBook.propose([SkillDraft(name: "weekly CHECK", instruction: "Again")], into: &skills)
        // The second, still waiting, takes the first one's place.
        #expect(skills.count == 1)
        #expect(skills.first?.draft.instruction == "Again")
        #expect(skills.first?.status == .proposed)
        #expect(skills.first?.origin == .brain)
    }

    // MARK: A schedule the brain got wrong waits for a time, rather than blocking approval

    /// Proposes one draft and returns the skill it became.
    func proposed(_ schedule: SkillSchedule) -> Skill? {
        var skills: [Skill] = []
        SkillBook.propose([SkillDraft(name: "Sunday plan", instruction: "Summarise the week ahead", schedule: schedule)],
                          into: &skills)
        return skills.first
    }

    /// The skill waits on its card, and approving works once the family has set the schedule.
    func expectWaits(_ schedule: SkillSchedule, for needs: [SkillSchedule.Need], sentence: String) throws {
        var skills = [try #require(proposed(schedule))]
        let skill = skills[0]
        #expect(skill.status == .proposed)
        #expect(skill.draft.schedule.needs == needs)
        #expect(SkillBook.problems(with: skill.draft, policy: AccessPolicy()) == [sentence])
        SkillBook.reschedule(skill.id, to: SkillSchedule(kind: .weekly, weekday: 1, hour: 18, minute: 0), in: &skills)
        #expect(SkillBook.problems(with: skills[0].draft, policy: AccessPolicy()).isEmpty)
        #expect(skills[0].status == .proposed, "Setting the schedule must not approve it.")
    }

    @Test func aMissingHourWaitsForATime() throws {
        try expectWaits(SkillSchedule(kind: .daily), for: [.time], sentence: "Choose a time, then approve.")
    }

    @Test func aMissingWeekdayWaitsForADay() throws {
        try expectWaits(SkillSchedule(kind: .weekly, hour: 18), for: [.day], sentence: "Choose a day, then approve.")
    }

    @Test func weekdayZeroIsLeftBlank() throws {
        try expectWaits(SkillSchedule(kind: .weekly, weekday: 0, hour: 18), for: [.day], sentence: "Choose a day, then approve.")
        #expect(proposed(SkillSchedule(kind: .weekly, weekday: 0, hour: 18))?.draft.schedule.weekday == nil)
    }

    @Test func hourTwentyFourIsLeftBlank() throws {
        try expectWaits(SkillSchedule(kind: .weekly, weekday: 1, hour: 24), for: [.time], sentence: "Choose a time, then approve.")
        #expect(proposed(SkillSchedule(kind: .daily, hour: 24, minute: 0))?.draft.schedule.hour == nil)
    }

    @Test func aScheduleWrittenWronglyStillArrives() throws {
        let text = #"{"reply":"ok","skills":[{"name":"Bins","instruction":"Remind about bins","schedule":{"kind":"Weekly","weekday":"Sunday","hour":19}}]}"#
        let draft = try #require(BrainReply.parse(text).skills.first)
        #expect(draft.schedule == SkillSchedule(kind: .weekly, hour: 19))
        #expect(draft.schedule.needs == [.day])
    }

    @Test func anUnsupportedKindIsNamedAndOffersTheOthers() throws {
        let text = #"{"reply":"ok","skills":[{"name":"Rent","instruction":"Remind about rent","schedule":{"kind":"monthly","hour":9}}]}"#
        let draft = try #require(BrainReply.parse(text).skills.first)
        #expect(draft.schedule.needs == [.unsupportedKind("monthly")])
        #expect(!draft.schedule.isValid)
        #expect(SkillBook.problems(with: draft, policy: AccessPolicy())
                == [#"Skills can't run on a "monthly" schedule. Choose Manual, Daily or Weekly."#])
        // Kept as it was written, so the vault doesn't turn it into a manual skill.
        let saved = try JSONDecoder().decode(SkillSchedule.self, from: JSONEncoder().encode(draft.schedule))
        #expect(saved == draft.schedule)
    }

    @Test func approvedSkillsKeepTheirSchedule() {
        var skills = [Skill(draft: SkillDraft(name: "Daily", instruction: "x", schedule: SkillSchedule(kind: .daily, hour: 7)),
                            status: .approved, origin: .user)]
        SkillBook.reschedule(skills[0].id, to: SkillSchedule(kind: .daily, hour: 3), in: &skills)
        #expect(skills[0].draft.schedule.hour == 7)
    }

    /// "Every Monday" is Monday on the card, whatever day the brain filled in.
    @Test(arguments: [("Every Monday, check for bank holidays", 2), ("Look at the week ahead each Sunday", 1), ("Check the bins on Tuesdays", 3), ("Every Friday, say what is on next Monday", 6)])
    func aSkillsDayIsTheOneItsWordsSay(words: String, day: Int) {
        for wrong in [1, 4, nil] {
            #expect(SkillSchedule(kind: .weekly, weekday: wrong, hour: 9).matching(words).weekday == day, "\(words)")
        }
        var skills: [Skill] = []
        SkillBook.propose([SkillDraft(name: "Weekly check", instruction: words, schedule: SkillSchedule(kind: .weekly, weekday: 7, hour: 9))], into: &skills)
        #expect(skills.first?.draft.schedule.weekday == day)
    }

    @Test func wordsThatNameNoOneDayLeaveTheScheduleAlone() {
        let weekly = SkillSchedule(kind: .weekly, weekday: 3, hour: 9)
        for words in ["Summarise the week ahead", "Every Monday and every Thursday, check for clashes", "Every day, say what is on", "Check on Mondays and on Fridays"] {
            #expect(weekly.matching(words) == weekly, "\(words)")
        }
        // A daily one that says "Every Monday" is a weekly one, and one that never runs by itself gets a day to go with its time.
        #expect(SkillSchedule(kind: .daily, hour: 9).matching("Every Monday, check for clashes") == SkillSchedule(kind: .weekly, weekday: 2, hour: 9))
        #expect(SkillSchedule(kind: .manual).matching("Every Monday, check for clashes").needs == [.time])
    }

    @Test func aNewProposalReplacesOneWaitingWithTheSameName() {
        var skills: [Skill] = []
        SkillBook.propose([SkillDraft(name: "Sunday plan", instruction: "Plan", schedule: SkillSchedule(kind: .weekly, hour: 18))],
                          into: &skills)
        let added = SkillBook.propose([SkillDraft(name: "sunday PLAN", instruction: "Plan the week",
                                                  schedule: SkillSchedule(kind: .weekly, weekday: 1, hour: 18))], into: &skills)
        #expect(added.changed == 1 && added.added == 0)
        #expect(skills.count == 1)
        #expect(skills.first?.draft.instruction == "Plan the week")
        #expect(skills.first?.draft.schedule.isValid == true)
        #expect(skills.first?.status == .proposed)

        // One already approved is left as it is.
        skills[0].status = .approved
        let again = SkillBook.propose([SkillDraft(name: "Sunday plan", instruction: "Something else")], into: &skills)
        #expect(again.kept == 0 && again.line == nil)
        #expect(again.notes == [ProposalNotes.skillAlready("sunday PLAN")])
        #expect(skills.first?.draft.instruction == "Plan the week")
        #expect(skills.first?.status == .approved)
    }

    /// Only a skill that is on the list is called proposed, and the same one is never proposed twice.
    @Test func aSkillIsSaidToBeProposedOnce() {
        var skills: [Skill] = []
        let draft = SkillDraft(name: "Bin night", instruction: "Say which bin goes out",
                               schedule: SkillSchedule(kind: .weekly, weekday: 1, hour: 18))
        let first = SkillBook.propose([draft, draft], into: &skills)
        #expect(first.added == 1 && first.changed == 0 && first.notes.isEmpty)
        #expect(first.line == "1 new skill proposed. Review in Settings, AI, Skills.")
        let again = SkillBook.propose([draft], into: &skills)
        #expect(again.line == nil)
        #expect(again.notes == [ProposalNotes.skillWaiting("Bin night")])
        // The same words and time under another name is the same skill.
        let renamed = SkillBook.propose([SkillDraft(name: "Bins", instruction: draft.instruction, schedule: draft.schedule)], into: &skills)
        #expect(renamed.line == nil && skills.count == 1)
    }

    @Test func aSkillNamingAnActionThereIsNotIsLeftOut() {
        var skills: [Skill] = []
        let inTools = SkillBook.propose([SkillDraft(name: "Weekly check", instruction: "Check the week", tools: ["calendar.run"])], into: &skills)
        let inWords = SkillBook.propose([SkillDraft(name: "Event check", instruction: "Use calendar.run to look at the week")], into: &skills)
        #expect(skills.isEmpty)
        #expect(inTools.notes == [ProposalNotes.skillCantDo] && inWords.notes == [ProposalNotes.skillCantDo])
        #expect(inTools.line == nil)
    }

    @Test(arguments: [("Every Monday and Thursday, check for clashes", SkillSchedule(kind: .weekly, weekday: 2, hour: 9)),
                      ("Every weekday, say what is on", SkillSchedule(kind: .daily, hour: 7)),
                      ("Every morning, say what is on", SkillSchedule(kind: .weekly, weekday: 2, hour: 7))])
    func aSkillWhoseWordsAndScheduleDisagreeIsLeftOut(words: String, schedule: SkillSchedule) {
        var skills: [Skill] = []
        let outcome = SkillBook.propose([SkillDraft(name: "Check", instruction: words, schedule: schedule)], into: &skills)
        #expect(skills.isEmpty, "\(words)")
        #expect(outcome.notes == [ProposalNotes.skillDaysDisagree], "\(words)")
    }

    @Test func everyBrainIsToldTheScheduleRules() {
        for guided in [false, true] {
            let system = PromptBuilder.system(policy: AccessPolicy(), people: [], now: Date(),
                                              timeZone: TimeZone(identifier: "UTC")!, guided: guided)
            #expect(system.contains(#""manual""#) && system.contains(#""daily""#) && system.contains(#""weekly""#))
            #expect(system.contains("weekday is 1 for Sunday to 7 for Saturday"))
            #expect(system.contains("hour is 0 to 23"))
            #expect(system.contains("never invent a time"))
            #expect(system.contains("monthly"))
        }
    }

    @Test func proposedSkillsNeverRun() {
        let created = date("2026-12-01T09:00:00Z")
        let skill = Skill(draft: SkillDraft(name: "Daily", instruction: "x", schedule: SkillSchedule(kind: .daily, hour: 7, minute: 0)),
                          status: .proposed, origin: .brain, createdAt: created)
        #expect(SkillBook.due([skill], now: date("2026-12-07T08:00:00Z"), calendar: london).isEmpty)
    }

    @Test func approvedDailySkillRunsOncePerDay() {
        let created = date("2026-12-01T09:00:00Z")
        var skill = Skill(draft: SkillDraft(name: "Daily", instruction: "x", schedule: SkillSchedule(kind: .daily, hour: 7, minute: 0)),
                          status: .approved, origin: .user, createdAt: created)
        let now = date("2026-12-07T08:00:00Z")
        #expect(SkillBook.due([skill], now: now, calendar: london).count == 1)
        skill.lastRun = now
        #expect(SkillBook.due([skill], now: date("2026-12-07T20:00:00Z"), calendar: london).isEmpty)
        #expect(SkillBook.due([skill], now: date("2026-12-08T07:30:00Z"), calendar: london).count == 1)
    }

    /// A skill proposed on Monday for 07:00 daily and approved on Wednesday at 08:00 waits for
    /// Thursday's 07:00: the mornings that passed while it waited don't make it run at once.
    @Test func anApprovedSkillCountsFromItsApproval() {
        var skills = [Skill(draft: SkillDraft(name: "Daily", instruction: "x", schedule: SkillSchedule(kind: .daily, hour: 7, minute: 0)),
                            status: .proposed, origin: .brain, createdAt: date("2026-12-07T09:00:00Z"))]
        let approved = date("2026-12-09T08:00:00Z")
        SkillBook.approve(skills[0].id, now: approved, in: &skills)
        #expect(skills[0].status == .approved)
        #expect(SkillBook.due(skills, now: date("2026-12-09T08:05:00Z"), calendar: london).isEmpty)
        #expect(SkillBook.due(skills, now: date("2026-12-10T07:30:00Z"), calendar: london).count == 1)
        // Approve only takes a skill that is waiting: a paused one stays paused.
        var paused = [Skill(draft: skills[0].draft, status: .paused, origin: .brain, createdAt: approved)]
        SkillBook.approve(paused[0].id, now: approved, in: &paused)
        #expect(paused[0].status == .paused)
    }
}

@Suite("Clashes")
struct ClashTests {
    func event(_ id: String, _ start: TimeInterval, _ end: TimeInterval, person: String?, allDay: Bool = false) -> FamilyEvent {
        FamilyEvent(id: id, title: id, start: Date(timeIntervalSince1970: start), end: Date(timeIntervalSince1970: end),
                    isAllDay: allDay, calendarID: "c", person: person)
    }

    @Test func findsOverlapsForTheSamePerson() {
        let events = [
            event("swim", 1000, 2000, person: "Ella"),
            event("piano", 1500, 2500, person: "Ella"),
            event("football", 1500, 2500, person: "Sam"),
            event("dentist", 2000, 3000, person: "Ella")
        ]
        let clashes = ClashDetector.clashes(in: events)
        #expect(clashes.map { "\($0.first.id)-\($0.second.id)" } == ["swim-piano", "piano-dentist"])
    }

    @Test func ignoresAllDayAndUntaggedEvents() {
        let events = [
            event("holiday", 0, 86_400, person: "Ella", allDay: true),
            event("swim", 1000, 2000, person: "Ella"),
            event("work", 1000, 2000, person: nil)
        ]
        #expect(ClashDetector.clashes(in: events).isEmpty)
    }
}

@Suite("On-device model")
struct OnDeviceModelTests {
    @Test func aPhoneWithTheFirstWindowKeepsFortyItems() {
        #expect(OnDeviceBudget.itemLimit(contextSize: 4096) == 40)
    }

    @Test func anIPhone17ProWindowGetsTwiceAsMany() {
        #expect(OnDeviceBudget.itemLimit(contextSize: 8192) == 80)
    }

    @Test(arguments: [nil, 0, -1] as [Int?])
    func anUnknownWindowFallsBackToForty(size: Int?) {
        #expect(OnDeviceBudget.itemLimit(contextSize: size) == 40)
    }

    @Test func oddReadingsStayWithinBounds() {
        #expect(OnDeviceBudget.itemLimit(contextSize: 512) == 20)
        #expect(OnDeviceBudget.itemLimit(contextSize: 1_000_000) == 120)
    }

    @Test func onlyAppleIntelligenceBeingOffOrLoadingIsFixableOnThePhone() {
        let fixable = OnDeviceStatus.allCases.filter(\.fixableOnThisDevice)
        #expect(fixable == [.switchedOff, .notReady])
    }

    @Test func aCapablePhoneIsNeverToldItCannotRunTheModel() {
        for status in [OnDeviceStatus.switchedOff, .notReady] {
            #expect(!status.message.contains("can't run"))
            #expect(status.message.contains("add events by hand"))
        }
        #expect(OnDeviceStatus.switchedOff.message.contains("Apple Intelligence & Siri"))
    }

    @Test func everyStatusHasItsOwnMessage() {
        let messages = Set(OnDeviceStatus.allCases.map(\.message))
        #expect(messages.count == OnDeviceStatus.allCases.count)
    }
}
