import Foundation
import Testing
@testable import InglenookCore

/// Lowering the level outside the lock: nothing already scheduled or showing may say more than
/// the new level allows (rule 10). Invented people only.
@Suite("Changing the level outside the lock")
struct OutsideLevelChangeTests {
    var medication: CheckIn {
        CheckIn(id: "med", subject: .own(question: "Have you taken your morning medication?"), person: "Robin Ashby",
                start: 8 * 60, lastAsk: 11 * 60, keepAsking: true, steps: [.banner, .voice, .voiceTwice],
                created: Date(timeIntervalSince1970: 1_796_601_600))
    }

    @Test func fromTitlesToCountsTakesDownEverythingThatNamedSomething() {
        let change = OutsideLevelChange(from: .details, to: .summary)
        #expect(change.lowered)
        #expect(change.takeDown == Set(LockScreenItem.allCases))
        #expect(change.reword == Set(LockScreenItem.allCases))
    }

    @Test func fromCountsToOffTakesDownTheBriefingAndNudgesButLeavesCheckInsAndTimers() {
        let change = OutsideLevelChange(from: .summary, to: .off)
        #expect(change.lowered)
        #expect(change.takeDown == [.briefing, .nudge, .voiceClip, .checkInAlarm])
        // A check-in at Counts only already says just "A check-in is waiting", as it does with the briefing off.
        #expect(!change.takeDown.contains(.checkIn))
        #expect(!change.takeDown.contains(.taskTimer))
        #expect(!change.takeDown.contains(.sitWithMe))
    }

    @Test func fromTitlesToOffTakesDownEverything() {
        #expect(OutsideLevelChange(from: .details, to: .off).takeDown == Set(LockScreenItem.allCases))
    }

    @Test func raisingTakesNothingDownButRewords() {
        let change = OutsideLevelChange(from: .summary, to: .details)
        #expect(!change.lowered)
        #expect(change.takeDown.isEmpty)
        #expect(change.reword == Set(LockScreenItem.allCases))
        #expect(OutsideLevelChange(from: .off, to: .summary).takeDown.isEmpty)
    }

    @Test func noChangeDoesNothing() {
        for level in BriefingLevel.allCases {
            let change = OutsideLevelChange(from: level, to: level)
            #expect(!change.lowered)
            #expect(change.takeDown.isEmpty)
            #expect(change.reword.isEmpty)
        }
    }

    @Test func eachNotificationIsKnownByItsIdentifier() {
        #expect(LockScreenItem(notificationID: "briefing-3") == .briefing)
        #expect(LockScreenItem(notificationID: "nudge-abc") == .nudge)
        #expect(LockScreenItem(notificationID: TaskTimer.notificationID) == .taskTimer)
        #expect(LockScreenItem(notificationID: "someone-elses") == nil)
        // A real check-in ask's key.
        let ask = CheckInPlanner.plan(checkIns: [medication], now: Date(timeIntervalSince1970: 1_796_601_600 + 7 * 3600),
                                      log: .empty, level: .details, days: 1, calendar: Self.utc).first
        #expect(ask.map { LockScreenItem(notificationID: $0.key) } == .checkIn)
    }

    @Test func onlyTheDeliveredNotificationsThatSayTooMuchAreRemoved() {
        let ids = ["briefing-0", "nudge-x", "checkin-y", TaskTimer.notificationID, "not-ours"]
        #expect(OutsideLevelChange(from: .summary, to: .off).delivered(toRemove: ids) == ["briefing-0", "nudge-x"])
        #expect(OutsideLevelChange(from: .details, to: .summary).delivered(toRemove: ids)
                == ["briefing-0", "nudge-x", "checkin-y", TaskTimer.notificationID])
        #expect(OutsideLevelChange(from: .off, to: .details).delivered(toRemove: ids).isEmpty)
    }

    @Test func theLiveActivitiesAreTheTimerAndSitWithMe() {
        #expect(LockScreenItem.allCases.filter(\.isLiveActivity) == [.taskTimer, .sitWithMe])
    }

    // MARK: The numbers stand for the wording

    /// Where two levels share a number, the words are the same, so nothing needs taking down.
    /// Where they differ, so do the words. Keeps `detail(at:)` honest as the wording changes.
    @Test func checkInWordingFollowsItsDetailNumber() {
        let words = { (level: BriefingLevel) in CheckInPlanner.wording(self.medication, step: .banner, level: level) }
        #expect(words(.off) == words(.summary))
        #expect(words(.summary) != words(.details))
        #expect(LockScreenItem.checkIn.detail(at: .off) == LockScreenItem.checkIn.detail(at: .summary))
    }

    @Test func clipWordingFollowsItsDetailNumber() {
        let clip = { (level: BriefingLevel) in CheckInPlanner.clipText(self.medication, step: .voice, level: level) }
        #expect(clip(.off) == nil)
        #expect(LockScreenItem.voiceClip.detail(at: .off) == 0)
        #expect(clip(.summary) != clip(.details))
    }

    @Test func alarmWordingFollowsItsDetailNumber() {
        let title = { (level: BriefingLevel) in CheckInPlanner.alarmTitle(self.medication, level: level) }
        #expect(title(.summary) != title(.details))
        #expect(LockScreenItem.checkInAlarm.detail(at: .summary) < LockScreenItem.checkInAlarm.detail(at: .details))
        // With the briefing off there is none.
        #expect(LockScreenItem.checkInAlarm.detail(at: .off) == 0)
    }

    @Test func timerWordingFollowsItsDetailNumber() {
        let title = "Ring the plumber"
        #expect(TaskTimer.label(title: title, level: .off) == TaskTimer.label(title: title, level: .summary))
        #expect(TaskTimer.label(title: title, level: .summary) != TaskTimer.label(title: title, level: .details))
        #expect(TaskTimer.timeUp(title: title, level: .off) == TaskTimer.timeUp(title: title, level: .summary))
        for item in [LockScreenItem.taskTimer, .sitWithMe] {
            #expect(item.detail(at: .off) == item.detail(at: .summary))
            #expect(item.detail(at: .summary) < item.detail(at: .details))
        }
    }

    @Test func withTheBriefingOffThereIsNoBriefingOrNudge() {
        let day = Date(timeIntervalSince1970: 1_796_601_600)
        #expect(BriefingBuilder.build(for: day, events: [], level: .off, calendar: Self.utc) == nil)
        let plan = NudgeBuilder.plan(now: day, settings: NudgeSettings(newClash: true, choresOverdue: true, birthday: true),
                                     briefing: BriefingSettings(level: .off), events: [], reminders: [],
                                     history: NudgeHistory(), calendar: Self.utc)
        #expect(plan.nudges.isEmpty)
        #expect(LockScreenItem.briefing.detail(at: .off) == 0)
        #expect(LockScreenItem.nudge.detail(at: .off) == 0)
    }

    static var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }
}
