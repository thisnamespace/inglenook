import Foundation
import Testing
@testable import InglenookCore

/// Learning what works, second part: notes and planned lengths on each day, changes tried for
/// 7 days with the counts before and after, a brain's suggestion as a proposal that always waits,
/// and check-ins as a learning source. Invented people and dates only (rule 7).
@Suite("Learning what works: notes, trials and suggestions")
struct CheckInTrialTests {
    var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    func date(_ text: String) -> Date {
        ISO8601DateFormatter().date(from: text)!
    }

    var bins: CheckIn {
        CheckIn(id: "bins", subject: .own(question: "Have you put the bins out?"), person: "Robin",
                start: 18 * 60, lastAsk: 21 * 60, gap: 20, keepAsking: true, created: date("2026-11-01T00:00:00Z"),
                planned: 10)
    }

    func answered(_ checkIn: CheckIn, done days: [String], skipped: [String] = []) throws -> CheckInLog {
        var log = CheckInLog.empty
        for day in days {
            let at = date("\(day)T19:10:00Z")
            try log.answer(.done(at: at), for: checkIn, now: at, calendar: utc)
        }
        for day in skipped {
            let at = date("\(day)T19:10:00Z")
            try log.answer(.skip(at: at), for: checkIn, now: at, calendar: utc)
        }
        return log
    }

    // MARK: Notes and planned lengths

    @Test func aDayTakesTheCheckInsPlannedLengthAndKeepsANoteThroughAnotherAnswer() throws {
        var log = try answered(bins, done: ["2026-12-08"])
        #expect(log.entry("bins", day: "2026-12-08")?.planned == 10)
        let found = log.annotate("bins", day: "2026-12-08", note: "  Recycling week, took longer \n", planned: 25)
        #expect(found)
        let entry = try #require(log.entry("bins", day: "2026-12-08"))
        #expect(entry.note == "Recycling week, took longer")
        #expect(entry.planned == 25)
        #expect(entry.outcome == .done, "A note changes nothing else about the day")
        let missing = log.annotate("bins", day: "2026-12-01", note: "No such day", planned: nil)
        #expect(!missing)

        // Corrected afterwards, the note and the length stay with the day.
        try log.correct(bins, day: date("2026-12-08T12:00:00Z"), doneAt: nil, now: date("2026-12-10T12:00:00Z"), calendar: utc)
        #expect(log.entry("bins", day: "2026-12-08")?.note == "Recycling week, took longer")
        #expect(log.entry("bins", day: "2026-12-08")?.planned == 25)
    }

    @Test func aNoteIsCutShortAndABlankOneIsNone() {
        let long = String(repeating: "a", count: 400)
        #expect(CheckInEntry.cleanNote(long)?.count == CheckInEntry.longestNote)
        #expect(CheckInEntry.cleanNote("   \n ") == nil)
        #expect(CheckInEntry.cleanPlanned(0) == nil)
        #expect(CheckInEntry.cleanPlanned(1000) == CheckInEntry.longestPlanned)
    }

