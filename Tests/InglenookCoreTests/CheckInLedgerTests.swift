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

    @Test func aPressAfterMidnightForYesterdaysAskIsDropped() {
        var log = CheckInLog.empty
        let pressed = CheckInLedger.Line(checkIn: "med", day: "2026-12-10", at: date("2026-12-11T00:10:00Z"))
        #expect(pressed.day == CheckInPlanner.stamp(date("2026-12-10T08:00:00Z"), utc))
        #expect(log.absorb(ledger: [pressed], checkIns: [medication], now: date("2026-12-11T07:00:00Z"), calendar: utc) == 0)
    }
}
