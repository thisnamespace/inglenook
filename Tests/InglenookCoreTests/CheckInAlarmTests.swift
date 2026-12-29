import Foundation
import Testing
@testable import InglenookCore

/// The alarm a check-in may finish with (roadmap 8.5): off until switched on, only after its other
/// asks, never two for one check-in on a day, and gone with any answer. Invented people only.
@Suite("A check-in's alarm")
struct CheckInAlarmTests {
    var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    var seven: Date { date("2026-12-10T07:00:00Z") }
    let day = "2026-12-10"

    func medication(id: String = "med", start: Int = 8 * 60, lastAsk: Int = 11 * 60, gap: Int = 20, maxTries: Int = 10,
                    steps: [CheckInStep] = [.banner, .voice, .alarm], created: Date? = nil) -> CheckIn {
        CheckIn(id: id, subject: .own(question: "Have you taken your morning medication?"), person: "Sam Ashby",
                start: start, lastAsk: lastAsk, gap: gap, maxTries: maxTries, keepAsking: true, steps: steps,
                created: created ?? date("2026-12-07T00:00:00Z"))
    }

    func asks(_ checkIns: [CheckIn], now: Date? = nil, log: CheckInLog = .empty, days: Int = 1) -> [CheckInAsk] {
        CheckInPlanner.plan(checkIns: checkIns, now: now ?? seven, log: log, level: .details, days: days, alarms: true, calendar: utc)
    }

    func plan(_ checkIns: [CheckIn], now: Date? = nil, log: CheckInLog = .empty, level: BriefingLevel = .details,
              days: Int = 1) -> CheckInAlarmPlan {
        CheckInPlanner.alarms(checkIns: checkIns, asks: asks(checkIns, now: now, log: log, days: days), now: now ?? seven,
                              log: log, level: level, days: days, calendar: utc)
    }

    // MARK: For which, and when

    @Test func thereIsNoneUntilItIsSwitchedOn() {
        let plain = CheckIn(subject: .own(question: "Fed the fish?"), start: 480, lastAsk: 660, created: seven)
        #expect(!plain.finishesWithAlarm)
        #expect(plan([medication(steps: [.banner, .voice, .voiceTwice])]) == .empty)
        #expect(plan([medication()]).alarms.count == 1)
    }

    @Test func itRingsAGapAfterTheLastTry() {
        let checkIn = medication(maxTries: 3)
        #expect(asks([checkIn]).map(\.fire) == ["08:00", "08:20", "08:40"].map { date("2026-12-10T\($0):00Z") })
        #expect(plan([checkIn]).alarms.map(\.fire) == [date("2026-12-10T09:00:00Z")])
    }

    @Test func itRingsAtTheLastTimeInPlaceOfAnAskThere() {
        let last = date("2026-12-10T11:00:00Z")
        #expect(asks([medication()]).last?.fire == date("2026-12-10T10:40:00Z"))
        #expect(plan([medication()]).alarms.map(\.fire) == [last])
        // On a device that can't ring one, the ask keeps its place, and is an ordinary one.
        let without = CheckInPlanner.plan(checkIns: [medication()], now: seven, log: .empty, level: .details, calendar: utc)
        #expect(without.last?.fire == last)
        #expect(!without.contains { $0.step == .alarm })
    }