    @Test func entriesAndCheckInsSavedBeforeNotesStillLoad() throws {
        let old = #"{"checkInID":"bins","day":"2026-12-08","outcome":"done","asks":1,"putOffs":0,"addedLater":false}"#
        let entry = try JSONDecoder().decode(CheckInEntry.self, from: Data(old.utf8))
        #expect(entry.note == nil && entry.planned == nil)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(bins)) as? [String: Any])
        json["planned"] = nil
        let checkIn = try JSONDecoder().decode(CheckIn.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(checkIn.planned == nil)
    }

    @Test func deletingADayLeavesABareNotMarkedAndTodayIsLeftToUndo() throws {
        var log = try answered(bins, done: ["2026-12-08", "2026-12-10"])
        log.annotate("bins", day: "2026-12-08", note: "Late", planned: 15)
        let now = date("2026-12-10T20:00:00Z")
        let cleared = log.clear("bins", day: "2026-12-08", now: now, calendar: utc)
        #expect(cleared)
        #expect(log.entry("bins", day: "2026-12-08") == CheckInEntry(checkInID: "bins", day: "2026-12-08", outcome: .notMarked))
        let today = log.clear("bins", day: "2026-12-10", now: now, calendar: utc)
        #expect(!today)
        #expect(log.entry("bins", day: "2026-12-10")?.outcome == .done)

        log.clearHistory("bins", now: now, calendar: utc)
        #expect(log.entries.map(\.day) == ["2026-12-10"], "Every past day goes; today's answer stays")
    }

    @Test func plannedLengthsAreCountedFromFiveDaysWithTheCount() throws {
        let days = ["2026-12-01", "2026-12-02", "2026-12-03", "2026-12-04"]
        let four = try answered(bins, done: days)
        #expect(CheckInPatterns.usualPlanned(bins, log: four) == nil)
        let five = try answered(bins, done: days + ["2026-12-05"])
        #expect(CheckInPatterns.usualPlanned(bins, log: five)?.minutes == 10)
        #expect(CheckInPatterns.lines(bins, log: five, calendar: utc).contains("Usually planned for 10 minutes, from 5 days."))
        #expect(CheckInPatterns.lines(bins, log: four, calendar: utc).isEmpty, "Nothing is counted under five days")
    }

    // MARK: Changes

    @Test func aBrainsChangeIsExactlyOneTimeOrGap() {
        #expect(CheckInChange.parse(["checkInID": "bins", "firstAsk": "18:30"]) == .firstAsk(18 * 60 + 30))
        #expect(CheckInChange.parse(["lastAsk": "9:05"]) == .lastAsk(9 * 60 + 5))
        #expect(CheckInChange.parse(["gap": "30 minutes"]) == .gap(30))
        #expect(CheckInChange.parse(["firstAsk": "18:30", "gap": "30"]) == nil, "One change at a time")
        #expect(CheckInChange.parse(["checkInID": "bins"]) == nil)
        #expect(CheckInChange.parse(["firstAsk": "25:00"]) == nil)
        #expect(CheckInChange.parse(["firstAsk": "half six"]) == nil)
        #expect(CheckInChange.parse(["firstAsk": "18:"]) == nil)
        #expect(CheckInChange.parse(["gap": "soon"]) == nil)
    }

    @Test func aChangeThatCantApplyOrChangesNothingIsNil() throws {
        #expect(CheckInChange.firstAsk(18 * 60).applied(to: bins) == nil, "Nothing changes")
        #expect(CheckInChange.firstAsk(22 * 60).applied(to: bins) == nil, "After the last ask")
        #expect(CheckInChange.lastAsk(17 * 60).applied(to: bins) == nil, "Before the first ask")
        #expect(CheckInChange.gap(2).applied(to: bins) == nil)
        #expect(CheckInChange.gap(150).applied(to: bins) == nil)
        var waits = bins
        waits.afterLastEvent = true
        #expect(CheckInChange.firstAsk(19 * 60).applied(to: waits) == nil, "It waits for the last event, not a time")
        #expect(try #require(CheckInChange.gap(30).applied(to: bins)).gap == 30)
        #expect(CheckInChange.firstAsk(18 * 60 + 30).sentence(for: bins) == "first ask at 18:30, not 18:00")
        #expect(CheckInChange.gap(30).sentence(for: bins) == "asks every 30 minutes, not 20 minutes")
    }

    @Test func goingBackStaysInsideWhatTheCheckInAllowsNow() {
        var edited = bins
        edited.lastAsk = 17 * 60
        edited.start = 16 * 60
        #expect(CheckInChange.firstAsk(18 * 60).restored(in: edited).start == 17 * 60)
        #expect(CheckInChange.gap(20).restored(in: edited).gap == 20)
    }

    // MARK: Trials

    @Test func oneTrialPerCheckInAndItRemembersWhatToGoBackTo() throws {
        let now = date("2026-12-10T12:00:00Z")
        let started = try #require(CheckInTrials.start(.firstAsk(18 * 60 + 30), on: bins, running: [], now: now,
                                                       suggestedBy: "Claude (Anthropic)"))
        #expect(started.checkIn.start == 18 * 60 + 30)
        #expect(started.trial.before == .firstAsk(18 * 60))
        #expect(started.trial.provenance == "Suggested by Claude (Anthropic)")
        #expect(CheckInTrials.start(.gap(30), on: started.checkIn, running: [started.trial], now: now) == nil)
        #expect(CheckInTrials.start(.firstAsk(18 * 60), on: bins, running: [], now: now) == nil, "Nothing to try")
        #expect(started.trial.before.restored(in: started.checkIn).start == 18 * 60)
    }

    @Test func afterSevenDaysTheCountsBeforeAndAfterAreShownWithTheirCounts() throws {
        let trial = CheckInTrial(checkInID: "bins", change: .firstAsk(18 * 60 + 30), before: .firstAsk(18 * 60),
                                 started: date("2026-12-08T20:00:00Z"))
        #expect(!trial.isOver(now: date("2026-12-14T23:59:00Z"), calendar: utc))
        #expect(trial.isOver(now: date("2026-12-15T00:00:00Z"), calendar: utc))

        var log = try answered(bins, done: ["2026-12-01", "2026-12-03", "2026-12-08", "2026-12-09", "2026-12-10",
                                            "2026-12-12", "2026-12-14", "2026-12-15"],
                               skipped: ["2026-12-02", "2026-12-11"])
        // Days before 1 Dec, and on the 15th, fall outside both weeks.
        log.entries.append(CheckInEntry(checkInID: "bins", day: "2026-11-30", outcome: .done))
        log.entries.append(CheckInEntry(checkInID: "bins", day: "2026-12-04", outcome: .notMarked))
        log.entries.append(CheckInEntry(checkInID: "other", day: "2026-12-09", outcome: .done))
        let counts = CheckInTrials.result(trial, log: log, calendar: utc)
        #expect(counts.before == CheckInTally(done: 2, due: 4))
        #expect(counts.during == CheckInTally(done: 5, due: 6))
        #expect(CheckInTrials.sentence(trial, log: log, calendar: utc)
            == "In the 7 days before the trial: done 2 of 4 due days. In the 7 days of it: done 5 of 6 due days.")
        #expect(CheckInTally(done: 0, due: 0).phrase == "no due days recorded")
        #expect(CheckInTally(done: 1, due: 1).phrase == "done 1 of 1 due day")
    }

    @Test func trialsSurviveTheVaultAndOlderFilesOpen() throws {
        var vault = Vault.fresh
        vault.checkInTrials = [CheckInTrial(checkInID: "bins", change: .gap(30), before: .gap(20),
                                            started: date("2026-12-08T20:00:00Z"))]
        let data = try JSONEncoder().encode(vault)
        #expect(try JSONDecoder().decode(Vault.self, from: data).checkInTrials == vault.checkInTrials)
        var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        json["checkInTrials"] = nil
        #expect(try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: json)).checkInTrials.isEmpty)
    }

    // MARK: The brain's suggestion

    func policy(_ access: AccessLevel = .readWrite, learning: LearningMode = .askMe,
                approval: Approval = .allowAndTell) -> AccessPolicy {
        var policy = AccessPolicy()
        policy.set(Grant(access: access, cloudVisibility: .full, approvals: [CheckInChange.tool: approval], cloudMayAct: true),
                   for: .checkIns)
        policy.learning.set(learning, for: .checkIns)
        return policy
    }

    var change: ProposedAction {
        ProposedAction(tool: CheckInChange.tool, arguments: ["checkInID": "bins", "firstAsk": "18:30"])
    }

    @Test func aChangeFromAnyBrainAlwaysWaitsForATap() {
        let policy = policy()
        #expect(policy.grant(for: .checkIns).approval(for: CheckInChange.tool) == .ask, "Allow and tell me is never kept")
        for proposer in [Proposer.onDeviceBrain, .cloudBrain, .skill, .macApp, .pastedAnswer] {
            #expect(ActionValidator.decide(change, policy: policy, from: proposer) == .needsConfirmation)
        }
    }

    @Test func aChangeIsRefusedWithoutReadAndWriteOrWithLearningOff() {
        #expect(ActionValidator.decide(change, policy: policy(.read), from: .onDeviceBrain)
            == .denied("Check-ins is not set to allow this"))
        #expect(ActionValidator.decide(change, policy: AccessPolicy(), from: .onDeviceBrain)
            == .denied("Check-ins is not set to allow this"), "A fresh install shows a brain no check-ins")
        #expect(ActionValidator.decide(change, policy: policy(learning: .off), from: .onDeviceBrain)
            == .denied("Not changed: learning from your check-ins is off"))
        #expect(ActionValidator.decide(change, policy: policy(approval: .never), from: .onDeviceBrain)
            == .denied("Check-ins is set to never allow this"))
    }

    @Test func checkInsStartAtAskMeAndCanNeverLearnWithoutAsking() {
        #expect(LearningSettings.standard.mode(for: .checkIns) == .askMe)
        #expect(LearningSource.checkIns.modes == [.off, .askMe])
        var settings = LearningSettings.standard
        settings.set(.learnAndShow, for: .checkIns)
        #expect(settings.mode(for: .checkIns) == .askMe)
        #expect(AccessPolicy().grant(for: .checkIns).access == .off, "A new source starts off (rule 3)")
        #expect(ConnectorManifest.manifest(for: .checkIns).hosts.isEmpty)
    }

    @Test func aCloudBrainAtTitlesAndTimesSeesCountsButNoNotes() throws {
        var log = try answered(bins, done: ["2026-12-01", "2026-12-02", "2026-12-03", "2026-12-04", "2026-12-05"])
        log.annotate("bins", day: "2026-12-05", note: "Rain\nagain", planned: 10)
        let items = CheckInLearning.contextItems(checkIns: [bins], titles: ["bins": "Have you put the bins out?"], log: log,
                                                 trials: [], counting: true, calendar: utc)
        let item = try #require(items.first)
        #expect(item.source == .checkIns)
        #expect(item.when?.contains("Asks from 18:00 to 21:00, every 20 minutes") == true)
        #expect(item.when?.contains("Usually marked done at about 19:10, from 5 days") == true)
        #expect(item.detail == "Notes: 2026-12-05: Rain again")

        var summary = AccessPolicy()
        summary.set(Grant(access: .read, cloudVisibility: .summary), for: .checkIns)
        let shown = ContextGate.filter(items, policy: summary, brain: .claude)
        #expect(shown.first?.detail == nil && shown.first?.when == item.when)
        var everything = AccessPolicy()
        everything.set(Grant(access: .read, cloudVisibility: .full), for: .checkIns)
        #expect(ContextGate.filter(items, policy: everything, brain: .ollama).first?.detail == nil,
                "Only a brain on your own key may see notes")
        #expect(ContextGate.filter(items, policy: everything, brain: .claude).first?.detail != nil)
        #expect(ContextGate.filter(items, policy: AccessPolicy(), brain: .onDevice).isEmpty)

        let quiet = CheckInLearning.contextItems(checkIns: [bins], titles: [:], log: log, trials: [], counting: false, calendar: utc)
        #expect(quiet.first?.when == "Check-in. Asks from 18:00 to 21:00, every 20 minutes", "Learning off: nothing counted")
        #expect(quiet.first?.detail == nil)
    }

    @Test func theQuestionNamesOnlyTheIdAndNothingAboutThePerson() {
        let prompt = CheckInLearning.askPrompt(checkInID: "bins")
        #expect(prompt.contains("check-in bins"))
        #expect(prompt.contains(CheckInChange.tool))
        #expect(prompt.contains("Never suggest anything about a dose"))
        for word in ["Robin", "Extra support", "ADHD", "bins out"] { #expect(!prompt.contains(word)) }
    }

    @Test func theBrainIsToldTheNewArgumentsAndTheGuidedFieldsKeepUp() {
        let tool = ToolDescriptor.descriptor(CheckInChange.tool)
        #expect(tool?.alwaysConfirm == true)
        #expect(tool?.connector == .checkIns)
        for name in tool?.arguments.keys.sorted() ?? [] { #expect(GuidedActionFields.names.contains(name)) }
    }
}
