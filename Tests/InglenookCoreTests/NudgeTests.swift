import Foundation
import Testing
@testable import InglenookCore

@Suite("Nudges")
struct NudgeTests {
    var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    func date(_ text: String) -> Date {
        ISO8601DateFormatter().date(from: text)!
    }

    func event(_ id: String, _ title: String, _ start: String, _ end: String, person: String? = nil,
               allDay: Bool = false, calendarID: String = "c") -> FamilyEvent {
        FamilyEvent(id: id, title: title, start: date(start), end: date(end), isAllDay: allDay, calendarID: calendarID, person: person)
    }

    /// Thursday 10 December 2026, 20:00. The next morning slot is Friday 11 December at 07:00.
    var now: Date { date("2026-12-10T20:00:00Z") }
    var morning: Date { date("2026-12-11T07:00:00Z") }

    func briefing(_ level: BriefingLevel) -> BriefingSettings { BriefingSettings(level: level, hour: 7, minute: 0) }

    var clashing: [FamilyEvent] {
        [
            event("a", "Swimming", "2026-12-12T17:00:00Z", "2026-12-12T18:00:00Z", person: "Ella"),
            event("b", "Piano", "2026-12-12T17:30:00Z", "2026-12-12T18:30:00Z", person: "Ella")
        ]
    }

    var chores: [FamilyReminder] {
        [
            FamilyReminder(id: "r1", title: "Put the bins out", due: date("2026-12-09T00:00:00Z"), listID: "l", person: "Sam", repeats: .weekly),
            FamilyReminder(id: "r2", title: "Water the plants", due: date("2026-12-10T00:00:00Z"), listID: "l", repeats: .daily),
            FamilyReminder(id: "r3", title: "Post the parcel", due: date("2026-12-08T00:00:00Z"), listID: "l"),
            FamilyReminder(id: "r4", title: "Hoover the stairs", due: date("2026-12-12T00:00:00Z"), listID: "l", repeats: .weekly)
        ]
    }

    var birthdayEvents: [FamilyEvent] {
        [
            event("bd1", "Nora Quill's Birthday", "2026-12-13T00:00:00Z", "2026-12-14T00:00:00Z", allDay: true, calendarID: "birthdays"),
            // Saturday has a birthday and something planned, so no nudge for it.
            event("bd2", "Grandad Ivo's birthday", "2026-12-12T00:00:00Z", "2026-12-13T00:00:00Z", allDay: true),
            event("x", "Football", "2026-12-12T10:00:00Z", "2026-12-12T11:00:00Z", person: "Sam"),
            // Too far ahead.
            event("bd3", "Percy Arden's Birthday", "2026-12-16T00:00:00Z", "2026-12-17T00:00:00Z", allDay: true, calendarID: "birthdays")
        ]
    }

    func plan(_ settings: NudgeSettings, level: BriefingLevel = .details, events: [FamilyEvent] = [],
              reminders: [FamilyReminder] = [], history: NudgeHistory = .empty, at time: Date? = nil) -> NudgePlan {
        NudgeBuilder.plan(now: time ?? now, settings: settings, briefing: briefing(level), events: events, reminders: reminders,
                          birthdayCalendarIDs: ["birthdays"], history: history, calendar: utc)
    }

    let secrets = ["Swimming", "Piano", "Ella", "Sam", "bins", "plants", "Hoover", "Nora", "Quill", "Ivo", "Percy"]

    // MARK: Off by default

    @Test func everyNudgeStartsOff() {
        #expect(NudgeSettings() == .off)
        #expect(!NudgeSettings.off.anyOn)
        #expect(Vault.fresh.nudges == .off)
        #expect(Vault.fresh.nudgeHistory == .empty)
        let result = plan(Vault.fresh.nudges, events: clashing + birthdayEvents, reminders: chores,
                          history: NudgeHistory(knownClashes: []))
        #expect(result.nudges.isEmpty)
    }

