import Foundation
import Testing
@testable import InglenookCore

@Suite("Check-ins")
struct CheckInTests {
    var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    func date(_ text: String) -> Date {
        ISO8601DateFormatter().date(from: text)!
    }

    /// Monday 7 December 2026, created then. Invented people only.
    var created: Date { date("2026-12-07T00:00:00Z") }

    func medication(keepAsking: Bool = true, steps: [CheckInStep] = [.banner, .voice, .voiceTwice],
                    maxTries: Int = 10, shrinking: Bool = false) -> CheckIn {
        CheckIn(id: "med", subject: .own(question: "Have you taken your morning medication?"), person: "Sam",
                start: 8 * 60, lastAsk: 11 * 60, gap: 20, maxTries: maxTries, keepAsking: keepAsking,
                steps: steps, shrinkingGap: shrinking, isMedication: true, created: created)
    }

    var bins: CheckIn {
        CheckIn(id: "bins", subject: .reminder(id: "rem-bins"), person: "Ella", weekdays: [3],
                start: 18 * 60, lastAsk: 21 * 60, keepAsking: true, created: created)
    }

    // MARK: The day's plan

    @Test func asksAgainAtTheGapUntilTheLastTime() {
        let asks = CheckInPlanner.asks(for: medication(), now: date("2026-12-10T07:00:00Z"), log: .empty,
                                       level: .details, calendar: utc)
        #expect(asks.count == 10)
        #expect(asks.first?.fire == date("2026-12-10T08:00:00Z"))
        #expect(asks[1].fire == date("2026-12-10T08:20:00Z"))
        #expect(asks.map(\.step) == [.banner, .voice] + Array(repeating: .voiceTwice, count: 8))
    }

    @Test func neverAsksAfterTheLastTimeOrBeyondTheTryLimit() {
        let last = date("2026-12-10T11:00:00Z")
        for tries in [1, 3, 9, 10, 40] {
            for shrinking in [false, true] {
                let checkIn = medication(maxTries: tries, shrinking: shrinking)
                let asks = CheckInPlanner.asks(for: checkIn, now: date("2026-12-10T07:00:00Z"), log: .empty,
                                               level: .summary, calendar: utc)
                #expect(asks.count <= tries)
                #expect(asks.allSatisfy { $0.fire <= last })
                #expect(Set(asks.map(\.key)).count == asks.count)
            }
        }
    }

    @Test func asksOnceWhenNotKeepingOn() {
        let asks = CheckInPlanner.asks(for: medication(keepAsking: false), now: date("2026-12-10T07:00:00Z"),
                                       log: .empty, level: .details, calendar: utc)
        #expect(asks.count == 1)
    }

    @Test func gapShrinksFromTheThirdStep() {
        let asks = CheckInPlanner.asks(for: medication(maxTries: 6, shrinking: true), now: date("2026-12-10T07:00:00Z"),
                                       log: .empty, level: .details, calendar: utc)
        let gaps = zip(asks.dropFirst(), asks).map { Int($0.fire.timeIntervalSince($1.fire) / 60) }
        #expect(gaps == [20, 20, 10, 5, 5])
    }

    @Test func dropsAsksThatHavePassed() {
        let asks = CheckInPlanner.asks(for: medication(), now: date("2026-12-10T08:30:00Z"), log: .empty,
                                       level: .details, calendar: utc)
        #expect(asks.first?.fire == date("2026-12-10T08:40:00Z"))
        #expect(asks.first?.attempt == 2)
    }

    @Test func doneStopsTheChain() throws {
        var log = CheckInLog.empty
        let now = date("2026-12-10T08:14:00Z")
        try log.answer(.done(at: now), for: medication(), now: now, calendar: utc)
        #expect(CheckInPlanner.asks(for: medication(), now: now, log: log, level: .details, calendar: utc).isEmpty)
        #expect(log.state(of: medication(), on: now, now: now, calendar: utc) == .done(at: now))
    }

    @Test func askMeLaterRestartsTheClimbAtItsTime() throws {
        var log = CheckInLog.empty
        let now = date("2026-12-10T08:45:00Z")
        try log.answer(.later(until: date("2026-12-10T09:15:00Z")), for: medication(), now: now, calendar: utc)
        let asks = CheckInPlanner.asks(for: medication(), now: now, log: log, level: .details, calendar: utc)
        #expect(asks.first?.fire == date("2026-12-10T09:15:00Z"))
        #expect(asks.first?.step == .banner)
        #expect(log.open.first?.putOffs == 1)
    }

