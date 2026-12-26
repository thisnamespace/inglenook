import Foundation
import Testing
@testable import InglenookCore

@Suite("Check-in ledger")
struct CheckInLedgerTests {
    var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    func date(_ text: String) -> Date {
        ISO8601DateFormatter().date(from: text)!
    }

    /// Created Monday 7 December 2026. Invented people only.
    var medication: CheckIn {
        CheckIn(id: "med", subject: .own(question: "Have you taken your morning medication?"), person: "Sam",
                start: 8 * 60, lastAsk: 11 * 60, isMedication: true, created: date("2026-12-07T00:00:00Z"))
    }

    func line(_ time: String, checkIn: String = "med") -> CheckInLedger.Line {
        CheckInLedger.Line(checkIn: checkIn, day: CheckInPlanner.stamp(date(time), utc), at: date(time))
    }

    @Test func aLineHoldsOnlyTheIdTheDayAndTheTime() throws {
        let data = CheckInLedger.encode(line("2026-12-10T08:05:00Z"))
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(object.keys) == ["at", "checkIn", "day"])
        let text = String(decoding: data, as: UTF8.self)
        #expect(!text.contains("Sam"))
        #expect(!text.contains("medication"))
        #expect(text.hasSuffix("\n"))
    }

    @Test func linesAreReadBackAndABrokenOneIsPassedOver() {
        let first = line("2026-12-10T08:05:00Z"), second = line("2026-12-11T08:10:00Z")
        var data = CheckInLedger.encode(first)
        data.append(Data("not a line\n".utf8))
        data.append(CheckInLedger.encode(second))
        #expect(CheckInLedger.lines(from: data) == [first, second])
        #expect(CheckInLedger.lines(from: Data()).isEmpty)
    }

    @Test func unlockingRecordsDoneAtTheTimeItWasPressed() {
        var log = CheckInLog.empty
        let now = date("2026-12-10T09:30:00Z")
        let recorded = log.absorb(ledger: [line("2026-12-10T08:05:00Z")], checkIns: [medication], now: now, calendar: utc)
        #expect(recorded == 1)
        #expect(log.state(of: medication, on: now, now: now, calendar: utc) == .done(at: date("2026-12-10T08:05:00Z")))
    }

    @Test func aPressOnADayThatHasPassedIsRecordedForThatDay() {
        var log = CheckInLog.empty
        let now = date("2026-12-11T07:00:00Z")
        log.absorb(ledger: [line("2026-12-10T08:05:00Z")], checkIns: [medication], now: now, calendar: utc)
        log.close(checkIns: [medication], now: now, calendar: utc)
        let entry = log.entry("med", day: CheckInPlanner.stamp(date("2026-12-10T08:05:00Z"), utc))
        #expect(entry?.outcome == .done)
        #expect(entry?.at == date("2026-12-10T08:05:00Z"))
    }

    @Test func aLineForACheckInThatNoLongerExistsIsDropped() {
        var log = CheckInLog.empty
        let recorded = log.absorb(ledger: [line("2026-12-10T08:05:00Z", checkIn: "gone")], checkIns: [medication],
                                  now: date("2026-12-10T09:30:00Z"), calendar: utc)
        #expect(recorded == 0)
        #expect(log == .empty)
    }

    @Test func aSecondPressTheSameDayKeepsTheFirstTime() {
        var log = CheckInLog.empty
        let now = date("2026-12-10T09:30:00Z")
        let recorded = log.absorb(ledger: [line("2026-12-10T08:25:00Z"), line("2026-12-10T08:05:00Z")],
                                  checkIns: [medication], now: now, calendar: utc)
        #expect(recorded == 1)
        #expect(log.state(of: medication, on: now, now: now, calendar: utc) == .done(at: date("2026-12-10T08:05:00Z")))
    }

    @Test func aLateDoneReplacesNotMarked() {
        var log = CheckInLog.empty
        // Opened at 11:30, after the last ask: the day is closed as Not marked.
        log.close(checkIns: [medication], now: date("2026-12-10T11:30:00Z"), calendar: utc)
        #expect(log.entry("med", day: "2026-12-10")?.outcome == .notMarked)
        // Done pressed on the lock screen at 11:40 the same day.
        let recorded = log.absorb(ledger: [line("2026-12-10T11:40:00Z")], checkIns: [medication],
                                  now: date("2026-12-10T12:00:00Z"), calendar: utc)
        #expect(recorded == 1)
        #expect(log.entry("med", day: "2026-12-10")?.outcome == .done)
        #expect(log.entries.filter { $0.day == "2026-12-10" }.count == 1)
        // And in the app, Done on a day showing Not marked is offered and recorded too.
        var inApp = CheckInLog.empty
        inApp.close(checkIns: [medication], now: date("2026-12-10T11:30:00Z"), calendar: utc)
        let state = inApp.state(of: medication, on: date("2026-12-10T11:45:00Z"), now: date("2026-12-10T11:45:00Z"), calendar: utc)
        #expect(state == .notMarked)
        #expect(state.takesDone)
        #expect(!CheckInState.done(at: nil).takesDone && !CheckInState.notDue.takesDone)
        #expect(throws: Never.self) {
            try inApp.completeStep(medication, at: date("2026-12-10T11:45:00Z"), now: date("2026-12-10T11:45:00Z"), calendar: utc)
        }
        #expect(inApp.entry("med", day: "2026-12-10")?.outcome == .done)
    }

    @Test func aPressAfterMidnightForYesterdaysAskIsDropped() {
        var log = CheckInLog.empty
        let pressed = CheckInLedger.Line(checkIn: "med", day: "2026-12-10", at: date("2026-12-11T00:10:00Z"))
        #expect(pressed.day == CheckInPlanner.stamp(date("2026-12-10T08:00:00Z"), utc))
        #expect(log.absorb(ledger: [pressed], checkIns: [medication], now: date("2026-12-11T07:00:00Z"), calendar: utc) == 0)
    }

    // MARK: What the widget and Siri may see

    var bins: CheckIn {
        CheckIn(id: "bins", subject: .reminder(id: "rem-bins"), person: "Ella", weekdays: [5],
                start: 18 * 60, lastAsk: 21 * 60, created: date("2026-12-07T00:00:00Z"))
    }

    @Test func countsOnlyKeepsNoQuestionOutsideTheVault() throws {
        // Thursday 10 December 2026.
        let now = date("2026-12-10T07:00:00Z")
        let items = CheckInPlanner.lockScreenItems(checkIns: [medication, bins], log: .empty, level: .summary,
                                                   titles: ["rem-bins": "Put the bins out"], now: now, calendar: utc)
        #expect(items.count == 8)
        #expect(items.allSatisfy { $0.title == nil })
        let text = String(decoding: try JSONEncoder().encode(LockScreenSettings(level: .summary, checkIns: items)), as: UTF8.self)
        #expect(!text.contains("medication"))
        #expect(!text.contains("bins out"))
        #expect(!text.contains("Sam"))
        #expect(!text.contains("Ella"))
    }

    @Test func detailsKeepsTheQuestionAndNeverTheName() throws {
        let now = date("2026-12-10T07:00:00Z")
        let items = CheckInPlanner.lockScreenItems(checkIns: [medication, bins], log: .empty, level: .details,
                                                   titles: ["rem-bins": "Put the bins out"], now: now, days: 1, calendar: utc)
        #expect(items.map(\.title) == ["Have you taken your morning medication?", "Put the bins out"])
        let text = String(decoding: try JSONEncoder().encode(items), as: UTF8.self)
        #expect(!text.contains("Sam"))
        #expect(!text.contains("Ella"))
    }

    @Test func nothingIsKeptWithTheBriefingOffOrOnceAnswered() throws {
        let now = date("2026-12-10T08:30:00Z")
        #expect(CheckInPlanner.lockScreenItems(checkIns: [medication], log: .empty, level: .off, now: now, calendar: utc).isEmpty)
        var log = CheckInLog.empty
        try log.answer(.done(at: now), for: medication, now: now, calendar: utc)
        let items = CheckInPlanner.lockScreenItems(checkIns: [medication], log: log, level: .details, now: now, days: 2, calendar: utc)
        #expect(items.map(\.day) == [CheckInPlanner.stamp(date("2026-12-11T08:00:00Z"), utc)])
    }

    @Test func aRoutineIsLeftOutBecauseAStepNeedsTheVault() {
        var routine = medication
        routine.routine = ["Breakfast", "Tablets"]
        let items = CheckInPlanner.lockScreenItems(checkIns: [routine], log: .empty, level: .details,
                                                   now: date("2026-12-10T07:00:00Z"), calendar: utc)
        #expect(items.isEmpty)
    }

    @Test func waitingIsTodayNotTickedAndForTheWidgetStarted() {
        let now = date("2026-12-10T08:30:00Z")
        let items = CheckInPlanner.lockScreenItems(checkIns: [medication, bins], log: .empty, level: .details, now: now, calendar: utc)
        #expect(CheckInPlanner.waiting(items, ledger: [], now: now, calendar: utc).map(\.checkIn) == ["med", "bins"])
        #expect(CheckInPlanner.waiting(items, ledger: [], now: now, started: true, calendar: utc).map(\.checkIn) == ["med"])
        #expect(CheckInPlanner.waiting(items, ledger: [line("2026-12-10T08:05:00Z")], now: now, calendar: utc).map(\.checkIn) == ["bins"])
    }

    // MARK: How long history is kept

    @Test func historyIsKeptForTheTimeChosen() throws {
        var log = CheckInLog.empty
        let old = date("2026-06-01T08:05:00Z"), recent = date("2026-12-09T08:05:00Z")
        var early = medication
        early.created = date("2026-05-01T00:00:00Z")
        try log.answer(.done(at: old), for: early, now: old, calendar: utc)
        try log.answer(.done(at: recent), for: early, now: recent, calendar: utc)
        let now = date("2026-12-10T07:00:00Z")

        var year = log
        year.close(checkIns: [early], now: now, calendar: utc, keepDays: CheckInHistoryLength.oneYear.days)
        #expect(year.entry("med", day: "2026-06-01")?.outcome == .done)

        var forGood = log
        forGood.close(checkIns: [early], now: now, calendar: utc, keepDays: CheckInHistoryLength.untilDeleted.days)
        #expect(forGood.entry("med", day: "2026-06-01")?.outcome == .done)

        var months = log
        months.close(checkIns: [early], now: now, calendar: utc, keepDays: CheckInHistoryLength.threeMonths.days)
        #expect(months.entry("med", day: "2026-06-01") == nil)
        #expect(months.entry("med", day: "2026-12-09")?.outcome == .done)
        #expect(months.entries.allSatisfy { $0.day >= "2026-09-09" })
    }

    @Test func aVaultFromBeforeTheSettingKeepsAYear() throws {
        var vault = Vault.fresh
        #expect(vault.checkInHistory == .oneYear)
        vault.checkInHistory = .threeMonths
        let back = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
        #expect(back.checkInHistory == .threeMonths)
    }
}
