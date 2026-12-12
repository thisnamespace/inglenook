import Foundation
import Testing
@testable import InglenookCore

@Suite("Task timer")
struct TaskTimerTests {
    func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    /// Invented tasks only.
    var start: Date { date("2026-12-10T16:00:00Z") }

    @Test func runsForItsLengthAndCountsDownInWholeMinutes() {
        let timer = TaskTimer(reminderID: "rem-plumber", minutes: 25, started: start)
        #expect(timer.ends == date("2026-12-10T16:25:00Z"))
        #expect(timer.minutes == 25)
        #expect(timer.isRunning(at: date("2026-12-10T16:24:59Z")))
        #expect(!timer.isRunning(at: timer.ends))
        #expect(timer.minutesLeft(at: start) == 25)
        // Rounded up: 30 seconds left says 1 minute, not 0.
        #expect(timer.minutesLeft(at: date("2026-12-10T16:24:30Z")) == 1)
        #expect(timer.minutesLeft(at: date("2026-12-10T17:00:00Z")) == 0)
        #expect(timer.leftLabel(at: start) == "25 minutes left")
        #expect(timer.leftLabel(at: date("2026-12-10T16:24:00Z")) == "1 minute left")
        #expect(timer.leftLabel(at: timer.ends) == "Time's up")
    }

    @Test func aLengthOutOfRangeIsBroughtIntoIt() {
        #expect(TaskTimer(reminderID: "r", minutes: 0, started: start).minutes == 1)
        #expect(TaskTimer(reminderID: "r", minutes: 900, started: start).minutes == TaskTimer.longest)
        #expect(TaskTimer.presets.allSatisfy { (1...TaskTimer.longest).contains($0) })
    }

    @Test func theLockScreenSaysTheTitleOnlyAtTitlesTimesAndNames() {
        #expect(TaskTimer.label(title: "Ring the plumber", level: .details) == "Ring the plumber")
        for level in [BriefingLevel.summary, .off] {
            #expect(TaskTimer.label(title: "Ring the plumber", level: level) == "Timer")
            let words = TaskTimer.timeUp(title: "Ring the plumber", level: level)
            #expect(!(words.title + words.body).contains("plumber"))
        }
        // The to-do has gone, or has no title: nothing to say but that a timer ran.
        #expect(TaskTimer.label(title: nil, level: .details) == "Timer")
        #expect(TaskTimer.label(title: "  ", level: .details) == "Timer")
        #expect(TaskTimer.timeUp(title: "Ring the plumber", level: .details).body == "Ring the plumber")
    }

    @Test func theVaultKeepsTheToDosIdAndNeverItsTitle() throws {
        var vault = Vault()
        vault.taskTimer = TaskTimer(reminderID: "rem-plumber", minutes: 10, started: start)
        let data = try JSONEncoder().encode(vault)
        #expect(try JSONDecoder().decode(Vault.self, from: data).taskTimer == vault.taskTimer)
        // A vault saved before timers opens with none.
        var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        json["taskTimer"] = nil
        #expect(try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: json)).taskTimer == nil)
    }
}