    @Test func everyKeyACheckInUsesCanBeCancelled() {
        let day = date("2026-12-10T07:00:00Z")
        let keys = Set(CheckInPlanner.keys(for: medication(), on: day, calendar: utc))
        let asks = CheckInPlanner.asks(for: medication(), now: day, log: .empty, level: .details, calendar: utc)
        #expect(Set(asks.map(\.key)).isSubset(of: keys))
        #expect(keys.allSatisfy { !$0.contains("med") && !$0.contains("Sam") })
    }

    @Test func planKeepsToTheBudgetSoonestFirst() {
        let early = CheckIn(id: "early", subject: .own(question: "Breakfast?"), start: 7 * 60, lastAsk: 12 * 60,
                            gap: 5, maxTries: 60, keepAsking: true, created: created)
        let asks = CheckInPlanner.plan(checkIns: [medication(), early], now: date("2026-12-10T06:00:00Z"), log: .empty,
                                       level: .details, budget: 50, calendar: utc)
        #expect(asks.count == 50)
        #expect(zip(asks, asks.dropFirst()).allSatisfy { $0.fire <= $1.fire })
        #expect(CheckInPlanner.plan(checkIns: [medication()], now: date("2026-12-10T06:00:00Z"), log: .empty,
                                    level: .details, budget: -3, calendar: utc).isEmpty)
    }

    @Test func notDueOnOtherWeekdaysOrBeforeCreation() {
        // Wednesday 9 December is weekday 4; the bins are Tuesdays.
        #expect(CheckInPlanner.asks(for: bins, now: date("2026-12-09T12:00:00Z"), log: .empty, level: .details,
                                    calendar: utc).isEmpty)
        #expect(!CheckInPlanner.asks(for: bins, now: date("2026-12-08T12:00:00Z"), log: .empty, level: .details,
                                     calendar: utc).isEmpty)
        #expect(CheckInPlanner.asks(for: medication(), now: date("2026-12-06T07:00:00Z"), log: .empty,
                                    level: .details, calendar: utc).isEmpty)
    }

    @Test func aPauseDropsTheAsksInsideIt() {
        let log = CheckInLog(pauses: [CheckInPause(from: date("2026-12-10T07:00:00Z"), until: date("2026-12-10T09:00:00Z"))])
        let asks = CheckInPlanner.asks(for: medication(), now: date("2026-12-10T06:00:00Z"), log: log, level: .details,
                                       calendar: utc)
        #expect(asks.allSatisfy { $0.fire >= date("2026-12-10T09:00:00Z") })
        #expect(!asks.isEmpty)
    }

    // MARK: Wording

    @Test func wordingSaysNoMoreThanTheBriefingLevelAllows() {
        let words = [medication(), bins].flatMap { checkIn in
            CheckInStep.allCases.flatMap { step in
                [BriefingLevel.off, .summary].map {
                    CheckInPlanner.wording(checkIn, step: step, level: $0, title: "Put the bins out")
                }
            }
        }
        for (title, body) in words {
            for secret in ["Sam", "Ella", "medication", "bins", "taken"] {
                #expect(!title.contains(secret) && !body.contains(secret))
            }
        }
    }

    @Test func wordingAtTitlesTimesAndNames() {
        let own = CheckInPlanner.wording(medication(), step: .banner, level: .details)
        #expect(own.title == "Sam, check-in")
        #expect(own.body == "Have you taken your morning medication?")
        let chore = CheckInPlanner.wording(bins, step: .banner, level: .details, title: "Put the bins out")
        #expect(chore.body == "Have you done Put the bins out?")
    }

    // MARK: History

    @Test func everyDueDayEndsWithExactlyOneEntry() throws {
        var log = CheckInLog.empty
        let checkIns = [medication(), bins]
        try log.answer(.done(at: date("2026-12-08T08:10:00Z")), for: medication(), now: date("2026-12-08T08:10:00Z"),
                       calendar: utc)
        try log.answer(.skip(at: date("2026-12-08T18:30:00Z")), for: bins, now: date("2026-12-08T18:30:00Z"),
                       calendar: utc)
        // Closed on several days, as the app would at each unlock.
        for now in ["2026-12-08T22:00:00Z", "2026-12-10T09:00:00Z", "2026-12-12T23:00:00Z", "2026-12-12T23:30:00Z"] {
            log.close(checkIns: checkIns, now: date(now), calendar: utc)
        }
        // Medication: 7 to 12 December, six days. Bins: only Tuesday the 8th.
        let med = log.entries.filter { $0.checkInID == "med" }
        #expect(med.count == 6)
        #expect(Set(med.map(\.day)).count == 6)
        #expect(med.filter { $0.outcome == .done }.count == 1)
        #expect(log.entries.filter { $0.checkInID == "bins" }.map(\.outcome) == [.skipped])
        #expect(log.open.isEmpty)
    }

    @Test func todayStaysOpenUntilItsLastTime() {
        var log = CheckInLog.empty
        log.close(checkIns: [medication()], now: date("2026-12-07T10:00:00Z"), calendar: utc)
        #expect(log.entries.isEmpty)
        log.close(checkIns: [medication()], now: date("2026-12-07T11:01:00Z"), calendar: utc)
        #expect(log.entries.map(\.outcome) == [.notMarked])
    }

    @Test func aPausedDayWritesNone() {
        var log = CheckInLog(pauses: [CheckInPause(from: date("2026-12-08T00:00:00Z"), until: date("2026-12-10T00:00:00Z"))])
        log.close(checkIns: [medication()], now: date("2026-12-10T23:00:00Z"), calendar: utc)
        #expect(log.entries.map(\.day) == ["2026-12-07", "2026-12-10"])
    }

    @Test func aMedicationCheckInCantBeDoneTwice() throws {
        var log = CheckInLog.empty
        let now = date("2026-12-10T08:14:00Z")
        try log.answer(.done(at: now), for: medication(), now: now, calendar: utc)
        #expect(throws: CheckInError.alreadyDone) {
            try log.answer(.done(at: now.addingTimeInterval(600)), for: medication(), now: now.addingTimeInterval(600),
                           calendar: utc)
        }
        #expect(log.entries.count == 1)
    }

    @Test func undoGoesBackToWaitingAndAsksAgain() throws {
        var log = CheckInLog.empty
        let now = date("2026-12-10T08:14:00Z")
        let morning = date("2026-12-10T07:00:00Z")
        log.noteAsks([date("2026-12-10T08:00:00Z"), date("2026-12-10T08:20:00Z")], for: medication(), now: morning,
                     calendar: utc)
        try log.answer(.done(at: now), for: medication(), now: now, calendar: utc)
        #expect(log.entries.first?.asks == 1)
        log.undo(medication(), now: now, calendar: utc)
        #expect(log.state(of: medication(), on: now, now: now, calendar: utc) == .waiting(laterUntil: nil))
        #expect(!CheckInPlanner.asks(for: medication(), now: now, log: log, level: .details, calendar: utc).isEmpty)
        try log.answer(.done(at: now), for: medication(), now: now, calendar: utc)
    }

    @Test func aPastDayCanBeCorrectedAndSaysSo() throws {
        var log = CheckInLog.empty
        let now = date("2026-12-10T12:00:00Z")
        log.close(checkIns: [medication()], now: now, calendar: utc)
        try log.correct(medication(), day: date("2026-12-08T12:00:00Z"), doneAt: date("2026-12-08T09:30:00Z"),
                        now: now, calendar: utc)
        let entry = log.entry("med", day: "2026-12-08")
        #expect(entry?.outcome == .done && entry?.addedLater == true)
        #expect(log.entries.filter { $0.day == "2026-12-08" }.count == 1)
        #expect(throws: CheckInError.notPast) {
            try log.correct(medication(), day: now, doneAt: nil, now: now, calendar: utc)
        }
    }

    @Test func aChoreTickedInRemindersCountsAsDone() {
        var log = CheckInLog.empty
        let ticked = date("2026-12-08T17:40:00Z")
        let reminder = FamilyReminder(id: "rem-bins", title: "Put the bins out", listID: "l", isDone: true, completed: ticked)
        log.absorb(reminders: [reminder], checkIns: [bins], now: date("2026-12-08T19:00:00Z"), calendar: utc)
        #expect(log.entry("bins", day: "2026-12-08")?.at == ticked)
        #expect(!(log.entries.first.map { "\($0)" } ?? "").contains("Put the bins out"))
    }

    @Test func forgettingACheckInDeletesItsHistory() throws {
        var log = CheckInLog.empty
        log.close(checkIns: [medication(), bins], now: date("2026-12-10T23:00:00Z"), calendar: utc)
        log.forget("med")
        #expect(log.entries.allSatisfy { $0.checkInID == "bins" })
    }

    @Test func todayLineCountsOnlyToday() throws {
        var log = CheckInLog.empty
        let now = date("2026-12-08T19:00:00Z")
        try log.answer(.done(at: now), for: bins, now: now, calendar: utc)
        #expect(CheckInPlanner.todayLine(checkIns: [medication(), bins], log: log, now: now, calendar: utc) == "1 of 2 done")
        #expect(CheckInPlanner.todayLine(checkIns: [bins], log: log, now: date("2026-12-09T19:00:00Z"), calendar: utc) == nil)
    }

    // MARK: Patterns

    @Test func noPatternFromFewerThanFiveEntries() throws {
        var log = CheckInLog.empty
        for day in 7...10 {
            let at = date("2026-12-\(day)T08:10:00Z")
            try log.answer(.done(at: at), for: medication(), now: at, calendar: utc)
        }
        #expect(CheckInPatterns.fact(medication(), log: log, calendar: utc) == nil)
        #expect(CheckInPatterns.usualDoneTime(medication(), log: log, calendar: utc) == nil)
        let at = date("2026-12-11T08:30:00Z")
        try log.answer(.done(at: at), for: medication(), now: at, calendar: utc)
        #expect(CheckInPatterns.fact(medication(), log: log, calendar: utc) == "Done 5 of the last 5 days")
        #expect(CheckInPatterns.usualDoneTime(medication(), log: log, calendar: utc)?.minutes == 8 * 60 + 10)
    }

    @Test func weeklyFactNamesTheDay() {
        let log = CheckInLog(entries: (1...8).map { week in
            CheckInEntry(checkInID: "bins", day: "2026-10-\(week < 10 ? "0" : "")\(week)",
                         outcome: week == 3 ? .notMarked : .done)
        })
        #expect(CheckInPatterns.fact(bins, log: log, calendar: utc) == "Done 7 of the last 8 Tuesdays")
    }

    // MARK: The app's side

    @Test func pendingRequestsNeverPassSixtyFour() {
        let most = 7 + TomorrowLine.scheduled + NudgeBuilder.maxClashNudges + 1 + NudgeBuilder.maxBirthdayNudges + TaskTimer.notifications
            + LeaveByPlanner.maxNudges + BillNudges.most + CheckInPlanner.budget
        #expect(most <= CheckInPlanner.systemLimit)
        let many = (0..<10).map { index in
            CheckIn(id: "c\(index)", subject: .own(question: "Q\(index)"), start: 6 * 60, lastAsk: 22 * 60, gap: 5,
                    maxTries: 60, keepAsking: true, created: created)
        }
        let asks = CheckInPlanner.plan(checkIns: many, now: date("2026-12-10T05:00:00Z"), log: .empty, level: .details,
                                       days: 7, calendar: utc)
        #expect(asks.count == CheckInPlanner.budget)
    }

    @Test func everyDaysFirstAskComesBeforeAnyRepeat() {
        // Three check-ins that keep asking ten times a day would fill the budget in two days if
        // taken soonest first. Each of the 7 days' first asks goes in before any repeat.
        let three = ["a", "b", "c"].map { id in
            CheckIn(id: id, subject: .own(question: "Q \(id)"), start: 8 * 60, lastAsk: 20 * 60, gap: 20, maxTries: 10,
                    keepAsking: true, created: created)
        }
        let now = date("2026-12-10T07:00:00Z")
        let asks = CheckInPlanner.plan(checkIns: three, now: now, log: .empty, level: .details, days: 7, calendar: utc)
        #expect(asks.count == CheckInPlanner.budget)
        let days = Set(asks.map { CheckInPlanner.stamp($0.fire, utc) })
        #expect(days.count == 7)
        for checkIn in three {
            for offset in 0..<7 {
                let day = CheckInPlanner.stamp(now.addingTimeInterval(Double(offset) * 86_400), utc)
                #expect(asks.contains { $0.checkInID == checkIn.id && $0.attempt == 0 && CheckInPlanner.stamp($0.fire, utc) == day })
            }
        }
        #expect(zip(asks, asks.dropFirst()).allSatisfy { $0.fire <= $1.fire })
    }

    @Test func theLastDayPlannedSaysToOpenInglenook() {
        let now = date("2026-12-10T07:00:00Z")
        let asks = CheckInPlanner.plan(checkIns: [medication(keepAsking: false)], now: now, log: .empty, level: .details,
                                       days: 3, calendar: utc)
        #expect(asks.count == 3)
        #expect(asks.last?.body == "Have you taken your morning medication? Open Inglenook to keep these coming.")
        #expect(asks.dropLast().allSatisfy { !$0.body.contains("keep these coming") })
        // Outside the vault at Counts only, it still says nothing about the check-in (rule 10).
        let counts = CheckInPlanner.plan(checkIns: [medication(keepAsking: false)], now: now, log: .empty, level: .summary,
                                         days: 3, calendar: utc)
        #expect(counts.last?.body == "A check-in is waiting. Open Inglenook to answer and to keep these coming.")
        #expect(counts.allSatisfy { !$0.body.contains("medication") && !$0.title.contains("Sam") })
    }

    @Test func eachCheckInSaysWhenItIsPlannedUntil() {
        let now = date("2026-12-10T07:00:00Z")
        let asks = CheckInPlanner.plan(checkIns: [medication(keepAsking: false), bins], now: now, log: .empty,
                                       level: .details, days: 7, calendar: utc)
        let until = CheckInPlanner.plannedUntil(asks)
        #expect(until["med"] == date("2026-12-16T08:00:00Z"))
        // The bins are Tuesdays, 15 December the only one in the week, and keep asking until 21:00.
        #expect(until["bins"] == date("2026-12-15T21:00:00Z"))
        #expect(CheckInPlanner.plannedUntil([]).isEmpty)
    }

    @Test func leaveByNudgesAreCappedAndCounted() {
        let now = date("2026-12-10T07:00:00Z")
        let events = (0..<12).map { index in
            FamilyEvent(id: "e\(index)", title: "Swimming \(index)", start: now.addingTimeInterval(Double(index + 2) * 3600),
                        end: now.addingTimeInterval(Double(index + 3) * 3600), calendarID: "family")
        }
        var times: [String: Date] = [:]
        for event in events { times[event.id] = event.start.addingTimeInterval(-1800) }
        let nudges = LeaveByPlanner.nudges(events: events, times: times, level: .details, now: now, calendar: utc)
        #expect(nudges.count == LeaveByPlanner.maxNudges)
        #expect(nudges.first?.body.contains("Swimming 0") == true)
    }

    @Test func planLooksAheadToLaterDays() throws {
        var log = CheckInLog.empty
        let now = date("2026-12-10T08:14:00Z")
        try log.answer(.done(at: now), for: medication(keepAsking: false), now: now, calendar: utc)
        let asks = CheckInPlanner.plan(checkIns: [medication(keepAsking: false)], now: now, log: log, level: .details,
                                       days: 3, calendar: utc)
        #expect(asks.map(\.fire) == [date("2026-12-11T08:00:00Z"), date("2026-12-12T08:00:00Z")])
    }

    @Test func exportsHistoryAsCSV() {
        let log = CheckInLog(entries: [
            CheckInEntry(checkInID: "med", day: "2026-12-08", outcome: .done, at: date("2026-12-08T08:14:00Z"), asks: 2,
                         note: "Before \"breakfast\"", planned: 5),
            CheckInEntry(checkInID: "med", day: "2026-12-07", outcome: .notMarked, asks: 10, putOffs: 1, addedLater: true),
            CheckInEntry(checkInID: "bins", day: "2026-12-08", outcome: .skipped)
        ])
        let csv = CheckInExport.csv(medication(), title: "Morning \"meds\"", log: log, calendar: utc)
        let quoted = #""Morning ""meds""""#
        #expect(csv == [
            "Check-in,Day,Outcome,Time,Asks,Put off,Added later,Planned minutes,Note",
            quoted + ",2026-12-07,Not marked,,10,1,Yes,,",
            quoted + #",2026-12-08,Done,08:14,2,0,No,5,"Before ""breakfast""""#
        ].joined(separator: "\n") + "\n")
    }

    @Test func aVaultFromBeforeCheckInsStillOpens() throws {
        let old = try JSONEncoder().encode(Vault.fresh)
        var json = try #require(JSONSerialization.jsonObject(with: old) as? [String: Any])
        json["checkIns"] = nil
        json["checkInLog"] = nil
        let vault = try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(vault.checkIns.isEmpty && vault.checkInLog == .empty)
    }

    @Test func countsOnlyAsksThatWentOff() throws {
        var log = CheckInLog.empty
        let fires = CheckInPlanner.asks(for: medication(), now: date("2026-12-10T07:00:00Z"), log: log, level: .details,
                                        calendar: utc).map(\.fire)
        log.noteAsks(fires, for: medication(), now: date("2026-12-10T07:00:00Z"), calendar: utc)
        // Put off at 08:30 after two asks; the new chain from 08:40 asks twice more before Done at 09:05.
        try log.answer(.later(until: date("2026-12-10T08:40:00Z")), for: medication(), now: date("2026-12-10T08:30:00Z"),
                       calendar: utc)
        let after = CheckInPlanner.asks(for: medication(), now: date("2026-12-10T08:30:00Z"), log: log, level: .details,
                                        calendar: utc).map(\.fire)
        log.noteAsks(after, for: medication(), now: date("2026-12-10T08:30:00Z"), calendar: utc)
        try log.answer(.done(at: date("2026-12-10T09:05:00Z")), for: medication(), now: date("2026-12-10T09:05:00Z"),
                       calendar: utc)
        #expect(log.entries.first?.asks == 4)
        #expect(log.entries.first?.putOffs == 1)
    }

    @Test func anUnansweredDayCountsEveryAsk() {
        var log = CheckInLog.empty
        let fires = CheckInPlanner.asks(for: medication(), now: date("2026-12-10T07:00:00Z"), log: log, level: .details,
                                        calendar: utc).map(\.fire)
        log.noteAsks(fires, for: medication(), now: date("2026-12-10T07:00:00Z"), calendar: utc)
        log.close(checkIns: [medication()], now: date("2026-12-10T23:00:00Z"), calendar: utc)
        #expect(log.entry("med", day: "2026-12-10")?.asks == 10)
    }

    // MARK: Routines

    var morning: CheckIn {
        CheckIn(id: "morning", subject: .own(question: "Morning"), person: "Sam", start: 7 * 60, lastAsk: 9 * 60,
                keepAsking: true, created: created, routine: ["Medication", " Breakfast ", "", "Teeth"])
    }

    @Test func aRoutineShowsOneStepAtATime() throws {
        var log = CheckInLog.empty
        let now = date("2026-12-10T07:05:00Z")
        #expect(morning.routineSteps == ["Medication", "Breakfast", "Teeth"])
        #expect(log.currentStep(of: morning, now: now, calendar: utc) == 0)
        #expect(try log.completeStep(morning, at: now, now: now, calendar: utc) == false)
        #expect(log.currentStep(of: morning, now: now, calendar: utc) == 1)
        let ask = CheckInPlanner.asks(for: morning, now: now, log: log, level: .details, calendar: utc).first
        #expect(ask?.body == "Morning: Breakfast, 2 of 3")
        #expect(try log.completeStep(morning, at: now, now: now, calendar: utc) == false)
        #expect(try log.completeStep(morning, at: date("2026-12-10T07:40:00Z"), now: now, calendar: utc) == true)
        #expect(log.state(of: morning, on: now, now: now, calendar: utc) == .done(at: date("2026-12-10T07:40:00Z")))
        #expect(log.currentStep(of: morning, now: now, calendar: utc) == nil)
    }

    @Test func undoingARoutineGoesBackToItsLastStep() throws {
        var log = CheckInLog.empty
        let now = date("2026-12-10T07:05:00Z")
        for _ in 0..<3 { try log.completeStep(morning, at: now, now: now, calendar: utc) }
        log.undo(morning, now: now, calendar: utc)
        #expect(log.currentStep(of: morning, now: now, calendar: utc) == 2)
    }

    @Test func aRoutineSaysNoStepBelowTitlesTimesAndNames() {
        let words = CheckInPlanner.wording(morning, step: .banner, level: .summary, routineStep: 1)
        #expect(!words.body.contains("Breakfast") && !words.title.contains("Sam"))
    }

    @Test func aSingleQuestionIsDoneInOneStep() throws {
        var log = CheckInLog.empty
        let now = date("2026-12-10T08:14:00Z")
        #expect(try log.completeStep(medication(), at: now, now: now, calendar: utc) == true)
        #expect(log.currentStep(of: medication(), now: now, calendar: utc) == nil)
    }

    @Test func aCheckInSavedBeforeRoutinesStillLoads() throws {
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(medication())) as? [String: Any])
        json["routine"] = nil
        let loaded = try JSONDecoder().decode(CheckIn.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(loaded.routineSteps.isEmpty && loaded == medication())
    }

    // MARK: After the last event

    /// Evenings, 18:00 to 21:00, waiting for the day's last event.
    var winddown: CheckIn {
        CheckIn(id: "evening", subject: .own(question: "Have you packed your bag for tomorrow?"), person: "Ella",
                start: 18 * 60, lastAsk: 21 * 60, gap: 30, keepAsking: true, created: created, afterLastEvent: true)
    }

    func event(_ id: String, _ start: String, _ end: String, allDay: Bool = false) -> FamilyEvent {
        FamilyEvent(id: id, title: id, start: date(start), end: date(end), isAllDay: allDay, calendarID: "family")
    }

    @Test func startsWhenTheLastEventEndsInPlaceOfTheClockTime() {
        let ends = CheckInPlanner.lastEventEnds([
            event("Swimming", "2026-12-10T16:00:00Z", "2026-12-10T17:00:00Z"),
            event("Choir", "2026-12-10T19:00:00Z", "2026-12-10T19:45:00Z"),
            event("School trip", "2026-12-10T00:00:00Z", "2026-12-11T00:00:00Z", allDay: true),
            event("Dentist", "2026-12-11T15:00:00Z", "2026-12-11T15:30:00Z"),
        ], calendar: utc)
        #expect(ends == ["2026-12-10": date("2026-12-10T19:45:00Z"), "2026-12-11": date("2026-12-11T15:30:00Z")])

        let asks = CheckInPlanner.plan(checkIns: [winddown], now: date("2026-12-10T07:00:00Z"), log: .empty,
                                       level: .details, lastEventEnds: ends, days: 2, calendar: utc)
        let thursday = asks.filter { $0.fire < date("2026-12-11T00:00:00Z") }.map(\.fire)
        #expect(thursday == [date("2026-12-10T19:45:00Z"), date("2026-12-10T20:15:00Z"), date("2026-12-10T20:45:00Z")])
        // Friday's last event ends before the clock time, and the check-in follows it.
        #expect(asks.first { $0.fire > date("2026-12-11T00:00:00Z") }?.fire == date("2026-12-11T15:30:00Z"))
    }

    @Test func aDayWithNoEventsStartsAtTheClockTime() {
        let asks = CheckInPlanner.asks(for: winddown, now: date("2026-12-10T07:00:00Z"), log: .empty,
                                       level: .details, lastEventEnd: nil, calendar: utc)
        #expect(asks.first?.fire == date("2026-12-10T18:00:00Z"))
    }

    @Test func anEventThatRunsLateLeavesOneAskAtTheLastTime() {
        let asks = CheckInPlanner.asks(for: winddown, now: date("2026-12-10T07:00:00Z"), log: .empty, level: .details,
                                       lastEventEnd: date("2026-12-10T22:30:00Z"), calendar: utc)
        #expect(asks.map(\.fire) == [date("2026-12-10T21:00:00Z")])
    }

    @Test func aCheckInOnTheClockIgnoresEvents() throws {
        let asks = CheckInPlanner.asks(for: medication(), now: date("2026-12-10T07:00:00Z"), log: .empty, level: .details,
                                       lastEventEnd: date("2026-12-10T09:30:00Z"), calendar: utc)
        #expect(asks.first?.fire == date("2026-12-10T08:00:00Z"))
        // Saved before this existed: loads as on the clock.
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(winddown)) as? [String: Any])
        json["afterLastEvent"] = nil
        let loaded = try JSONDecoder().decode(CheckIn.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(!loaded.startsAfterLastEvent)
    }
}