    @Test func itAlwaysComesAfterAnAskAndNeverAfterTheLastTime() {
        for lastAsk in stride(from: 480, through: 660, by: 1) {
            for gap in [5, 20, 45, 120] {
                for tries in [1, 2, 10] {
                    let checkIn = medication(lastAsk: lastAsk, gap: gap, maxTries: tries)
                    let before = asks([checkIn])
                    #expect(!before.isEmpty)
                    let alarms = plan([checkIn]).alarms
                    #expect(alarms.count == (lastAsk == 480 ? 0 : 1))
                    guard let alarm = alarms.first else { continue }
                    #expect(before.allSatisfy { $0.fire < alarm.fire })
                    #expect(alarm.fire <= date("2026-12-10T00:00:00Z").addingTimeInterval(Double(lastAsk) * 60))
                    // Time to answer the ask before it, wherever there was more than one.
                    if before.count > 1 { #expect(alarm.fire.timeIntervalSince(before[before.count - 1].fire) >= 300) }
                }
            }
        }
    }

    @Test func onePerDayHoweverOftenItIsPlanned() {
        let week = plan([medication()], days: 7)
        #expect(week.alarms.count == 7)
        #expect(Set(week.alarms.map(\.id)).count == 7)
        #expect(Set(week.alarms.map { CheckInPlanner.stamp($0.fire, utc) }).count == 7)
        // Planned again after Ask me later, it has the same id, so it takes the old one's place.
        var log = CheckInLog.empty
        let now = date("2026-12-10T08:05:00Z")
        try? log.answer(.later(until: date("2026-12-10T09:05:00Z")), for: medication(maxTries: 2), now: now, calendar: utc)
        let later = plan([medication(maxTries: 2)], now: now, log: log)
        #expect(later.alarms.map(\.id) == [CheckInPlanner.alarmID("med", day: day)])
        #expect(later.alarms.map(\.fire) == [date("2026-12-10T09:45:00Z")])
    }

    @Test func itStillRingsOnceTheAsksHaveGone() {
        // Opened at 10:50: the asks went, unanswered, and only the alarm is left.
        let now = date("2026-12-10T10:50:00Z")
        #expect(asks([medication()], now: now).isEmpty)
        #expect(plan([medication()], now: now).alarms.count == 1)
    }

    @Test func aCheckInMadeLateRingsOnlyAfterAnAskOfItsOwn() {
        let made = date("2026-12-10T10:50:00Z")
        let late = medication(created: made)
        #expect(asks([late], now: made).map(\.fire) == [date("2026-12-10T11:00:00Z")])
        #expect(plan([late], now: made).alarms.isEmpty)
    }

    @Test func aDayWhoseAsksFoundNoRoomGetsNone() {
        let checkIn = medication()
        #expect(CheckInPlanner.alarms(checkIns: [checkIn], asks: [], now: seven, log: .empty, level: .details, calendar: utc)
            .alarms.isEmpty)
    }

    @Test func aPauseStopsItAndADayNotDueHasNone() {
        var log = CheckInLog.empty
        log.pauses = [CheckInPause(from: date("2026-12-10T10:00:00Z"), until: date("2026-12-10T12:00:00Z"))]
        #expect(plan([medication()], log: log).alarms.isEmpty)
        var tuesdays = medication()
        tuesdays.weekdays = [3]
        #expect(plan([tuesdays]).alarms.isEmpty)
    }

    // MARK: What cancels it

    @Test func doneSkipAndLaterEachCancelIt() throws {
        let checkIn = medication(), now = date("2026-12-10T10:59:00Z"), id = CheckInPlanner.alarmID("med", day: day)
        let ringing = date("2026-12-10T11:00:30Z")
        for answer in [CheckInAnswer.done(at: now), .skip(at: now), .later(until: date("2026-12-10T11:30:00Z"))] {
            var log = CheckInLog.empty
            try log.answer(answer, for: checkIn, now: now, calendar: utc)
            #expect(plan([checkIn], now: now, log: log).alarms.isEmpty)
            // Ringing already: it stops too.
            let after = plan([checkIn], now: ringing, log: log)
            #expect(!after.leavesAlone(id, ringing: true, fire: date("2026-12-10T11:00:00Z"), now: ringing))
        }
    }

    @Test func doneOnAnotherDeviceStopsItOnceItArrives() throws {
        let checkIn = medication(), now = date("2026-12-10T11:00:30Z")
        var arrived = CheckInLog.empty
        arrived.entries = [CheckInEntry(checkInID: "med", day: day, outcome: .done, at: date("2026-12-10T10:55:00Z"))]
        let after = plan([checkIn], now: now, log: arrived)
        #expect(after == .empty)
    }

