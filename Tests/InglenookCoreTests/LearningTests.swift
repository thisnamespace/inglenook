import Foundation
import Testing
@testable import InglenookCore

@Suite("Learning what works")
struct LearningTests {
    var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    func date(_ text: String) -> Date {
        ISO8601DateFormatter().date(from: text)!
    }

    func session(_ task: String, planned: Int, took: Int, done: Bool = true) -> SitSession {
        let started = date("2026-12-01T18:00:00Z")
        return SitSession(task: task, planned: planned, started: started, ended: started.addingTimeInterval(TimeInterval(took * 60)), done: done)
    }

    /// Invented people only.
    var medication: CheckIn {
        CheckIn(id: "med", subject: .own(question: "Have you taken your morning medication?"), person: "Sam",
                start: 8 * 60, lastAsk: 11 * 60, isMedication: true, created: date("2026-11-01T00:00:00Z"))
    }

    func log(doneAt times: [String]) throws -> CheckInLog {
        var log = CheckInLog.empty
        for time in times { try log.answer(.done(at: date(time)), for: medication, now: date(time), calendar: utc) }
        return log
    }

    @Test func nothingIsSaidUnderFiveSessions() {
        let four = (0..<4).map { _ in session("Washing up", planned: 20, took: 14) }
        #expect(SitPatterns.fact(for: "Washing up", in: four) == nil)
        #expect(SitPatterns.facts(in: four).isEmpty)
    }

    @Test func aTaskWithEnoughSessionsSaysWhatItTakesWithTheCount() throws {
        let sessions = [13, 14, 14, 15, 30, 12].map { session("Washing up", planned: 20, took: $0) }
            + [session("washing up ", planned: 20, took: 99, done: false), session("Emails", planned: 10, took: 10)]
        let fact = try #require(SitPatterns.fact(for: "  washing UP", in: sessions))
        #expect(fact.takes == 14)
        #expect(fact.planned == 20)
        #expect(fact.count == 6)
        #expect(fact.sentence == "Washing up takes about 14 minutes. You usually plan 20. From 6 sessions.")
        #expect(fact.suggestedMinutes == 15)
        #expect(SitPatterns.facts(in: sessions).map(\.task) == ["Washing up"])
    }

    @Test func aTaskThatTakesWhatIsPlannedSaysSo() throws {
        let sessions = (0..<5).map { _ in session("Emails", planned: 10, took: 10) }
        #expect(try #require(SitPatterns.fact(for: "Emails", in: sessions)).sentence
            == "Emails takes about 10 minutes. That is what you plan. From 5 sessions.")
    }

    @Test func aLaterFirstAskIsOfferedOnlyWithEnoughDaysAndAClearGap() throws {
        let few = try log(doneAt: ["2026-12-01T08:40:00Z", "2026-12-02T08:45:00Z"])
        let now = date("2026-12-10T07:00:00Z")
        #expect(CheckInPatterns.suggestion(medication, log: few, now: now, calendar: utc) == nil)

        let enough = try log(doneAt: ["2026-12-01T08:40:00Z", "2026-12-02T08:45:00Z", "2026-12-03T08:42:00Z",
                                      "2026-12-04T08:50:00Z", "2026-12-05T08:38:00Z"])
        let suggestion = try #require(CheckInPatterns.suggestion(medication, log: enough, now: now, calendar: utc))
        #expect(suggestion.usualMinutes == 8 * 60 + 42)
        #expect(suggestion.start == 8 * 60 + 30)
        #expect(suggestion.count == 5)

        let prompt = try log(doneAt: ["2026-12-01T08:05:00Z", "2026-12-02T08:10:00Z", "2026-12-03T08:02:00Z",
                                      "2026-12-04T08:15:00Z", "2026-12-05T08:08:00Z"])
        #expect(CheckInPatterns.suggestion(medication, log: prompt, now: now, calendar: utc) == nil)
    }

    @Test func notNowKeepsASuggestionAwayForAMonth() throws {
        let enough = try log(doneAt: ["2026-12-01T08:40:00Z", "2026-12-02T08:45:00Z", "2026-12-03T08:42:00Z",
                                      "2026-12-04T08:50:00Z", "2026-12-05T08:38:00Z"])
        let now = date("2026-12-10T07:00:00Z")
        let until = CheckInPatterns.skipUntil(from: now, calendar: utc)
        #expect(until == date("2027-01-09T07:00:00Z"))
        #expect(CheckInPatterns.suggestion(medication, log: enough, skippedUntil: until, now: now, calendar: utc) == nil)
        #expect(CheckInPatterns.suggestion(medication, log: enough, skippedUntil: until, now: date("2027-01-10T07:00:00Z"), calendar: utc) != nil)
    }

    @Test func aSuggestionNeverPassesTheLastAskOrTouchesACheckInThatWaitsForTheLastEvent() throws {
        let enough = try log(doneAt: ["2026-12-01T10:58:00Z", "2026-12-02T10:55:00Z", "2026-12-03T10:59:00Z",
                                      "2026-12-04T10:57:00Z", "2026-12-05T10:56:00Z"])
        let now = date("2026-12-10T07:00:00Z")
        var short = medication
        short.lastAsk = 10 * 60
        #expect(try #require(CheckInPatterns.suggestion(short, log: enough, now: now, calendar: utc)).start == 10 * 60)
        var waits = medication
        waits.afterLastEvent = true
        #expect(CheckInPatterns.suggestion(waits, log: enough, now: now, calendar: utc) == nil)
    }
}