    @Test func anOlderVaultOpensWithNudgesOff() throws {
        let json = Data(#"{"version":1,"readAnswersAloud":true}"#.utf8)
        let vault = try JSONDecoder().decode(Vault.self, from: json)
        #expect(vault.nudges == .off)
        #expect(vault.nudgeHistory == .empty)
    }

    @Test func briefingOffSendsNothing() {
        let all = NudgeSettings(newClash: true, choresOverdue: true, birthday: true)
        let result = plan(all, level: .off, events: clashing + birthdayEvents, reminders: chores,
                          history: NudgeHistory(knownClashes: []))
        #expect(result.nudges.isEmpty)
        #expect(result.history.knownClashes == nil)
    }

    @Test func eachSwitchOnlyTurnsOnItsOwnKind() {
        let events = clashing + birthdayEvents
        let history = NudgeHistory(knownClashes: [])
        #expect(plan(NudgeSettings(newClash: true), events: events, reminders: chores, history: history).nudges.map(\.kind) == [.newClash])
        #expect(plan(NudgeSettings(choresOverdue: true), events: events, reminders: chores, history: history).nudges.map(\.kind) == [.choresOverdue])
        #expect(plan(NudgeSettings(birthday: true), events: events, reminders: chores, history: history).nudges.map(\.kind) == [.birthday])
    }

    // MARK: New clashes

    @Test func firstRefreshOnlyLearnsTheClashes() {
        let result = plan(NudgeSettings(newClash: true), events: clashing)
        #expect(result.nudges.isEmpty)
        #expect(result.history.knownClashes?.count == 1)
    }

    @Test func aClashThatWasntThereBeforeIsNudgedAtTheMorningTime() throws {
        let first = plan(NudgeSettings(newClash: true), events: [clashing[0]])
        let second = plan(NudgeSettings(newClash: true), events: clashing, history: first.history)
        let nudge = try #require(second.nudges.first)
        #expect(second.nudges.count == 1)
        #expect(nudge.kind == .newClash)
        #expect(nudge.fire == morning)
        #expect(nudge.title == "New clash")
        #expect(nudge.body == "Ella has Swimming and Piano at the same time on Saturday 12 December.")
        #expect(second.history.scheduled[nudge.key] == morning)
    }

    @Test func aClashAlreadyKnownIsNotNudged() {
        let first = plan(NudgeSettings(newClash: true), events: clashing)
        let second = plan(NudgeSettings(newClash: true), events: clashing, history: first.history)
        #expect(second.nudges.isEmpty)
    }

    @Test func aScheduledClashNudgeSurvivesTheNextRefresh() {
        let first = plan(NudgeSettings(newClash: true), events: [clashing[0]])
        let second = plan(NudgeSettings(newClash: true), events: clashing, history: first.history)
        let third = plan(NudgeSettings(newClash: true), events: clashing, history: second.history, at: now.addingTimeInterval(60))
        #expect(third.nudges.map(\.key) == second.nudges.map(\.key))
    }

    @Test func aClashThatIsGoneBeforeTheMorningIsDropped() {
        let first = plan(NudgeSettings(newClash: true), events: [clashing[0]])
        let second = plan(NudgeSettings(newClash: true), events: clashing, history: first.history)
        let third = plan(NudgeSettings(newClash: true), events: [clashing[0]], history: second.history, at: now.addingTimeInterval(60))
        #expect(third.nudges.isEmpty)
        #expect(third.history.scheduled.isEmpty)
    }

    @Test func aClashNudgeIsNeverSentTwice() {
        let first = plan(NudgeSettings(newClash: true), events: [clashing[0]])
        let second = plan(NudgeSettings(newClash: true), events: clashing, history: first.history)
        // After the morning it fired. The clash goes and comes back: still no second nudge.
        let later = morning.addingTimeInterval(3600)
        let gone = plan(NudgeSettings(newClash: true), events: [clashing[0]], history: second.history, at: later)
        let back = plan(NudgeSettings(newClash: true), events: clashing, history: gone.history, at: later.addingTimeInterval(60))
        #expect(back.nudges.isEmpty)
    }

    /// Tonight's clashing events, added after the last refresh at 20:00 and before the next morning.
    var tonight: [FamilyEvent] {
        [
            event("t1", "Swimming", "2026-12-10T21:00:00Z", "2026-12-10T22:00:00Z", person: "Ella"),
            event("t2", "Piano", "2026-12-10T21:30:00Z", "2026-12-10T22:30:00Z", person: "Ella")
        ]
    }

    /// A new clash later today can't wait for the morning: it is nudged now, not dropped.
    @Test func aClashBeforeTheMorningIsNudgedNow() throws {
        let first = plan(NudgeSettings(newClash: true), events: [tonight[0]])
        let added = now.addingTimeInterval(30)
        let second = plan(NudgeSettings(newClash: true), events: tonight, history: first.history, at: added)
        let nudge = try #require(second.nudges.first)
        // The minute after next, so a notification set to the minute surely fires.
        #expect(nudge.fire == date("2026-12-10T20:02:00Z"))
        #expect(nudge.fire < tonight[1].start)
        #expect(second.history.scheduled[nudge.key] == nudge.fire)
        // Once sent, never again.
        let third = plan(NudgeSettings(newClash: true), events: tonight, history: second.history, at: date("2026-12-10T20:10:00Z"))
        #expect(third.nudges.isEmpty)
    }

    /// The background check, which knows only the lock-screen file, nudges it now too.
    @Test func theBackgroundNudgesAClashBeforeTheMorningNow() throws {
        let first = plan(NudgeSettings(newClash: true), events: [tonight[0]])
        let file = LockScreenSettings(level: .summary, hour: 7, minute: 0, clashNudges: first.history.lockScreenCopy)
        let result = try #require(NudgeBuilder.background(now: now, lockScreen: file, events: tonight, calendar: utc))
        let nudge = try #require(result.nudges.first)
        #expect(nudge.fire == date("2026-12-10T20:02:00Z"))
        #expect(nudge.body == "A new clash on Thursday 10 December, at 21:30.")
    }

    /// One that has already started, or starts before a nudge could arrive, is past nudging.
    @Test func aClashAlreadyUnderwayIsNotNudged() {
        let first = plan(NudgeSettings(newClash: true), events: [tonight[0]])
        let second = plan(NudgeSettings(newClash: true), events: tonight, history: first.history, at: date("2026-12-10T21:29:30Z"))
        #expect(second.nudges.isEmpty)
    }

    // MARK: Overnight clashes (Michael's decision, 26 Dec 2026)

    /// A pair of clashing events, the first at `start` (UTC), the second half an hour later.
    func pair(_ start: String) -> [FamilyEvent] {
        let first = date(start)
        func iso(_ date: Date) -> String { ISO8601DateFormatter().string(from: date) }
        return [
            event("n1-\(start)", "Swimming", iso(first), iso(first.addingTimeInterval(3_600)), person: "Ella"),
            event("n2-\(start)", "Piano", iso(first.addingTimeInterval(1_800)), iso(first.addingTimeInterval(5_400)), person: "Ella")
        ]
    }

    func clashRun(_ at: String, _ events: [FamilyEvent], _ history: NudgeHistory, hour: Int = 9, minute: Int = 30) -> NudgePlan {
        NudgeBuilder.plan(now: date(at), settings: NudgeSettings(newClash: true),
                          briefing: BriefingSettings(level: .details, hour: hour, minute: minute),
                          events: events, reminders: [], history: history, calendar: utc)
    }

    /// When a clash between `events` found at `found` is nudged, with the briefing at `hour`:`minute`.
    func clashFire(found: String, events: [FamilyEvent], hour: Int = 9, minute: Int = 30) throws -> Date {
        let earlier = ISO8601DateFormatter().string(from: date(found).addingTimeInterval(-600))
        let learnt = clashRun(earlier, [events[0]], .empty, hour: hour, minute: minute)
        let result = clashRun(found, events, learnt.history, hour: hour, minute: minute)
        return try #require(result.nudges.first).fire
    }

    /// Found at 01:00, its second event at 06:30: before 08:00, so straight away.
    @Test func anOvernightClashBeforeEightIsNudgedStraightAway() throws {
        #expect(try clashFire(found: "2026-12-11T01:00:00Z", events: pair("2026-12-11T06:00:00Z")) == date("2026-12-11T01:02:00Z"))
    }

    /// Found at 01:00, its second event at 09:00 and the briefing at 09:30: held until 07:00.
    @Test func anOvernightClashFromEightWaitsUntilSeven() throws {
        #expect(try clashFire(found: "2026-12-11T01:00:00Z", events: pair("2026-12-11T08:30:00Z")) == date("2026-12-11T07:00:00Z"))
        // With the briefing at 07:00 it is the morning time anyway.
        #expect(try clashFire(found: "2026-12-11T01:00:00Z", events: pair("2026-12-11T08:30:00Z"), hour: 7, minute: 0)
                == date("2026-12-11T07:00:00Z"))
        // Exactly 08:00 is not before 08:00.
        #expect(try clashFire(found: "2026-12-11T01:00:00Z", events: pair("2026-12-11T07:30:00Z")) == date("2026-12-11T07:00:00Z"))
        // Found at 22:00 the night before, it waits for the next 07:00 too.
        #expect(try clashFire(found: "2026-12-10T22:00:00Z", events: pair("2026-12-11T08:30:00Z")) == date("2026-12-11T07:00:00Z"))
    }