    @Test func deletingItOrSwitchingTheBriefingOffCancelsIt() {
        let id = CheckInPlanner.alarmID("med", day: day), eleven = date("2026-12-10T11:00:00Z")
        for gone in [plan([]), plan([medication()], level: .off), plan([medication(steps: [.banner])])] {
            #expect(gone == .empty)
            #expect(!gone.leavesAlone(id, ringing: false, fire: eleven, now: seven))
            #expect(!gone.leavesAlone(id, ringing: true, fire: eleven, now: eleven))
        }
    }

    @Test func switchingStrongerAsksOffTakesItAwayAndBackOnRestoresIt() {
        let saved = medication()
        for feature in [ExtraSupportFeature.ladder, .keepAsking] {
            let without = ExtraSupport(asked: true, features: ExtraSupport.recommended.subtracting([feature]))
            #expect(!without.applied(to: saved).finishesWithAlarm)
        }
        #expect(!ExtraSupport.off.applied(to: saved).finishesWithAlarm)
        #expect(ExtraSupport(asked: true, features: ExtraSupport.recommended).applied(to: saved).finishesWithAlarm)
    }

    /// Inglenook plans again whenever the calendar changes. That must not silence one that is ringing.
    @Test func planningAgainLeavesAnUnansweredAlarmRinging() {
        let eleven = date("2026-12-10T11:00:00Z"), now = date("2026-12-10T11:00:30Z")
        let id = CheckInPlanner.alarmID("med", day: day)
        let again = plan([medication()], now: now)
        #expect(again.leavesAlone(id, ringing: true, fire: eleven, now: now))
        #expect(again.leavesAlone(id, ringing: false, fire: eleven, now: now))
        // Set for later than now thinks it should be, as after its times were changed: it goes.
        #expect(!again.leavesAlone(id, ringing: false, fire: date("2026-12-10T12:00:00Z"), now: now))
        // Yesterday's goes too, and one Inglenook doesn't know.
        #expect(!again.leavesAlone(CheckInPlanner.alarmID("med", day: "2026-12-09"), ringing: true, fire: nil, now: now))
        #expect(!again.leavesAlone(UUID(), ringing: true, fire: eleven, now: now))
    }

    @Test func oneAboutToRingIsNotTakenAwayAndSetTooLate() {
        let eleven = date("2026-12-10T11:00:00Z"), now = date("2026-12-10T10:59:59Z")
        let again = plan([medication()], now: now), id = CheckInPlanner.alarmID("med", day: day)
        #expect(again.leavesAlone(id, ringing: false, fire: eleven, now: now))
        #expect(!plan([medication()]).leavesAlone(id, ringing: false, fire: eleven, now: seven))
    }

    // MARK: What it says

    @Test func itsWordsFollowTheBriefingLevel() {
        let details = plan([medication()]).alarms.first?.title
        #expect(details == "Sam Ashby, check-in: Have you taken your morning medication?")
        #expect(plan([medication()], level: .summary).alarms.first?.title == "A check-in is waiting")
        var nobody = medication()
        nobody.person = nil
        #expect(CheckInPlanner.alarmTitle(nobody, level: .details) == "Have you taken your morning medication?")
    }

    /// An alarm shows on a locked phone whatever Show Previews says, so it says what a notification would.
    @Test func withPreviewsHiddenItSaysOnlyWhatANotificationDoes() throws {
        let alarm = try #require(plan([medication()]).alarms.first)
        #expect(alarm.title(previewsAlwaysShow: true) == alarm.title)
        #expect(alarm.title(previewsAlwaysShow: false) == NotificationPreview.checkIn.placeholder)
    }

    @Test func itsIdentifierSaysNothingAndIsTheSameEachTime() {
        let id = CheckInPlanner.alarmID("med", day: day)
        #expect(id == CheckInPlanner.alarmID("med", day: day))
        #expect(id != CheckInPlanner.alarmID("med", day: "2026-12-11"))
        #expect(id != CheckInPlanner.alarmID("bins", day: day))
    }

    @Test func itHasNoSpokenClip() {
        let clips = CheckInPlanner.clips(checkIns: [medication()], level: .details)
        #expect(clips.map(\.step) == [.voice])
    }
}
