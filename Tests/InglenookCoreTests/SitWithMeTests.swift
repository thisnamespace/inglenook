import Foundation
import Testing
@testable import InglenookCore

@Suite("Sit with me")
struct SitWithMeTests {
    func date(_ text: String) -> Date {
        ISO8601DateFormatter().date(from: text)!
    }

    @Test func aTwentyMinuteSessionSaysTheTaskBackThenHalfwayFiveLeftAndTheEnd() {
        let prompts = SitWithMe.prompts(for: SitPlan(task: "Washing up", minutes: 20))
        #expect(prompts.map(\.after) == [0, 600, 900, 1200])
        #expect(prompts.map(\.text) == [
            "Washing up, 20 minutes. Starting now.", "Halfway. 10 minutes left.", "5 minutes left.", "Time's up. Done?"
        ])
    }

    @Test func theQuietLevelSaysNothing() {
        #expect(SitWithMe.prompts(for: SitPlan(task: "Washing up", minutes: 20, level: .quiet)).isEmpty)
    }

    @Test func linesNeverCrowdEachOtherAndAShortSessionHasOnlyItsEnds() {
        // At 10 minutes halfway and 5 minutes left are the same moment: one line, not two.
        let ten = SitWithMe.prompts(for: SitPlan(task: "Emails", minutes: 10))
        #expect(ten.map(\.text) == ["Emails, 10 minutes. Starting now.", "5 minutes left.", "Time's up. Done?"])
        let five = SitWithMe.prompts(for: SitPlan(task: "Emails", minutes: 5))
        #expect(five.count == 2)
        let long = SitWithMe.prompts(for: SitPlan(task: "Tidy the hall", minutes: 45, stillOn: true))
        for (earlier, later) in zip(long, long.dropFirst()) { #expect(later.after - earlier.after >= 120) }
        #expect(long.contains { $0.text == "Still on tidy the hall?" })
    }

    @Test func aSessionAlwaysHasAnEnd() {
        #expect(SitPlan(task: "Sorting", minutes: 900).minutes == SitWithMe.longest)
        #expect(SitPlan(task: "Sorting", minutes: 0).minutes == SitWithMe.shortest)
        let last = SitWithMe.prompts(for: SitPlan(task: "Sorting", minutes: 900)).last
        #expect(last?.after == TimeInterval(SitWithMe.longest * 60))
    }

    @Test func noLinePraisesOrScolds() {
        let lines = SitWithMe.prompts(for: SitPlan(task: "Washing up", minutes: 45, stillOn: true)).map { $0.text.lowercased() }
        for word in ["well done", "great", "good", "should", "late", "sorry", "!"] {
            #expect(!lines.contains { $0.contains(word) })
        }
    }

    @Test func aSessionRecordsTheTimeTakenAndANoteOnlyIfGiven() {
        let started = date("2026-12-10T18:00:00Z")
        let session = SitSession(task: "Washing up", planned: 20, started: started, ended: started.addingTimeInterval(14 * 60 + 10),
                                 done: true, note: "  ")
        #expect(session.took == 14)
        #expect(session.note == nil)
        #expect(session.summary == "Planned 20 minutes, took 14. Done.")
        let noted = SitSession(task: "Washing up", planned: 20, started: started, ended: started.addingTimeInterval(1500),
                               done: false, note: "Ran out of hot water")
        #expect(noted.summary == "Planned 20 minutes, took 25. Not finished.")
        #expect(noted.note == "Ran out of hot water")
    }

    @Test func theCountdownIsInWords() {
        let started = date("2026-12-10T18:00:00Z")
        #expect(SitWithMe.leftLabel(started: started, minutes: 20, at: started) == "20 minutes left")
        #expect(SitWithMe.leftLabel(started: started, minutes: 20, at: started.addingTimeInterval(19 * 60 + 30)) == "Less than a minute left")
        #expect(SitWithMe.leftLabel(started: started, minutes: 20, at: started.addingTimeInterval(1200)) == "Time's up")
    }

    @Test func sessionsAreKeptNewestFirstUpToTheLimitAndSurviveTheVault() throws {
        let started = date("2026-12-10T18:00:00Z")
        var sessions: [SitSession] = []
        for index in 0..<(SitWithMe.mostKept + 5) {
            sessions = SitWithMe.adding(SitSession(task: "Task \(index)", planned: 10, started: started, ended: started, done: true), to: sessions)
        }
        #expect(sessions.count == SitWithMe.mostKept)
        #expect(sessions.first?.task == "Task \(SitWithMe.mostKept + 4)")
        var vault = Vault.fresh
        #expect(vault.sitSessions.isEmpty)
        vault.sitSessions = Array(sessions.prefix(2))
        #expect(try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault)).sitSessions == vault.sitSessions)
    }
}