    /// At 21:59 the quiet hours haven't started: straight away, though it fires after 22:00.
    @Test func aClashFoundAtNineFiftyNineIsNudgedStraightAway() throws {
        #expect(try clashFire(found: "2026-12-10T21:59:00Z", events: pair("2026-12-11T08:30:00Z")) == date("2026-12-10T22:01:00Z"))
    }

    /// At 07:00 exactly the quiet hours are over: straight away.
    @Test func aClashFoundAtSevenIsNudgedStraightAway() throws {
        #expect(try clashFire(found: "2026-12-11T07:00:00Z", events: pair("2026-12-11T08:30:00Z")) == date("2026-12-11T07:02:00Z"))
    }

    /// Planned again before 07:00 it keeps its time, and once 07:00 has come it isn't sent twice.
    @Test func aHeldClashIsSentOnce() {
        let events = pair("2026-12-11T08:30:00Z")
        let learnt = clashRun("2026-12-11T00:50:00Z", [events[0]], .empty)
        let held = clashRun("2026-12-11T01:00:00Z", events, learnt.history)
        #expect(held.nudges.map(\.fire) == [date("2026-12-11T07:00:00Z")])
        let again = clashRun("2026-12-11T03:00:00Z", events, held.history)
        #expect(again.nudges.map(\.fire) == [date("2026-12-11T07:00:00Z")])
        #expect(clashRun("2026-12-11T07:00:00Z", events, again.history).nudges.isEmpty)
    }

    @Test func clashAtCountsOnlyHasNoTitlesOrNames() throws {
        let first = plan(NudgeSettings(newClash: true), level: .summary, events: [clashing[0]])
        let second = plan(NudgeSettings(newClash: true), level: .summary, events: clashing, history: first.history)
        let nudge = try #require(second.nudges.first)
        #expect(nudge.body == "A new clash on Saturday 12 December, at 17:30.")
        for secret in secrets { #expect(!(nudge.title + nudge.body).contains(secret)) }
    }

    // MARK: Chores

    @Test func overdueChoresAtDetails() throws {
        let result = plan(NudgeSettings(choresOverdue: true), reminders: chores)
        let nudge = try #require(result.nudges.first)
        #expect(result.nudges.count == 1)
        #expect(nudge.title == "Chores overdue")
        #expect(nudge.fire == morning)
        // On Friday morning the bins and the plants are late. The parcel isn't a chore.
        #expect(nudge.body == "Put the bins out (Sam)\nWater the plants")
    }

    @Test func overdueChoresAtCountsOnly() throws {
        let result = plan(NudgeSettings(choresOverdue: true), level: .summary, reminders: chores)
        let nudge = try #require(result.nudges.first)
        #expect(nudge.body == "2 chores overdue")
        for secret in secrets { #expect(!(nudge.title + nudge.body).contains(secret)) }
    }

    @Test func choresListIsCapped() throws {
        let many = (1...5).map {
            FamilyReminder(id: "m\($0)", title: "Chore \($0)", due: date("2026-12-0\($0)T00:00:00Z"), listID: "l", repeats: .weekly)
        }
        let nudge = try #require(plan(NudgeSettings(choresOverdue: true), reminders: many).nudges.first)
        #expect(nudge.body == "Chore 1\nChore 2\nChore 3\nand 2 more")
    }

    @Test func noChoresOverdueMeansNoNudge() {
        let done = chores.map { var chore = $0; chore.isDone = true; return chore }
        #expect(plan(NudgeSettings(choresOverdue: true), reminders: done).nudges.isEmpty)
    }

    @Test func atMostOneChoresNudgeEachMorning() {
        // Fired at 07:00. The user moves the briefing to 09:00 at 08:00: no second nudge that day.
        let first = plan(NudgeSettings(choresOverdue: true), reminders: chores)
        let later = date("2026-12-11T08:00:00Z")
        let second = NudgeBuilder.plan(now: later, settings: NudgeSettings(choresOverdue: true),
                                       briefing: BriefingSettings(level: .details, hour: 9, minute: 0), events: [],
                                       reminders: chores, history: first.history, calendar: utc)
        #expect(second.nudges.isEmpty)
        // The next refresh, after 09:00, plans Saturday's.
        let saturday = plan(NudgeSettings(choresOverdue: true), reminders: chores, history: second.history,
                            at: date("2026-12-11T10:00:00Z"))
        #expect(saturday.nudges.first?.fire == date("2026-12-12T07:00:00Z"))
    }

    // MARK: Birthdays

    @Test func birthdayWithNothingPlannedAtDetails() throws {
        let result = plan(NudgeSettings(birthday: true), events: birthdayEvents)
        let nudge = try #require(result.nudges.first)
        #expect(result.nudges.count == 1)
        #expect(nudge.title == "Birthday coming up")
        #expect(nudge.body == "Nora Quill's Birthday is on Sunday 13 December, with nothing else planned that day.")
        #expect(nudge.fire == morning)
    }

    @Test func birthdayAtCountsOnly() throws {
        let nudge = try #require(plan(NudgeSettings(birthday: true), level: .summary, events: birthdayEvents).nudges.first)
        #expect(nudge.body == "A birthday on Sunday 13 December, with nothing else planned that day.")
        for secret in secrets { #expect(!(nudge.title + nudge.body).contains(secret)) }
    }

    @Test func birthdayOnTheMorningItself() throws {
        let today = event("bd4", "Wren Hale's Birthday", "2026-12-11T00:00:00Z", "2026-12-12T00:00:00Z", allDay: true, calendarID: "birthdays")
        let nudge = try #require(plan(NudgeSettings(birthday: true), events: [today]).nudges.first)
        #expect(nudge.body == "Wren Hale's Birthday is today, with nothing else planned that day.")
    }

    @Test func aBirthdayNudgeIsNeverSentTwice() {
        let first = plan(NudgeSettings(birthday: true), events: birthdayEvents)
        let after = plan(NudgeSettings(birthday: true), events: birthdayEvents, history: first.history,
                         at: date("2026-12-11T12:00:00Z"))
        #expect(after.nudges.isEmpty)
        #expect(after.history.scheduled == first.history.scheduled)
    }

    // MARK: What is kept

    @Test func historyHoldsOnlyOpaqueKeys() throws {
        let all = NudgeSettings(newClash: true, choresOverdue: true, birthday: true)
        let first = plan(all, events: [clashing[0]] + birthdayEvents, reminders: chores)
        let second = plan(all, events: clashing + birthdayEvents, reminders: chores, history: first.history)
        #expect(second.nudges.count == 3)
        let json = String(decoding: try JSONEncoder().encode(second.history), as: UTF8.self)
        for secret in secrets + ["a", "b", "bd1", "r1"].map({ "\"\($0)\"" }) {
            #expect(!json.contains(secret))
        }
        for key in second.history.scheduled.keys {
            #expect(key.count == 32 && key.allSatisfy { $0.isHexDigit })
        }
    }

    @Test func oldSentKeysAreForgotten() {
        let old = NudgeHistory(knownClashes: [], scheduled: ["abc": date("2026-10-01T07:00:00Z")])
        #expect(plan(NudgeSettings(choresOverdue: true), history: old).history.scheduled.isEmpty)
    }
}
